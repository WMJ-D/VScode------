<template>
  <div class="page-container">
    <el-form :model="query" inline>
      <el-form-item label="文件名称">
        <el-input v-model="query.fileName" placeholder="请输入文件名称" clearable @keyup.enter="search" />
      </el-form-item>
      <el-form-item>
        <el-button type="primary" icon="Search" @click="search">搜索</el-button>
        <el-button icon="Refresh" @click="reset">重置</el-button>
      </el-form-item>
    </el-form>

    <div class="action-bar">
      <div v-permission="'system:file:upload'">
        <input ref="fileInputRef" class="hidden-input" type="file" multiple @change="handleUploadChange" />
        <el-button type="primary" icon="Upload" :loading="uploadLoading" @click="fileInputRef?.click()">批量上传</el-button>
      </div>
      <el-button
        v-permission="'system:file:delete'"
        type="danger"
        icon="Delete"
        :disabled="!selectedIds.length"
        @click="handleBatchDelete"
      >批量删除</el-button>
      <span class="upload-tip">小文件直传；超过 10MB 自动分片上传（5MB/片），支持断点续传</span>
    </div>

    <div v-if="uploadTasks.length" class="upload-panel">
      <div class="upload-panel__header">
        <span>上传任务（{{ uploadingCount }} 个进行中）</span>
        <el-button link type="primary" size="small" :disabled="uploadingCount > 0" @click="uploadTasks = []">清空记录</el-button>
      </div>
      <div v-for="task in uploadTasks" :key="task.key" class="upload-task">
        <div class="upload-task__info">
          <span class="upload-task__name" :title="task.name">{{ task.name }}</span>
          <span class="upload-task__size">{{ formatSize(task.size) }}</span>
          <el-tag v-if="task.mode === 'chunk'" size="small" type="info">分片</el-tag>
          <el-tag v-if="task.status === 'uploading'" size="small">上传中</el-tag>
          <el-tag v-else-if="task.status === 'success'" size="small" type="success">已完成</el-tag>
          <el-tag v-else size="small" type="danger">失败</el-tag>
        </div>
        <el-progress
          :percentage="task.progress"
          :status="task.status === 'error' ? 'exception' : task.status === 'success' ? 'success' : undefined"
          :stroke-width="8"
        />
        <div v-if="task.message" class="upload-task__message">{{ task.message }}</div>
      </div>
    </div>

    <el-table v-loading="loading" :data="tableData" border stripe @selection-change="handleSelectionChange">
      <el-table-column type="selection" width="50" align="center" />
      <el-table-column type="index" label="序号" width="60" align="center" />
      <el-table-column prop="originalName" label="文件名称" min-width="260" show-overflow-tooltip>
        <template #default="{ row }">
          <div class="file-name-cell">
            <el-icon><Document /></el-icon>
            <span>{{ row.originalName }}</span>
          </div>
        </template>
      </el-table-column>
      <el-table-column prop="appName" label="所属系统" min-width="120" align="center">
        <template #default="{ row }">{{ row.appName || row.appId || '公共文件' }}</template>
      </el-table-column>
      <el-table-column prop="contentType" label="文件类型" width="180" show-overflow-tooltip>
        <template #default="{ row }">{{ row.contentType || '未知类型' }}</template>
      </el-table-column>
      <el-table-column prop="fileSizeText" label="文件大小" width="110" align="right" />
      <el-table-column prop="uploaderUsername" label="上传人" width="120" align="center" />
      <el-table-column prop="createdAt" label="上传时间" width="170" align="center" />
      <el-table-column label="操作" width="220" fixed="right" align="center">
        <template #default="{ row }">
          <el-button link type="primary" icon="View" :loading="previewLoadingId === row.id" @click="handlePreview(row)">预览</el-button>
          <el-button v-permission="'system:file:download'" link type="primary" icon="Download" @click="handleDownload(row)">下载</el-button>
          <el-button v-permission="'system:file:delete'" link type="danger" icon="Delete" @click="handleDelete(row)">删除</el-button>
        </template>
      </el-table-column>
    </el-table>

    <el-dialog v-model="previewVisible" :title="previewFile?.name || '文件预览'" width="min(1200px, 90vw)" destroy-on-close class="file-preview-dialog">
      <file-viewer
        v-if="previewVisible && previewFile"
        :file="previewFile"
        :options="previewOptions"
        class="file-preview-viewer"
      />
    </el-dialog>

    <div class="pagination-wrap">
      <el-pagination
        v-model:current-page="query.pageNum"
        v-model:page-size="query.pageSize"
        :total="total"
        :page-sizes="[10, 20, 50]"
        background
        layout="total, sizes, prev, pager, next, jumper"
        @size-change="getList"
        @current-change="getList"
      />
    </div>
  </div>
