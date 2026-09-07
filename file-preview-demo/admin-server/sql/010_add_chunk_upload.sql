-- =========================================================
-- 大文件分片上传、断点续传
-- 说明：
--   1. 本脚本幂等，可重复执行。
--   2. sys_file_upload 记录一次分片上传会话；upload_key 为客户端生成的文件指纹
--      （appId + 文件名 + 文件大小 + 最后修改时间 的 SHA-256），用于断点续传与秒传。
--   3. sys_file_chunk 记录已落盘的分片；分片文件暂存在 app.file.storage-path/.chunks/{uploadId}/ 目录。
--   4. 合并完成后在 sys_file 生成正式记录，并清理分片数据与临时文件。
--   5. 权限复用已有的 system:file:upload，无需新增菜单。
-- =========================================================

CREATE TABLE IF NOT EXISTS `sys_file_upload` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '上传任务ID',
  `upload_key` VARCHAR(64) NOT NULL COMMENT '客户端上传标识（文件指纹）',
  `app_id` VARCHAR(64) NULL DEFAULT NULL COMMENT '所属子系统APPID，NULL为公共文件',
  `file_name` VARCHAR(255) NOT NULL COMMENT '原始文件名',
  `file_size` BIGINT UNSIGNED NOT NULL COMMENT '文件总大小，字节',
  `content_type` VARCHAR(255) NULL DEFAULT NULL COMMENT 'MIME类型',
  `chunk_size` BIGINT UNSIGNED NOT NULL COMMENT '分片大小，字节',
  `total_chunks` INT UNSIGNED NOT NULL COMMENT '总分片数',
  `status` TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '状态：0上传中，1已完成',
  `file_id` BIGINT UNSIGNED NULL DEFAULT NULL COMMENT '完成后生成的sys_file记录ID',
  `uploader_id` BIGINT UNSIGNED NULL DEFAULT NULL COMMENT '发起上传人ID',
  `uploader_username` VARCHAR(64) NULL DEFAULT NULL COMMENT '发起上传人用户名快照',
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '创建时间',
  `updated_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_sys_file_upload_key` (`upload_key`),
  KEY `idx_sys_file_upload_status` (`status`),
  CONSTRAINT `chk_sys_file_upload_status` CHECK (`status` IN (0, 1))
) ENGINE=InnoDB COMMENT='分片上传会话表';

CREATE TABLE IF NOT EXISTS `sys_file_chunk` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '分片记录ID',
  `upload_id` BIGINT UNSIGNED NOT NULL COMMENT '上传任务ID',
  `chunk_index` INT UNSIGNED NOT NULL COMMENT '分片序号，从0开始',
  `chunk_size` BIGINT UNSIGNED NOT NULL COMMENT '分片实际大小，字节',
  `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '上传时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_sys_file_chunk` (`upload_id`, `chunk_index`)
) ENGINE=InnoDB COMMENT='分片上传记录表';
