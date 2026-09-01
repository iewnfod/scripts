#!/bin/bash
# start-vision-server.sh — 启动本地视觉模型服务 (llama-server + Qwen3.5-9B-VL)
# 配置: Qwen3.5-9B-Unredacted-MAX (Q8_0 + mmproj), 0.0.0.0:1236, 全量进 GPU
# 用途: 内网访问 (局域网/Tailscale), 视觉分析兜底, 思考默认关闭
# 用法: bash ~/Documents/GitHub/scripts/start-vision-server.sh
#       (已有服务在跑时会提示并跳过)

PORT=1236
MODEL="/home/muyunxi/.lmstudio/models/mradermacher/Qwen3.5-9B-Unredacted-MAX-GGUF/Qwen3.5-9B-Unredacted-MAX.Q8_0.gguf"
MMPROJ="/home/muyunxi/.lmstudio/models/mradermacher/Qwen3.5-9B-Unredacted-MAX-GGUF/Qwen3.5-9B-Unredacted-MAX.mmproj-f16.gguf"
LOG="/tmp/vision_server.log"

# 已就绪?
if curl -s --max-time 2 "http://127.0.0.1:$PORT/v1/models" >/dev/null 2>&1; then
    echo "✅ 视觉服务已在运行 (port $PORT), 无需重复启动"
    exit 0
fi

# 防火墙放行 (需要 pkexec 授权; 已放行会跳过)
if ! grep -q "1236" /etc/ufw/user.rules 2>/dev/null; then
    echo "▸ 放行防火墙 1236/tcp ..."
    pkexec ufw allow 1236/tcp 2>/dev/null || echo "  (跳过, 稍后手动: sudo ufw allow 1236/tcp)"
fi

echo "▸ 启动视觉模型 (Qwen3.5-9B-VL, 0.0.0.0:$PORT) ..."
nohup /usr/sbin/llama-server \
    -m "$MODEL" \
    --mmproj "$MMPROJ" \
    --host 0.0.0.0 \
    --port "$PORT" \
    -ngl 99 \
    --alias qwen3.5-vl \
    --reasoning off \
    > "$LOG" 2>&1 &

echo "PID: $!"
echo "日志: $LOG"

# 等待就绪 (模型加载约 10-30s)
for i in $(seq 1 60); do
    if curl -s --max-time 2 "http://127.0.0.1:$PORT/v1/models" >/dev/null 2>&1; then
        echo "✅ 服务就绪 (port $PORT)"
        echo "   内网访问: curl http://$(hostname -I 2>/dev/null | awk '{print $1}'):$PORT/v1/models"
        exit 0
    fi
    sleep 1
done

echo "❌ 启动失败, 看 $LOG"
exit 1
