#!/bin/bash
# vision-api.sh — vision_analyze 后端切到 Qwen API (DashScope 国内站)
# 用法: vision-api.sh [plus|max]  默认 plus (¥1.6/¥6.4, 性价比)
#       max = qwen3.8-max ($2/$6, 复杂 UI/小字场景)
# 需要 ~/.hermes/.env 里有 DASHSCOPE_API_KEY
set -e
MODEL="${1:-plus}"
case "$MODEL" in
  plus) MODEL_ID=qwen3.7-plus ;;
  max)  MODEL_ID=qwen3.8-max ;;
  *)    echo "未知模型: $MODEL (用 plus 或 max)"; exit 1 ;;
esac
echo "▸ 切换视觉后端 → Qwen API ($MODEL_ID, dashscope 国内)"
hermes config set auxiliary.vision.provider custom
hermes config set auxiliary.vision.model "$MODEL_ID"
hermes config set auxiliary.vision.base_url https://dashscope.aliyuncs.com/compatible-mode/v1
hermes config set auxiliary.vision.api_key '${env:DASHSCOPE_API_KEY}'
echo "✅ 已切到 $MODEL_ID。验证: hermes config get auxiliary.vision"
