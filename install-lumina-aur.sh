#!/bin/bash
#
# install-lumina-aur.sh — 在 AUR 推送被禁用期间, 从 GitHub Releases 手动安装 lumina-terminal
#
# 流程:
#   1. 从 GitHub Releases API 获取最新 release (或指定 tag)
#   2. 解析当前架构对应的 .deb 资产 URL
#   3. 下载 .deb 计算 SHA-256 (完整校验, 不用 SKIP)
#   4. 渲染项目里的 .aur/PKGBUILD 模板 (替换 ${PKGVER}/${PKGREL}/${SHA256_*})
#   5. makepkg 构建 + 安装
#
# 用法:
#   install-lumina-aur.sh                 # 最新版, 构建并安装
#   install-lumina-aur.sh --build-only   # 只构建 .pkg.tar.zst, 不安装 (无 TTY 时用)
#   install-lumina-aur.sh --tag v0.1.8   # 指定版本
#   install-lumina-aur.sh --clean        # 构建完成后删除工作目录 (默认保留在 ~/.cache/lumina-aur)
#
# 依赖: curl, jq(可选, 无 jq 时用 python3), makepkg(base-devel), bsdtar(libarchive)

set -euo pipefail

REPO="iewnfod/lumina-terminal"
PROJECT_DIR="$HOME/Documents/GitHub/lumina-terminal"
PKGBUILD_TEMPLATE="$PROJECT_DIR/.aur/PKGBUILD"
WORKDIR="$HOME/.cache/lumina-aur"

BUILD_ONLY=0
CLEAN_AFTER=0
TAG=""

# ---------- 参数 ----------
while [[ $# -gt 0 ]]; do
	case "$1" in
		--build-only) BUILD_ONLY=1 ;;
		--clean)      CLEAN_AFTER=1 ;;
		--tag)        TAG="$2"; shift ;;
		*) echo "未知参数: $1"; exit 1 ;;
	esac
	shift
done

# ---------- 工具 ----------
log()  { printf "\033[36m▸\033[0m %s\n" "$*"; }
warn() { printf "\033[33m▸\033[0m %s\n" "$*" 1>&2; }
err()  { printf "\033[31m✗\033[0m %s\n" "$*" 1>&2; }
die()  { err "$*"; exit 1; }

command -v makepkg >/dev/null || die "缺少 makepkg, 请先: sudo pacman -S --needed base-devel"
command -v bsdtar  >/dev/null || die "缺少 bsdtar, 请先: sudo pacman -S --needed libarchive"
command -v curl    >/dev/null || die "缺少 curl"

# ---------- 代理检测 ----------
# 用户环境常有 mihomo/clash 代理 (127.0.0.1:7890), GitHub 直连可能极慢 (<50KB/s)。
# 优先用环境变量; 否则探测常见本地代理端口; 直连仅作兜底。
PROXY_ARGS=""
if [[ -n "${https_proxy:-}${HTTPS_PROXY:-}${http_proxy:-}${HTTP_PROXY:-}" ]]; then
	: # 使用环境变量代理 (curl 自动读取)
elif curl -s --max-time 3 -x http://127.0.0.1:7890 -o /dev/null "https://api.github.com" >/dev/null 2>&1; then
	PROXY_ARGS="-x http://127.0.0.1:7890"
	log "检测到本地代理 127.0.0.1:7890, 加速下载"
elif curl -s --max-time 3 -x http://127.0.0.1:7897 -o /dev/null "https://api.github.com" >/dev/null 2>&1; then
	PROXY_ARGS="-x http://127.0.0.1:7897"
	log "检测到本地代理 127.0.0.1:7897, 加速下载"
else
	warn "未检测到本地代理, 直连 GitHub (可能很慢)"
fi

# 统一下载函数 (带代理 + 超时保护, 避免卡死)
dl() { # <url> <dest>
	curl -fsSL --retry 3 --connect-timeout 15 --max-time 600 $PROXY_ARGS -o "$2" "$1"
}

# ---------- 1. 获取最新 release tag ----------
# 不用 GitHub API (未认证限流 60/h, 容易耗尽)。HEAD 跟随 releases/latest 重定向
# 拿到形如 https://github.com/<repo>/releases/tag/vX.Y.Z 的最终 URL, 提取 tag。
if [[ -n "$TAG" ]]; then
	TAG_NAME="$TAG"
	log "指定版本: $TAG_NAME"
else
	log "查询最新 release ..."
	LATEST_URL="$(curl -sIL --connect-timeout 15 --max-time 30 $PROXY_ARGS -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest")"
	TAG_NAME="${LATEST_URL##*/}"
	[[ "$TAG_NAME" == v* ]] || die "无法确定最新版本 (got: $LATEST_URL)"
	log "最新 release: $TAG_NAME"
fi

# ---------- 2. 构造 .deb 资产 URL ----------
# 项目 release 资产命名稳定: Lumina.Terminal_<ver>_<amd64|arm64>.deb
ARCH_DEB="$(uname -m)"
case "$ARCH_DEB" in
	x86_64)  DEB_ARCH="amd64" ;;
	aarch64|arm64) DEB_ARCH="arm64" ;;
	*) die "不支持的架构: $ARCH_DEB" ;;
esac
log "架构: $DEB_ARCH"

