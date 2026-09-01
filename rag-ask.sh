#!/usr/bin/env bash
# rag-ask.sh — 调用自部署 AnythingLLM 知识库问答
# 用法: rag-ask.sh "问题" [workspace] [mode]
#   workspace 默认 hku,mode 默认 chat(chat=带模型推理, query=纯检索)
set -euo pipefail
source ~/.hermes/.env

Q="${1:?用法: rag-ask.sh '问题' [workspace] [mode]}"
WS="${2:-hku}"
MODE="${3:-chat}"

curl -s -A "Hermes-Agent" -X POST "https://rag.iewnfod.com/api/v1/workspace/$WS/chat" \
  -H "Authorization: Bearer $ANYTHINGLLM_API_KEY" \
  -H "Content-Type: application/json" \
  -d "$(python3 -c "import json,sys; print(json.dumps({'message': sys.argv[1], 'mode': sys.argv[2]}))" "$Q" "$MODE")" \
  --max-time 120 | python3 -c "
import json, sys
d = json.load(sys.stdin)
import re
text = d.get('textResponse', d.get('error', '无响应'))
# 去掉 GLM 的 <think>...</think> 思维链
text = re.sub(r'<think>.*?</think>', '', text, flags=re.S).strip()
print(text)
srcs = d.get('sources') or []
if srcs:
    print('\n--- 引用来源 ---')
    for s in srcs:
        print('•', s.get('title', '?'), s.get('chunkScore', ''))
"
