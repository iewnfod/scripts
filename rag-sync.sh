#!/usr/bin/env bash
# rag-sync.sh — 同步 ~/Nextcloud/HKU 的讲义/文档到自部署 AnythingLLM HKU 工作区
# 由 hermes cron 调用; 也可手动跑: rag-sync.sh [-n]
# 原理: 每个文件的"身份指纹" = sha256(相对路径|mtime|size) 前10位, 写进文档标题
#       "stem [rag:hash]"。服务端已有同名指纹标题 → 跳过(幂等增量)。
#       内容变了 → /system/remove-documents 删旧版 → 重新上传嵌入。
#       本地只增不删: 删掉的文件在服务端保留, 需手动清理。
set -uo pipefail

DRY=0
[[ "${1:-}" == "-n" || "${1:-}" == "--dry-run" ]] && DRY=1

source "$HOME/.hermes/.env"
UA="Hermes-Agent"            # ⚠️ 必须带, 否则被 Cloudflare 拦
BASE="https://rag.iewnfod.com/api/v1"
WS="hku"
SRC="$HOME/Nextcloud/HKU"
STATE="$HOME/.cache/rag-sync-state.tsv"  # rel<TAB>hash, 用于检测内容变更
LOCK=/tmp/rag-sync.lock
RETRY_WAIT=45                # 上传失败后重试等待(秒)
MAX_RETRIES=4                # 每个文件最大尝试次数(504/522 大文件常在第2-3次过)

ts() { date "+%H:%M:%S"; }

exec 9>"$LOCK" && flock -n 9 || { echo "[$(ts)] 另一个 rag-sync 在跑, 退出"; exit 0; }

EXTS="pdf pptx ppt docx doc txt md csv json epub"
SKIP_DIRS=("Apply Documents" "hk visa")   # 非讲义, 不同步

hash_of() { # $1=相对路径 → 指纹
  local f="$SRC/$1"
  printf '%s|%s|%s' "$1" "$(stat -c %Y "$f")" "$(stat -c %s "$f")" | sha256sum | cut -c1-10
}

human_size() { # $1=字节
  local s=$1
  if (( s >= 1048576 )); then echo "$(( s / 1048576 )).$(( (s % 1048576) * 10 / 1048576 ))MB"
  elif (( s >= 1024 )); then echo "$(( s / 1024 ))KB"
  else echo "${s}B"; fi
}

echo "[$(ts)] 🚀 rag-sync 启动 (dry-run: $DRY)"

# ---------- 1. 拉取服务端现有文档 (stem 集合, 用于判断 mode=update; ⚠️ 上传接口的
# metadata.title 不会带 [rag:hash] 后缀, 所以服务端标题只能按 stem 匹配) ----------
echo "[$(ts)] 📡 拉取服务端工作区文档列表..."
declare -A SRV_TITLES
ws_code=$(curl -s -A "$UA" -H "Authorization: Bearer $ANYTHINGLLM_API_KEY" \
  --max-time 60 -w "%{http_code}" -o /tmp/rag-sync-ws.json "$BASE/workspace/$WS")
if [[ "$ws_code" != "200" ]]; then
  echo "[$(ts)] ❌ 拉取工作区失败 http=$ws_code, 退出"
  exit 1
fi
while IFS=$'\t' read -r t l; do
  [[ -z "$t" ]] && continue
  SRV_TITLES["$t"]="$l"