VER="${TAG_NAME#v}"
DEB_URL="https://github.com/$REPO/releases/download/$TAG_NAME/Lumina.Terminal_${VER}_${DEB_ARCH}.deb"
DEB_NAME="Lumina.Terminal_${VER}_${DEB_ARCH}.deb"

# 版本号: 从 deb 文件名提取 (如 Lumina.Terminal_0.1.8_amd64.deb -> 0.1.8)
PKGVER="$(printf '%s' "$DEB_NAME" | sed -n "s/.*_\([0-9][^_]*\)_${DEB_ARCH}\.deb/\1/p")"
[[ -n "$PKGVER" ]] || PKGVER="$VER"
PKGREL="1"
log "版本: $PKGVER-$PKGREL"

# ---------- 3. 下载 .deb 计算哈希 ----------
mkdir -p "$WORKDIR"
cd "$WORKDIR"
# 本地文件名用模板 source 条目的名字 (lumina-terminal-bin-<ver>-<arch>.deb),
# 这样渲染后 makepkg 能用本地文件而不用重新下载 (GitHub 下载可能很慢/不稳)
LOCAL_DEB="lumina-terminal-bin-${PKGVER}-${DEB_ARCH}.deb"
log "下载 $DEB_URL ..."
dl "$DEB_URL" "$LOCAL_DEB"
SHA_DEB="$(sha256sum "$LOCAL_DEB" | awk '{print $1}')"
log "SHA-256: $SHA_DEB"

# 另一个架构的哈希也要填进模板 (模板里有 sha256sums_aarch64 / sha256sums_x86_64)
OTHER_ARCH="$([ "$DEB_ARCH" = "amd64" ] && echo arm64 || echo amd64)"
OTHER_DEB_NAME="Lumina.Terminal_${VER}_${OTHER_ARCH}.deb"
OTHER_DEB_URL="https://github.com/$REPO/releases/download/$TAG_NAME/$OTHER_DEB_NAME"
SHA_OTHER="SKIP"
if curl -sIL --connect-timeout 10 --max-time 20 $PROXY_ARGS -o /dev/null -w '%{http_code}' "$OTHER_DEB_URL" 2>/dev/null | grep -q 200; then
	OTHER_LOCAL="lumina-terminal-bin-${PKGVER}-${OTHER_ARCH}.deb"
	dl "$OTHER_DEB_URL" "$OTHER_LOCAL" 2>/dev/null && \
		SHA_OTHER="$(sha256sum "$OTHER_LOCAL" | awk '{print $1}')"
fi

# ---------- 4. 渲染 PKGBUILD ----------
[[ -f "$PKGBUILD_TEMPLATE" ]] || die "找不到 PKGBUILD 模板: $PKGBUILD_TEMPLATE"
log "渲染 PKGBUILD ..."
if [[ "$DEB_ARCH" = "amd64" ]]; then
	SHA_AMD64="$SHA_DEB"; SHA_ARM64="$SHA_OTHER"
else
	SHA_AMD64="$SHA_OTHER"; SHA_ARM64="$SHA_DEB"
fi
python3 -c "
import sys
src = open('$PKGBUILD_TEMPLATE').read()
for k, v in {
    '\${PKGVER}': '$PKGVER',
    '\${PKGREL}': '$PKGREL',
    '\${SHA256_AMD64}': '$SHA_AMD64',
    '\${SHA256_ARM64}': '$SHA_ARM64',
}.items():
    src = src.replace(k, v)
open('PKGBUILD', 'w').write(src)
"
# 把 source 里的远程 URL 换成本地文件, 让 makepkg 不重新下载 (网络不稳时避免卡死)
# 模板 source 形如 "...deb::${url}/releases/download/v${pkgver}/Lumina.Terminal_${pkgver}_amd64.deb"
# (${url} 是 PKGBUILD 里的变量, 渲染后仍是字面 ${url}; 匹配到右括号为止)
sed -i "s|::\${url}/releases/download/v\${pkgver}/[^)]*|::${WORKDIR}/lumina-terminal-bin-${PKGVER}-${DEB_ARCH}.deb|" PKGBUILD
grep -q "pkgver=$PKGVER" PKGBUILD || die "PKGBUILD 渲染失败"
grep -q "::${WORKDIR}/lumina-terminal-bin-${PKGVER}-${DEB_ARCH}.deb" PKGBUILD || die "source 本地化失败"

# ---------- 5. 构建 ----------
log "makepkg 构建中 ..."
if [[ "$BUILD_ONLY" -eq 1 ]]; then
	makepkg --noconfirm 2>&1 | tail -5
	PKG_FILE="$(ls -t *.pkg.tar.zst 2>/dev/null | head -1)"
	[[ -n "$PKG_FILE" ]] || die "构建失败, 未生成 .pkg.tar.zst"
	printf "\033[32m✓\033[0m 构建完成: %s/%s\n" "$WORKDIR" "$PKG_FILE"
	printf "  安装: sudo pacman -U %s/%s\n" "$WORKDIR" "$PKG_FILE"
else
	makepkg -si --noconfirm 2>&1 | tail -8
	printf "\033[32m✓\033[0m %s %s 已安装\n" "lumina-terminal-bin" "$PKGVER-$PKGREL"
fi

# ---------- 6. 清理 ----------
if [[ "$CLEAN_AFTER" -eq 1 ]]; then
	log "清理 $WORKDIR ..."
	rm -rf "$WORKDIR"
else
	log "工作目录保留在 $WORKDIR (可用 --clean 删除)"
fi
