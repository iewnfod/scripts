#!/bin/bash
# shellcheck disable=SC2154
#
# gh-sync.sh — 将 GitHub 仓库镜像同步到 Forgejo(git.iewnfod.com)
# Forgejo API 与 Gogs 同源兼容;变量名沿用 GOGS_* 以保持 .env 不变
# 输出风格模仿 yay / makepkg（==> 箭头 + pacman 进度条）
#
set -euo pipefail

# ─────────────────────────── yay/makepkg 风格输出 ───────────────────────────
# 终端输出且未设置 NO_COLOR 时启用颜色，否则纯文本
# 绿色 ==>: 动作/结果状态行；蓝色 ==>: 小节标题； -> : 每个仓库的处理行

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    readonly BOLD=$'\e[1m' BLUE=$'\e[1;34m' GREEN=$'\e[32m' \
             YELLOW=$'\e[1;33m' RED=$'\e[1;31m' DIM=$'\e[2m' RESET=$'\e[0m'
else
    readonly BOLD='' BLUE='' GREEN='' YELLOW='' RED='' DIM='' RESET=''
fi

# ==> 动作/结果状态行（绿色箭头，同 "==> 正在查找更新..." / "==> 没有可用的更新"）
status() { printf '%s\n' "${BOLD}${GREEN}==>${RESET} $*"; }

# ==> 小节标题（蓝色箭头，同 "==> 孤立包:"，后面跟纯文本内容）
title() { printf '%s\n' "${BOLD}${BLUE}==>${RESET} $*"; }

# 缩进的普通状态行（同 pacman 的 " there is nothing to do"）
info() { printf '  %s\n' "$*"; }

# warning: ...（黄色前缀）
warn() { printf '%s\n' "${BOLD}${YELLOW}==> WARNING:${RESET} $*" >&2; }

# error: ...（红色前缀）
error() { printf '%s\n' "${BOLD}${RED}==> ERROR:${RESET} $*" >&2; }

# [######################] 100%（绿色进度条，同 pacman 事务输出）
bar_ok() { printf '  [%s######################%s] 100%%\n' "$GREEN" "$RESET"; }

# [----------------------] failed（红色失败标记）
bar_fail() { printf '  [%s----------------------%s] %sfailed%s\n' "$RED" "$RESET" "$RED" "$RESET"; }

# [----------------------] skipped（黄色跳过标记）
bar_skip() { printf '  [%s----------------------%s] %sskipped%s\n' "$YELLOW" "$RESET" "$YELLOW" "$RESET"; }

# ─────────────────────────── 加载与校验环境 ───────────────────────────

status "Loading .env file..."
if [ ! -f .env ]; then
    error ".env file not found in $(pwd)"
    exit 1
fi
# .env 提供: GOGS_HOST, GOGS_UA, GOGS_TOKEN, GOGS_USER, GITHUB_TOKEN
source .env

# 可选变量默认值
GOGS_UA="${GOGS_UA:-cf-pass-forgejo/1.0}"
SKIP_FORKS="${SKIP_FORKS:-false}"
SKIP_ARCHIVED="${SKIP_ARCHIVED:-false}"
SKIP_MIRRORED="${SKIP_MIRRORED:-false}"
# EXCLUDE_REPOS: 不同步的仓库，逗号/空格/分号分隔，可写 owner/repo 或只写 repo
# 例: EXCLUDE_REPOS="owner/big-data, legacy-repo"
EXCLUDE_REPOS="${EXCLUDE_REPOS:-}"

# 分隔符统一成换行后转成 jq 数组，供下面 jq 过滤时精确匹配
# （split+map 本身已返回数组，外面不能再包 []，否则会变成双重数组）
exclude_json=$(jq -cn --arg raw "$EXCLUDE_REPOS" \
    '$raw | gsub("[,;[:space:]]+"; "\n") | split("\n") | map(select(length > 0))')

# 归一化：去掉 GOGS_HOST 误带的协议前缀和末尾斜杠，避免拼出非法 URL
GOGS_HOST="${GOGS_HOST#http://}"
GOGS_HOST="${GOGS_HOST#https://}"
GOGS_HOST="${GOGS_HOST%/}"

# 统一转成小写布尔值
lower_bool() {
    case "${1,,}" in true | yes | 1) echo "true" ;; *) echo "false" ;; esac
}
SKIP_FORKS_B=$(lower_bool "$SKIP_FORKS")
SKIP_ARCHIVED_B=$(lower_bool "$SKIP_ARCHIVED")
SKIP_MIRRORED_B=$(lower_bool "$SKIP_MIRRORED")

status "Validating environment..."
missing=()

# ${!var:-} 动态取变量值；缺失的必填项和缺失的命令集中报错
for var in GOGS_HOST GOGS_USER GOGS_TOKEN GITHUB_TOKEN; do
    [ -n "${!var:-}" ] || missing+=("$var")
done
for cmd in curl jq gh; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("command: $cmd")
done

