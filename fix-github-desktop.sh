#!/bin/bash
# 修复 GitHub Desktop 因 Local Storage 损坏导致的启动卡死
# 用法: fix-github-desktop.sh
# 症状: 点图标没反应/转圈后消失;日志停在 "Received possible protocol arguments" 无 [ui] launching
# 原理: 崩溃时 leveldb 未正常关闭 -> 损坏 -> renderer 启动早期卡死。删除后 GH Desktop 会重建。
# 影响: 仓库列表会被重置(登录在系统钥匙串,不受影响),需重新 Add Local Repository

set -u
CFG="$HOME/.config/GitHub Desktop"
LS="$CFG/Local Storage"
BACKUP="/tmp/ghd-localstorage-backup-$(date +%Y%m%d-%H%M%S)"

echo "=== GitHub Desktop Local Storage 修复 ==="

# 1. 杀掉运行中的实例
if pgrep -x github-desktop >/dev/null 2>&1; then
  echo "[1/4] 结束运行中的 GitHub Desktop..."
  pgrep -x github-desktop | xargs -r kill -9 2>/dev/null
  sleep 1
else
  echo "[1/4] 无运行中的实例"
fi

# 2. 清单实例锁
rm -f "$CFG/SingletonLock" "$CFG/SingletonSocket" "$CFG/SingletonCookie" 2>/dev/null

# 3. 备份并删除 Local Storage
if [ -d "$LS" ]; then
  echo "[2/4] 备份 Local Storage 到 $BACKUP"
  cp -a "$LS" "$BACKUP"
  echo "[3/4] 删除损坏的 Local Storage..."
  rm -rf "$LS"
else
  echo "[2/4] Local Storage 不存在,无需处理"
fi

# 4. 提示完成
echo "[4/4] 完成!现在可以从应用菜单启动 GitHub Desktop"
echo ""
echo "ℹ️  注意: 仓库列表已重置,打开后需要重新添加仓库(File > Add Local Repository)"
echo "    登录账号不受影响(存在系统钥匙串)"
echo "    若备份确认无用,可删除: $BACKUP"