</template>

<script setup>
import { computed, onMounted, reactive, ref } from 'vue'
import { ElMessage, ElMessageBox } from 'element-plus'
import { deleteFiles, downloadFile, getFileList, initChunkUpload, mergeChunks, uploadChunk, uploadFiles } from '@/api/file'

// 分片上传配置：超过阈值的大文件走分片上传，其余走直传
const CHUNK_SIZE = 5 * 1024 * 1024
const CHUNK_THRESHOLD = 10 * 1024 * 1024
const CHUNK_CONCURRENCY = 3
const CHUNK_RETRIES = 3

const loading = ref(false)
const uploadLoading = ref(false)
const fileInputRef = ref(null)
const tableData = ref([])
const total = ref(0)
const selectedIds = ref([])
const previewVisible = ref(false)
const previewFile = ref(null)
const previewLoadingId = ref(null)
const uploadTasks = ref([])
const query = reactive({ fileName: '', pageNum: 1, pageSize: 10 })

const uploadingCount = computed(() => uploadTasks.value.filter(task => task.status === 'uploading').length)

const previewOptions = {
  toolbar: {
    download: true,
    print: true,
    exportHtml: true
  },
  watermark: {
    text: '内部预览',
    opacity: 0.12
  }
}

async function getList() {
  loading.value = true
  try {
    const result = await getFileList(query)
    tableData.value = result?.list || []
    total.value = Number(result?.total) || 0
    selectedIds.value = []
  } catch (error) {
    tableData.value = []
    total.value = 0
    ElMessage.error(error?.message || '获取文件列表失败')
  } finally {
    loading.value = false
  }
}

function search() {
  query.pageNum = 1
  getList()
}

function reset() {
  Object.assign(query, { fileName: '', pageNum: 1 })
  getList()
}

function handleSelectionChange(rows) {
  selectedIds.value = rows.map(row => row.id)
}

async function handleUploadChange(event) {
  const selectedFiles = Array.from(event.target.files || [])
  event.target.value = ''
  if (!selectedFiles.length || uploadLoading.value) return
  uploadLoading.value = true
  let successCount = 0
  for (const file of selectedFiles) {
    const task = {
      key: `${file.name}-${file.size}-${file.lastModified}-${Date.now()}`,
      name: file.name,
      size: file.size,
      progress: 0,
      status: 'uploading',
      mode: file.size > CHUNK_THRESHOLD ? 'chunk' : 'simple',
      message: ''
    }
    uploadTasks.value.unshift(task)
    try {
      if (task.mode === 'chunk') {
        await uploadInChunks(file, task)
      } else {
        await uploadDirectly(file, task)
      }
      task.progress = 100
      task.status = 'success'
      successCount++
    } catch (error) {
      task.status = 'error'
      task.message = error?.message || '上传失败，可重新选择同一文件继续上传'
    }
  }
  uploadLoading.value = false
  if (successCount) {
    ElMessage.success(`成功上传 ${successCount} 个文件`)
    await getList()
  }
}

/** 小文件直传 */
async function uploadDirectly(file, task) {
  task.message = '直传中'
  const formData = new FormData()
  formData.append('files', file)
  await uploadFiles(formData)
}

/** 大文件分片上传：初始化 → 并发上传缺失分片 → 合并 */
async function uploadInChunks(file, task) {
  const totalChunks = Math.ceil(file.size / CHUNK_SIZE)
  const uploadKey = await buildUploadKey(file)
  const initResult = await initChunkUpload({
    uploadKey,
    fileName: file.name,
    fileSize: file.size,
    contentType: file.type || 'application/octet-stream',
    chunkSize: CHUNK_SIZE,
    totalChunks
  })
  if (initResult?.finished) {
    task.message = '服务器已存在相同文件，秒传完成'
    return
  }
  const uploadId = initResult.uploadId
  const uploadedSet = new Set(initResult.uploadedChunks || [])
  if (uploadedSet.size) {
    task.message = `断点续传：已完成 ${uploadedSet.size}/${totalChunks} 片，继续上传`
    task.progress = Math.floor((uploadedSet.size / totalChunks) * 100)
  }
  const pendingChunks = []
  for (let index = 0; index < totalChunks; index++) {
    if (!uploadedSet.has(index)) pendingChunks.push(index)
  }
  let completed = uploadedSet.size
  let cursor = 0
  // 并发 worker：从待上传分片队列中取片上传，单片失败自动重试
  async function worker() {
    while (cursor < pendingChunks.length) {
      const chunkIndex = pendingChunks[cursor++]
      const start = chunkIndex * CHUNK_SIZE
      const blob = file.slice(start, Math.min(start + CHUNK_SIZE, file.size))
      let lastError = null
      for (let attempt = 1; attempt <= CHUNK_RETRIES; attempt++) {
        try {
          await uploadChunk(uploadId, chunkIndex, blob)
          lastError = null
          break
        } catch (error) {
          lastError = error
        }
      }
      if (lastError) throw lastError
      completed++
      task.progress = Math.floor((completed / totalChunks) * 100)
    }
  }
  await Promise.all(Array.from({ length: Math.min(CHUNK_CONCURRENCY, pendingChunks.length) }, () => worker()))
  task.message = '服务器合并文件中'
  await mergeChunks(uploadId)
}

