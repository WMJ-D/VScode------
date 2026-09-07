import { del, get, post } from '@/utils/request'

const BASE_PATH = '/system/files'

export const getFileList = params => get(BASE_PATH, params)
export const uploadFiles = (formData, options) => post(`${BASE_PATH}/upload`, formData, options)
export const deleteFiles = ids => del(BASE_PATH, { ids })
export const downloadFile = (id, options) => get(`${BASE_PATH}/${id}/download`, null, { ...options, responseType: 'blob' })

// 分片上传：初始化（已上传过返回秒传结果，未完成返回已上传分片用于断点续传）
export const initChunkUpload = data => post(`${BASE_PATH}/chunk/init`, data)

// 分片上传：上传单个分片
export const uploadChunk = (uploadId, chunkIndex, chunkFile) => {
  const formData = new FormData()
  formData.append('uploadId', uploadId)
  formData.append('chunkIndex', chunkIndex)
  formData.append('file', chunkFile)
  return post(`${BASE_PATH}/chunk/upload`, formData)
}

// 分片上传：合并分片并生成文件记录
export const mergeChunks = uploadId => post(`${BASE_PATH}/chunk/merge`, { uploadId })

export default { getFileList, uploadFiles, deleteFiles, downloadFile, initChunkUpload, uploadChunk, mergeChunks }
