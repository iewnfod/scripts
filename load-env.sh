#!/usr/bin/env bash
# load-env.sh — 把当前目录(或指定目录)下 .env / .env.local 中的变量 export 到当前终端
# .env.local 优先级高于 .env (同名变量会覆盖)
#
# 用法:
#   source ./load-env.sh            # 加载当前目录
#   source ./load-env.sh ~/myproj   # 加载指定目录
#
# 注意: 必须 source 运行, 直接执行只会在子进程里生效, 无法修改当前 shell

# 直接执行时给出提示并退出 (仅在 bash 下可检测)
if [ -n "${BASH_VERSION:-}" ] && [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "错误: 请用 source 运行, 否则变量无法进入当前终端:" >&2
  echo "  source $0" >&2
  exit 1
fi

_env_dir="${1:-$PWD}"

# 逐行解析并 export 单个文件; 用重定向而非管道, 保证 export 发生在当前 shell
_load_env_file() {
  local line key value count=0
  while IFS= read -r line || [ -n "$line" ]; do
    # 去掉首尾空白
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"

    # 跳过空行和注释行
    case "$line" in ''|'#'*) continue ;; esac

    # 去掉可选的 export 前缀
    line="${line#export }"

    case "$line" in
      *=*) ;;
      *) echo "load-env: 忽略无法解析的行: $line" >&2; continue ;;
    esac

    key="${line%%=*}"
    value="${line#*=}"
    # 去掉 key 首尾空白
    key="${key#"${key%%[![:space:]]*}"}"
    key="${key%"${key##*[![:space:]]}"}"

    # 变量名必须是合法标识符
    case "$key" in
      [!A-Za-z_]*|*[!A-Za-z0-9_]*)
        echo "load-env: 忽略非法变量名: $key" >&2; continue ;;
    esac

    if [ "${value:0:1}" = '"' ]; then
      # 双引号: 取到结束引号为止, 值内允许 $var 展开
      value="${value#\"}"; value="${value%%\"*}"
      case "$value" in *'$'*) eval "value=\"$value\"" ;; esac
    elif [ "${value:0:1}" = "'" ]; then
      # 单引号: 原样保留, 不做任何展开
      value="${value#\'}"; value="${value%%\'*}"
    else
      # 无引号: 去掉行内注释 (# 前须有空白) 及首尾空白, 值内允许 $var 展开
      value="${value%%[[:space:]]\#*}"
      value="${value#"${value%%[![:space:]]*}"}"
      value="${value%"${value##*[![:space:]]}"}"
      case "$value" in *'$'*) eval "value=\"$value\"" ;; esac
    fi

    export "$key=$value"
    count=$((count + 1))
  done < "$1"
  echo "load-env: 已从 $(basename "$1") 加载 $count 个变量"
}

_found=0
for _f in "$_env_dir/.env" "$_env_dir/.env.local"; do
  if [ -f "$_f" ]; then
    _load_env_file "$_f"
    _found=1
  fi
done

if [ "$_found" -eq 0 ]; then
  echo "load-env: 未找到 $_env_dir/.env 或 .env.local, 什么都没加载" >&2
  unset -f _load_env_file
  unset _env_dir _found _f
  return 1 2>/dev/null || exit 1
fi

# 清理脚本自身用到的变量和函数, 避免污染当前 shell
unset -f _load_env_file
unset _env_dir _found _f
