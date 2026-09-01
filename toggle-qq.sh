#!/bin/sh

# Open QQ on Wayland (GNOME) — bring the QQ window to front, or launch it if not running.
#
# Note: Unlike the WeChat script, this can't use wmctrl/xprop (X11-only, useless on Wayland).
# QQ registers its tray icon as an anonymous StatusNotifierItem service (e.g. :1.160),
# so we find the service owned by the qq process and call Activate on it.
# IMPORTANT: do NOT just run `linuxqq` to "focus" — QQ has no Electron singleton lock,
# so re-invoking it spawns a SECOND instance instead of focusing the existing window.

# If QQ is already running, activate its tray StatusNotifierItem
if pgrep -x qq >/dev/null 2>&1; then
    QQ_PID=$(pgrep -x qq | head -1)
    # Try every DBus service owned by the qq process (the tray SNI is anonymous, matched by PID)
    for SRV in $(busctl --user list | awk -v pid="$QQ_PID" '$2 == pid {print $1}'); do
        if busctl --user call "$SRV" /StatusNotifierItem org.kde.StatusNotifierItem Activate "ii" 0 0 >/dev/null 2>&1; then
            exit 0
        fi
    done
    exit 0
fi

# QQ is not running -> launch it
linuxqq >/dev/null 2>&1 &
disown
exit 0