/** 生成上传标识：appId+文件名+大小+最后修改时间 的 SHA-256，用于秒传与断点续传 */
async function buildUploadKey(file) {
  const appId = window.__APP_CONFIG__?.appId || ''
  const raw = `${appId}-${file.name}-${file.size}-${file.lastModified}`
  if (!window.crypto?.subtle) {
    // 非安全上下文降级：截断字符串作为标识
    return raw.slice(0, 64)
  }
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(raw))
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('')
}

function formatSize(bytes) {
  if (!Number.isFinite(bytes)) return ''
  if (bytes < 1024) return `${bytes} B`
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / 1024 / 1024).toFixed(1)} MB`
  return `${(bytes / 1024 / 1024 / 1024).toFixed(2)} GB`
}

async function handleDelete(row) {
  try {
    await ElMessageBox.confirm(`确认删除文件「${row.originalName}」？`, '提示', { type: 'warning' })
    await deleteFiles([row.id])
    ElMessage.success('删除成功')
    await getList()
  } catch (error) {
    if (error !== 'cancel' && error !== 'close') ElMessage.error(error?.message || '删除文件失败')
  }
}

async function handleBatchDelete() {
  try {
    await ElMessageBox.confirm(`确认删除选中的 ${selectedIds.value.length} 个文件？`, '提示', { type: 'warning' })
    await deleteFiles(selectedIds.value)
    ElMessage.success('删除成功')
    if (tableData.value.length === selectedIds.value.length && query.pageNum > 1) query.pageNum -= 1
    await getList()
  } catch (error) {
    if (error !== 'cancel' && error !== 'close') ElMessage.error(error?.message || '批量删除失败')
  }
}

async function handlePreview(row) {
  previewLoadingId.value = row.id
  try {
    const blob = await downloadFile(row.id)
    previewFile.value = new File([blob], row.originalName || 'preview', {
      type: row.contentType || blob.type || 'application/octet-stream'
    })
    previewVisible.value = true
  } catch (error) {
    ElMessage.error(error?.message || '文件预览失败')
  } finally {
    previewLoadingId.value = null
  }
}

async function handleDownload(row) {
  try {
    const blob = await downloadFile(row.id)
    const url = URL.createObjectURL(blob)
    const link = document.createElement('a')
    link.href = url
    link.download = row.originalName || 'download'
    document.body.appendChild(link)
    link.click()
    link.remove()
    URL.revokeObjectURL(url)
  } catch (error) {
    ElMessage.error(error?.message || '文件下载失败')
  }
}

onMounted(getList)
</script>

<style scoped>
.page-container { padding: 20px; background: #fff; border-radius: 4px; }
.action-bar { display: flex; align-items: center; gap: 12px; margin-bottom: 12px; }
.upload-tip { color: #909399; font-size: 12px; }
.hidden-input { display: none; }
.file-name-cell { display: flex; align-items: center; gap: 8px; }
.pagination-wrap { display: flex; justify-content: flex-end; margin-top: 16px; }
.file-preview-viewer { height: 70vh; min-height: 520px; }
.upload-panel { margin-bottom: 12px; padding: 12px 16px; border: 1px solid #ebeef5; border-radius: 4px; background: #fafafa; }
.upload-panel__header { display: flex; align-items: center; justify-content: space-between; margin-bottom: 8px; font-size: 13px; color: #606266; }
.upload-task { margin-bottom: 10px; }
.upload-task:last-child { margin-bottom: 0; }
.upload-task__info { display: flex; align-items: center; gap: 8px; margin-bottom: 4px; font-size: 13px; }
.upload-task__name { max-width: 50%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.upload-task__size { color: #909399; font-size: 12px; }
.upload-task__message { margin-top: 2px; color: #909399; font-size: 12px; }
</style>