if [ ${#missing[@]} -ne 0 ]; then
    error "missing required environment variables or commands:"
    for item in "${missing[@]}"; do
        printf '    %s%s%s\n' "$RED" "$item" "$RESET" >&2
    done
    exit 1
fi

# ─────────────────────────── 配置回显 ───────────────────────────

title "Configuration"
printf '  %-16s %s\n' "Forgejo Host" "$GOGS_HOST"
printf '  %-16s %s\n' "Forgejo User" "$GOGS_USER"
printf '  %-16s %s\n' "User-Agent" "$GOGS_UA"
printf '  %-16s %s\n' "Forgejo Token" "${GREEN}provided${RESET}"
printf '  %-16s %s\n' "GitHub Token" "${GREEN}provided${RESET}"
printf '  %-16s %s\n' "Skip Forks" "$SKIP_FORKS_B"
printf '  %-16s %s\n' "Skip Archived" "$SKIP_ARCHIVED_B"
printf '  %-16s %s\n' "Skip Mirrored" "$SKIP_MIRRORED_B"
printf '  %-16s %s\n' "Exclude Repos" "$(jq -r 'if length == 0 then "none" else join(", ") end' <<<"$exclude_json")"
echo

# ─────────────────────────── Gogs API 请求 ───────────────────────────
# 失败时不直接打印（避免打断进度条行），把原因写入全局 req_error 并返回非零

req_error=""

get_gogs() {
    local endpoint=$1 response http_code body
    response=$(curl -sS --location --max-time 60 \
        -w '\n%{http_code}' \
        --header "User-Agent: $GOGS_UA" \
        --header "Authorization: token $GOGS_TOKEN" \
        "https://$GOGS_HOST/api/v1$endpoint" 2>/dev/null) || {
        req_error="connection failed (curl exit $?)"
        return 1
    }
    http_code=$(printf '%s' "$response" | tail -n 1)
    body=$(printf '%s' "$response" | sed '$d')
    if [ "$http_code" != "200" ]; then
        req_error="HTTP $http_code: $(printf '%s' "$body" | head -n 1 | cut -c1-100)"
        return 1
    fi
    printf '%s\n' "$body"
}

post_gogs() {
    local endpoint=$1 data=$2 response http_code body
    # migrate 会同步执行 clone，超时放宽到 600s
    response=$(curl -sS --location --max-time 600 \
        -X POST -w '\n%{http_code}' \
        --header "User-Agent: $GOGS_UA" \
        --header "Authorization: token $GOGS_TOKEN" \
        --header "Content-Type: application/json" \
        --data "$data" \
        "https://$GOGS_HOST/api/v1$endpoint" 2>/dev/null) || {
        req_error="connection failed (curl exit $?)"
        return 1
    }
    http_code=$(printf '%s' "$response" | tail -n 1)
    body=$(printf '%s' "$response" | sed '$d')
    # migrate 成功返回 201（部分版本 200），mirror-sync 成功返回 202（已加入同步队列）
    if [ "$http_code" != "200" ] && [ "$http_code" != "201" ] && [ "$http_code" != "202" ]; then
        req_error="HTTP $http_code: $(printf '%s' "$body" | head -n 1 | cut -c1-100)"
        return 1
    fi
    printf '%s\n' "$body"
}

# ─────────────────────────── 获取 GitHub 仓库 ───────────────────────────

status "Fetching GitHub repositories..."
if ! gh_repos_raw=$(gh repo list --limit 9999 --json nameWithOwner,isPrivate,isFork,isArchived); then
    error "failed to fetch GitHub repositories"
    exit 1
fi
total_count=$(jq 'length' <<<"$gh_repos_raw")

# 按 SKIP_FORKS / SKIP_ARCHIVED / EXCLUDE_REPOS 过滤
# 排除项精确匹配 nameWithOwner(owner/repo) 或去掉 owner 前缀后的短名(同循环里的 repo_name)
gh_repos=$(jq -c --argjson skipF "$SKIP_FORKS_B" --argjson skipA "$SKIP_ARCHIVED_B" --argjson excl "$exclude_json" \
    '[.[] | . as $r
      | ($r.nameWithOwner | split("/")[1]) as $n
      | select((($r.isFork and $skipF)
                or ($r.isArchived and $skipA)
                or any($excl[]; . == $r.nameWithOwner or . == $n)) | not)]' <<<"$gh_repos_raw")
sync_total=$(jq 'length' <<<"$gh_repos")
skipped_count=$((total_count - sync_total))

info "$total_count repositories found, $sync_total to sync"
if [ "$skipped_count" -gt 0 ]; then
    info "$skipped_count skipped"
fi

if [ "$sync_total" -eq 0 ]; then
    status "Nothing to do"
    exit 0
fi

# ─────────────────────────── 获取 Forgejo 信息 ───────────────────────────
# Forgejo /api/v1/user/repos 有分页(每页最多 50),需要翻页收集全量

status "Fetching Forgejo repositories..."
gogs_repos="[]"
repos_page=1
while :; do
    if ! page_json=$(get_gogs "/user/repos?limit=50&page=$repos_page"); then
        error "failed to fetch Forgejo repositories (page $repos_page, $req_error)"
        exit 1
    fi
    page_count=$(jq 'length' <<<"$page_json")
    gogs_repos=$(jq -s 'add' <<<"$gogs_repos
$page_json")
    # 不足一整页说明已是最后一页
    [ "$page_count" -lt 50 ] && break
    repos_page=$((repos_page + 1))
done
gogs_repo_count=$(jq 'length' <<<"$gogs_repos")
# 已有仓库名列表，用 -xF 固定字符串整行精确匹配（仓库名含 . 等字符时不会被当成正则）
gogs_repo_names=$(jq -r '.[].name' <<<"$gogs_repos")
# 其中真正的 mirror 仓库（mirror-sync 只对 mirror 有效，普通仓库调用会返回 404）
gogs_mirror_names=$(jq -r '.[] | select(.mirror == true) | .name' <<<"$gogs_repos")
info "$gogs_repo_count repositories already in Forgejo"

status "Fetching Forgejo user info..."
if ! gogs_user_info=$(get_gogs "/user"); then
    error "failed to fetch Forgejo user info ($req_error)"
    exit 1
fi
# uid 只用于创建镜像的 payload，不显示（隐私信息）
gogs_uid=$(jq -r '.id' <<<"$gogs_user_info")

# ─────────────────────────── 同步 ───────────────────────────

status "Synchronizing repositories..."

synced=0
created=0
failed=0
skipped=0
i=0

# 用进程替换代替管道，避免 while 运行在子 shell（计数器才能保留）
while IFS= read -r repo; do
    i=$((i + 1))
    IFS=$'\t' read -r repo_full is_private <<<"$(jq -r '[.nameWithOwner, .isPrivate] | @tsv' <<<"$repo")"
    repo_name=${repo_full#*/}

    if [ "$SKIP_MIRRORED_B" = "true" ] && grep -qxF -- "$repo_name" <<<"$gogs_repo_names"; then
        # SKIP_MIRRORED=true：已存在的一律跳过（mirror 仓库 Gogs 会定期自动拉取），只新建缺失的
        printf '%s ->%s (%*d/%d) %-32s ' "$BOLD" "$RESET" "${#sync_total}" "$i" "$sync_total" "skipping $repo_name"
        bar_skip
        skipped=$((skipped + 1))
    elif grep -qxF -- "$repo_name" <<<"$gogs_mirror_names"; then
        # 已存在且是 mirror：触发镜像同步（成功返回 202 = 已加入同步队列）
        printf '%s ->%s (%*d/%d) %-32s ' "$BOLD" "$RESET" "${#sync_total}" "$i" "$sync_total" "syncing $repo_name"
        if post_gogs "/repos/$GOGS_USER/$repo_name/mirror-sync" '{}' >/dev/null; then
            bar_ok
            synced=$((synced + 1))
        else
            bar_fail
            error "failed to sync '$repo_name' ($req_error)"
            failed=$((failed + 1))
        fi
    elif grep -qxF -- "$repo_name" <<<"$gogs_repo_names"; then
        # 已存在但不是 mirror（如手动创建的普通仓库）：镜像同步无意义，跳过
        printf '%s ->%s (%*d/%d) %-32s ' "$BOLD" "$RESET" "${#sync_total}" "$i" "$sync_total" "skipping $repo_name"
        bar_skip
        skipped=$((skipped + 1))
    else
        # 不存在：创建镜像。Forgejo 不允许 clone_addr 内嵌凭证，
        # 私有仓库的 GitHub Token 必须放在独立的 auth_token 字段
        printf '%s ->%s (%*d/%d) %-32s ' "$BOLD" "$RESET" "${#sync_total}" "$i" "$sync_total" "creating $repo_name"
        clone_url="https://github.com/${repo_full}.git"

        if [ "$is_private" = "true" ]; then
            payload=$(jq -n \
                --arg clone_addr "$clone_url" \
                --arg auth_token "$GITHUB_TOKEN" \
                --arg uid "$gogs_uid" \
                --arg repo_name "$repo_name" \
                '{
                    clone_addr: $clone_addr,
                    auth_token: $auth_token,
                    uid: ($uid | tonumber),
                    repo_name: $repo_name,
                    mirror: true,
                    private: true
                }')
        else
            payload=$(jq -n \
                --arg clone_addr "$clone_url" \
                --arg uid "$gogs_uid" \
                --arg repo_name "$repo_name" \
                '{
                    clone_addr: $clone_addr,
                    uid: ($uid | tonumber),
                    repo_name: $repo_name,
                    mirror: true,
                    private: true
                }')
        fi

        if post_gogs "/repos/migrate" "$payload" >/dev/null; then
            bar_ok
            created=$((created + 1))
        else
            bar_fail
            error "failed to create mirror '$repo_name' ($req_error)"
            failed=$((failed + 1))
        fi
    fi
done < <(jq -c '.[]' <<<"$gh_repos")

# ─────────────────────────── 汇总 ───────────────────────────

echo
status "Synchronization complete"
info "synced: $synced, created: $created, failed: $failed, skipped: $skipped (of $sync_total)"

# 有失败时以非零码退出
if [ "$failed" -gt 0 ]; then
    error "$failed repositories failed to synchronize"
    exit 1
fi
