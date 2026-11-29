#!/usr/bin/env bash
# Rime 重新部署后自动重启微信（微信连不上 ibus-rime，需要重启才能恢复输入法）
# 由 systemd --user path 单元触发：~/.config/ibus/rime/build 目录变化时运行

set -u

NOTIFY_TITLE="Rime 自动重启微信"
WAIT_BEFORE=15        # 等 rime 部署完成再动手（秒）
STABLE_CHECK=3        # build 目录 mtime 稳定判定（秒）

sleep "$WAIT_BEFORE"

RIME_BUILD="$HOME/.config/ibus/rime/build"
# 部署可能持续写文件，等 mtime 稳定再重启，避免中途误杀
last=""
for _ in $(seq 1 10); do
    cur=$(stat -c %Y "$RIME_BUILD" 2>/dev/null || echo 0)
    if [ "$cur" = "$last" ] && [ -n "$last" ]; then
        break
    fi
    last="$cur"
    sleep "$STABLE_CHECK"
done

if ! pgrep -x wechat >/dev/null 2>&1; then
    exit 0  # 微信没在跑，不用管
fi

notify-send -a "wechat-rime-watcher" "$NOTIFY_TITLE" "检测到 Rime 重新部署，正在重启微信…" -t 5000

# 按精确进程名清理，避免误杀（不能用 -f，否则脚本名含 wechat 会自杀）
pkill -TERM -x wechat 2>/dev/null
pkill -TERM -f '/opt/wechat/' 2>/dev/null
for i in $(seq 1 20); do
    pgrep -x wechat >/dev/null 2>&1 || break
    sleep 0.5
done
pkill -KILL -x wechat 2>/dev/null
pkill -KILL -f '/opt/wechat/' 2>/dev/null
sleep 2

# 通过 systemd-run --user 独立单元启动（脱离本服务 cgroup，注入 Wayland 环境）
systemd-run --user --unit=wechat-auto-restart -q \
    --setenv=WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" \
    --setenv=XDG_SESSION_TYPE="${XDG_SESSION_TYPE:-wayland}" \
    /usr/bin/wechat 2>>"$HOME/.local/state/wechat-rime-restart.log" &
disown

sleep 3
if pgrep -x wechat >/dev/null 2>&1; then
    notify-send -a "wechat-rime-watcher" "$NOTIFY_TITLE" "微信已重启" -t 5000
else
    notify-send -a "wechat-rime-watcher" "$NOTIFY_TITLE" "微信重启失败" -u critical -t 10000
fi
