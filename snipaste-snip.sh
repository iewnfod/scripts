#!/bin/bash
#
# snipaste-snip.sh — 通过 DBus StatusNotifierItem 触发 Snipaste 截图
#
# Snipaste Linux 版没有命令行接口, 但注册了托盘项 (StatusNotifierItem)。
# 本脚本模拟"左键点击托盘图标" (Activate), 触发截图。
# DBus 连接名是动态的, 脚本按进程名动态查找, 无需硬编码。
#
# 用法:
#   snipaste-snip.sh         # 触发截图
#
# 绑定全局快捷键:
#   GNOME 设置 → 键盘 → 查看及自定义快捷键 → 自定义快捷键 → 添加
#   命令填: /home/muyunxi/.hermes/scripts/snipaste-snip.sh
#
set -euo pipefail

# 找到 Snipaste 进程对应的 DBus 连接名 (可能有多个连接, 取注册了 StatusNotifierItem 的那个)
SNI_CONN=""
find_sni() {
    for conn in $(busctl --user list --no-legend 2>/dev/null | awk '$3 == "Snipaste" {print $1}'); do
        if busctl --user tree "$conn" 2>/dev/null | grep -q "StatusNotifierItem"; then
            printf '%s' "$conn"
            return 0
        fi
    done
    return 1
}

# Snipaste 运行日久偶发把托盘项 (StatusNotifierItem) 弄丢 (进程和 DBus 连接还在但对象没了)。
# 兜底: 找不到托盘项 -> 没在跑就直接启动, 在跑则重启, 然后等托盘项注册。
SNI_CONN="$(find_sni || true)"
if [[ -z "$SNI_CONN" ]]; then
    if pgrep -x Snipaste >/dev/null 2>&1; then
        echo "Snipaste 托盘项丢失, 自动重启 Snipaste..." >&2
        pkill -x Snipaste 2>/dev/null || true
        for _ in $(seq 1 20); do pgrep -x Snipaste >/dev/null 2>&1 || break; sleep 0.5; done
    else
        echo "Snipaste 未运行, 自动启动..." >&2
    fi
    setsid /opt/snipaste/bin/Snipaste >/dev/null 2>&1 </dev/null &
    for _ in $(seq 1 30); do
        SNI_CONN="$(find_sni || true)"
        [[ -n "$SNI_CONN" ]] && break
        sleep 0.5
    done
fi

if [[ -z "$SNI_CONN" ]]; then
    echo "Snipaste 未运行或托盘项未注册" >&2
    exit 1
fi

# Activate(x, y): 等价于左键点击托盘图标 (Snipaste 默认行为 = 触发截图)
busctl --user call "$SNI_CONN" /StatusNotifierItem org.kde.StatusNotifierItem Activate ii 0 0
