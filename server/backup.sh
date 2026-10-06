#!/bin/bash

# 加载共享配置文件
source /opt/backup_config.sh

# 从命令行参数获取备份源
if [ $# -ge 1 ]; then
    BACKUP_SRC="$1"
else
    echo "错误：未指定备份目录"
    exit 1
fi

# 验证备份目录是否存在
if [ ! -d "$BACKUP_SRC" ]; then
    echo "错误：备份目录不存在 - $BACKUP_SRC"
    exit 1
fi

# 创建本地备份目录
mkdir -p "$BACKUP_DIR"

# 生成带日期的备份文件名
DIR_NAME=$(basename "$BACKUP_SRC")
BACKUP_NAME="backup-$(date +%Y%m%d)-$DIR_NAME.zip"

# 打包为ZIP
echo "[$(date +'%F %T')] 开始备份: $BACKUP_SRC"
echo "目标文件: $BACKUP_DIR/$BACKUP_NAME"
zip -rq "$BACKUP_DIR/$BACKUP_NAME" "$BACKUP_SRC"
echo "打包完成，文件大小: $(du -h "$BACKUP_DIR/$BACKUP_NAME" | cut -f1)"

# 上传到Cloudflare R2
echo "开始上传到Cloudflare R2 ($R2_BUCKET)..."
rclone copy -v "$BACKUP_DIR/$BACKUP_NAME" "$RCLONE_REMOTE:$R2_BUCKET/$DIR_NAME/" --log-file="$LOG_FILE" --s3-no-check-bucket
echo "上传完成"

# 清理云端旧备份
echo "清理云端超过${RETENTION_DAYS}天的旧备份..."
rclone delete "$RCLONE_REMOTE:$R2_BUCKET/$DIR_NAME/" \
    --min-age="${RETENTION_DAYS}d" \
    --include="backup-*-$DIR_NAME.zip" \
    --log-file="$LOG_FILE"

# 清理本地临时文件
find "$BACKUP_DIR" -type f -name "*.zip" -mtime +$RETENTION_DAYS -delete

echo "[$(date +'%F %T')] 备份任务完成"
echo "----------------------------------------"
