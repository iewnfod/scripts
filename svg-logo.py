#!/usr/bin/env python3
"""SVG → ANSI truecolor 半块字符画(给 nvim alpha dashboard 当 logo 用)

用法:
  svg-logo.py <input.svg|png> [width] [output_ansi]

原理:
  rsvg-convert 把 SVG 栅格化成 PNG,再用 PIL 缩放,
  每个终端字符单元用 ▀ 渲染 2 像素行(fg=上行色,bg=下行色),
  输出 24-bit ANSI truecolor,供 nvim 端解析成高亮。

依赖:rsvg-convert, python3-PIL
"""
import subprocess
import sys
import tempfile
import os
from PIL import Image

def svg_to_png(svg_path: str, png_path: str, width_px: int) -> None:
    """rsvg-convert 转 PNG(按宽度等比,2x 超采样保证清晰)"""
    subprocess.run(
        ["rsvg-convert", "-w", str(width_px * 2), "-o", png_path, svg_path],
        check=True,
    )

def png_to_ansi(img: Image.Image, width: int) -> list[str]:
    """PNG → ANSI truecolor 半块字符画,返回行列表"""
    # 半块字符:每个字符 = 2 像素行,所以高度按一半算再取偶
    h_chars = max(1, int(img.height / img.width * width * 0.5))
    h_px = h_chars * 2
    img = img.resize((width, h_px), Image.LANCZOS).convert("RGBA")
    px = img.load()
    lines = []
    for y in range(0, h_px, 2):
        row = []
        for x in range(width):
            r1, g1, b1, a1 = px[x, y]
            if y + 1 < h_px:
                r2, g2, b2, a2 = px[x, y + 1]
            else:
                r2 = g2 = b2 = a2 = 0
            # 背景透明 → 用黑色兜底(或可配置)
            if a1 < 128:
                r1 = g1 = b1 = 0
            if a2 < 128:
                r2 = g2 = b2 = 0
            row.append(f"\x1b[38;2;{r1};{g1};{b1}m\x1b[48;2;{r2};{g2};{b2}m\u2580")
        row.append("\x1b[0m")
        lines.append("".join(row))
    return lines

def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    src = sys.argv[1]
    width = int(sys.argv[2]) if len(sys.argv) > 2 else 60
    out_path = sys.argv[3] if len(sys.argv) > 3 else None

    png_path = src
    if src.lower().endswith(".svg"):
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            png_path = tf.name
        try:
            svg_to_png(src, png_path, width)
        except Exception as e:
            print(f"rsvg-convert 失败: {e}", file=sys.stderr)
            return 1
    img = Image.open(png_path)
    lines = png_to_ansi(img, width)
    if src.lower().endswith(".svg") and os.path.exists(png_path):
        os.unlink(png_path)

    out = "\n".join(lines)
    if out_path:
        with open(out_path, "w") as f:
            f.write(out + "\n")
        print(f"已写入 {out_path} ({len(lines)} 行, {len(out)} 字节)")
    else:
        print(out)
    return 0

if __name__ == "__main__":
    sys.exit(main())
