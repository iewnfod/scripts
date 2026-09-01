#!/bin/bash
# vision-local.sh — vision_analyze 后端切回本地 llama-server (备用, 免费)
# 需要先确保本地视觉服务在跑: bash ~/.hermes/scripts/ensure_vision.sh
set -e
echo "▸ 切换视觉后端 → 本地 llama-server (Qwen3.5-9B-VL, :1236)"
hermes config set auxiliary.vision.provider custom
hermes config set auxiliary.vision.model qwen3.5-9b-unredacted-max
hermes config set auxiliary.vision.base_url http://127.0.0.1:1236/v1
hermes config set auxiliary.vision.api_key ''
echo "✅ 已切回本地。验证: hermes config get auxiliary.vision"
