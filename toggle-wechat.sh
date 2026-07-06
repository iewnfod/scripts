#!/bin/sh

# Open / Hide WeChat on Arch Linux

# If Wechat window exist
WIN_INFO=$(wmctrl -l | grep -i -E "微信|WeChat" | head -1)
if [ -n "$WIN_INFO" ]; then
    WIN_ID=$(echo "$WIN_INFO" | awk '{print $1}')
    # Get currently active window ID
    ACTIVE_WIN=$(xprop -root _NET_ACTIVE_WINDOW | awk -F ' ' '{print $5}')
    if [ "$WIN_ID" = "$ACTIVE_WIN" ]; then
        # WeChat is in foreground -> close it
        wmctrl -i -c "$WIN_ID"
    else
        # WeChat exists but not active -> bring to front
        wmctrl -i -a "$WIN_ID"
    fi
    exit 0
fi

# Try send message to wechat tray
WECHAT_SERVICE=$(busctl --user list | awk -v pid="$(pgrep -x wechat)" '$2 == pid && $1 ~ /^org\.kde\.StatusNotifierItem/ {print $1}')
if [ ! -z "$WECHAT_SERVICE" ]; then
    busctl --user call "$WECHAT_SERVICE" /StatusNotifierItem org.kde.StatusNotifierItem Activate "ii" 0 0
    exit 0
fi

# Try open run wechat directly
if command -v wechat >/dev/null 2>&1; then
    wechat &
    exit 0
fi