done < <(python3 -c "
import json
try: d=json.load(open('/tmp/rag-sync-ws.json'))
except Exception: raise SystemExit
for w in d.get('workspace',[]):
    for doc in w.get('documents',[]):
        try: meta=json.loads(doc.get('metadata','') or '{}')
        except Exception: continue
        print(meta.get('title','') + '\t' + doc.get('docpath',''))
")
echo "[$(ts)] 📡 服务端现有 ${#SRV_TITLES[@]} 个文档"

declare -A TODO   # rel → "hash mode title"
ADDED=0 UPDATED=0 SKIPPED=0 FAILED=0
declare -A LOCAL_HASH   # 本地 state: rel → 上次成功上传的指纹
while IFS=$'\t' read -r rel h; do
  [[ -n "$rel" ]] && LOCAL_HASH["$rel"]="$h"
done < "$STATE"

# ---------- 2. 遍历本地文件, 算出待同步清单 ----------
scanned=0
while IFS= read -r -d '' f; do
  rel="${f#"$SRC"/}"
  base=$(basename "$f"); ext="${base##*.}"; ext="${ext,,}"
  case " $EXTS " in *" $ext "*) ;; *) continue ;; esac
  skip=0
  for d in "${SKIP_DIRS[@]}"; do [[ "$rel" == "$d"/* ]] && { skip=1; break; }; done
  [[ $skip -eq 1 ]] && continue
  scanned=$((scanned+1))

  hash=$(hash_of "$rel")
  stem="${base%.*}"

  # 权威判断: 本地 state 里有相同指纹 → 已上传过, 跳过
  if [[ "${LOCAL_HASH[$rel]:-}" == "$hash" ]]; then
    ((SKIPPED++)) || true
    continue
  fi

  # 服务端已有同 stem 的文件(state 丢失/首次迁移场景):
  #   指纹相同则视为已传, 只补 state; 不同则按 update 处理
  srv_has_stem=0
  for t in "${!SRV_TITLES[@]}"; do
    [[ "$t" == "$stem"* ]] && srv_has_stem=1 && break
  done
  if (( srv_has_stem )); then
    mode=update
    # update 时会先删服务端旧版再传, 这里还要处理"其实内容没变"的首次迁移:
    # state 里 rel 不存在 → 首次迁移, 传完会多一份旧版, 由用户手动清理(state 已标注)
    if [[ -z "${LOCAL_HASH[$rel]:-}" ]]; then
      mode=migrate   # 服务端已有同名(旧版), state 没记录 → 补传并记录, 不删旧版(保守)
    fi
  else
    mode=add
  fi
  TODO[$rel]="$hash $mode $stem"
  echo "[$(ts)] 🔍 待同步($mode): $rel ($(human_size "$(stat -c %s "$f")"))"
done < <(find "$SRC" -type f -print0 | sort -z)
echo "[$(ts)] 🔍 扫描完成: 共 $scanned 个支持文件, 待同步 ${#TODO[@]}, 无变化 $SKIPPED"

# ---------- 3. 执行 ----------
for rel in "${!TODO[@]}"; do
  read -r hash mode stem <<< "${TODO[$rel]}"
  if [[ $DRY -eq 1 ]]; then
    echo "[$(ts)] [dry] [$mode] $rel"
    continue
  fi
  fsize=$(human_size "$(stat -c %s "$SRC/$rel")")
  echo "[$(ts)] ⬆️  开始上传($mode): $rel ($fsize)"

  # 3a. update 模式: 先删服务端同 stem 的旧指纹版本 (migrate 不删, 保守)
  if [[ "$mode" == "update" ]]; then
    old_locs=()
    for t in "${!SRV_TITLES[@]}"; do
      [[ "$t" == "$stem"* ]] && old_locs+=("${SRV_TITLES[$t]}")
    done
    if ((${#old_locs[@]})); then
      echo "[$(ts)] 🗑️  删除旧版本 x${#old_locs[@]}"
      json=$(python3 -c "import json,sys; print(json.dumps({'names': sys.argv[1:]}))" "${old_locs[@]}")
      dcode=$(curl -s -A "$UA" -H "Authorization: Bearer $ANYTHINGLLM_API_KEY" \
        -H "Content-Type: application/json" -X DELETE "$BASE/system/remove-documents" \
        -d "$json" --max-time 120 -o /dev/null -w "%{http_code}")
      echo "[$(ts)] 🗑️  删除完成 http=$dcode"
    fi
  fi

  # 3b. 上传文件(带重试)
  loc=""
  try=1
  while (( try <= MAX_RETRIES )); do
    resp=$(curl -s -A "$UA" -H "Authorization: Bearer $ANYTHINGLLM_API_KEY" \
      --max-time 300 -w "\n%{http_code}" -F "file=@$SRC/$rel" "$BASE/document/upload")
    code="${resp##*$'\n'}"; body="${resp%$'\n'*}"
    if [[ "$code" == "200" ]]; then
      loc=$(python3 -c "import json,sys
try: print(json.loads(sys.stdin.read())['documents'][0]['location'])
except Exception: sys.exit(1)" <<< "$body")
      if [[ -n "$loc" ]]; then break; fi
      echo "[$(ts)] ⚠️ 上传响应解析失败(第 $try 次)"
    else
      echo "[$(ts)] ⚠️ 上传 http=$code (第 $try/$MAX_RETRIES 次)"
    fi
    try=$((try+1))
    (( try <= MAX_RETRIES )) && { echo "[$(ts)] ⏳ ${RETRY_WAIT}s 后重试..."; sleep "$RETRY_WAIT"; }
  done
  if [[ -z "$loc" ]]; then
    echo "[$(ts)] ❌ 放弃上传: $rel"
    ((FAILED++)) || true
    continue
  fi

  # 3c. 嵌入工作区
  echo "[$(ts)] 🧠 嵌入向量..."
  code=$(curl -s -A "$UA" -H "Authorization: Bearer $ANYTHINGLLM_API_KEY" \
    -H "Content-Type: application/json" --max-time 600 \
    -X POST "$BASE/workspace/$WS/update-embeddings" \
    -d "{\"adds\":[\"$loc\"]}" -o /dev/null -w "%{http_code}")
  if [[ "$code" != "200" ]]; then
    echo "[$(ts)] ❌ 嵌入失败 http=$code: $rel"
    ((FAILED++)) || true
    continue
  fi

  # 3d. 成功 → 更新本地状态
  case "$mode" in
    update)
      grep -vF "$rel"$'\t' "$STATE" 2>/dev/null > "$STATE.tmp" || true
      mv "$STATE.tmp" "$STATE"
      echo "[$(ts)] 🔄 更新完成: $rel"
      ((UPDATED++)) || true
      ;;
    migrate)
      echo "[$(ts)] 📎 迁移补记录: $rel (服务端旧版未删, 如有重复请手动清理)"
      ((UPDATED++)) || true
      ;;
    *)
      echo "[$(ts)] ✅ 上传完成: $rel"
      ((ADDED++)) || true
      ;;
  esac
  printf '%s\t%s\n' "$rel" "$hash" >> "$STATE"
done

# ---------- 4. 清理 state 里已消失的文件 ----------
if [[ $DRY -eq 0 && -s "$STATE" ]]; then
  tmp=$(mktemp)
  while IFS=$'\t' read -r rel _; do
    [[ -f "$SRC/$rel" ]] && printf '%s\t%s\n' "$rel" "$(hash_of "$rel")" >> "$tmp"
  done < "$STATE"
  sort -u -o "$tmp" "$tmp" && mv "$tmp" "$STATE"
fi

# ---------- 5. 汇总 ----------
echo "[$(ts)] 🏁 rag-sync 结束"
total=$((ADDED+UPDATED))
if (( total == 0 && FAILED == 0 )); then
  echo "[$(ts)] 无变化, 本次结束"
  echo "[SILENT]"   # cron: 无变化不打扰
  exit 0
fi
if (( total > 0 )); then
  echo "📚 知识库同步完成: 新增 $ADDED / 更新 $UPDATED / 无变化跳过 $SKIPPED"
fi
if (( FAILED > 0 )); then
  echo "⚠️ 失败 $FAILED 个"
  exit 1
fi
exit 0
