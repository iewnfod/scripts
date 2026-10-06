#!/bin/bash

# 共享备份配置变量
export BACKUP_DIR="/opt/backups"                    # 本地备份目录
export RCLONE_REMOTE="cf-r2"                       # rclone配置的远程名称
export R2_BUCKET="ycy-backup"                      # R2存储桶名称
export RETENTION_DAYS=7                            # 保留天数
export LOG_FILE="/opt/backup-log.txt"              # 日志文件路径

