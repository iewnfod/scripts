#!/usr/bin/env python3
"""lecture2vault.py — 把 ~/Nextcloud/HKU 的讲义 PDF/PPTX/DOCX 批量转 Markdown 进 Obsidian vault

- PDF: pymupdf 提取文本层; 无文本层(扫描件)提示需 OCR, 跳过
- PPTX/DOCX: python-docx / python-pptx 提取
- MD/TXT: 直接复制
- 增量: 源文件 mtime+size 指纹写入 frontmatter, 不变则跳过
- 产出: vault/HKU/<课程>/<stem>.md + 同名图片引用(暂不提取图片)
"""
import sys, hashlib, shutil
from pathlib import Path

SRC = Path.home() / "Nextcloud/HKU"
VAULT = Path.home() / "Nextcloud/Obsidian/HKU/HKU"   # Obsidian 实际 vault 根
SKIP_DIRS = {"Apply Documents", "hk visa"}
EXCLUDE_STEMS = {"欢迎"}

def fingerprint(p: Path) -> str:
    st = p.stat()
    return hashlib.sha256(f"{p.name}|{st.st_mtime_ns}|{st.st_size}".encode()).hexdigest()[:10]

def pdf_to_md(p: Path) -> tuple[str, str] | None:
    import fitz  # pymupdf
    doc = fitz.open(p)
    parts, no_text = [], 0
    for i, page in enumerate(doc):
        t = page.get_text("text").strip()
        if not t:
            no_text += 1
        parts.append(f"## 第 {i+1} 页\n\n{t}" if t else f"## 第 {i+1} 页\n\n<!-- 本页无文本层(可能是图片/扫描) -->")
    doc.close()
    total = len(parts)
    if total and no_text == total:
        return None  # 全是扫描件, 无文本层
    return "\n\n".join(parts), f"PDF, {total} 页"

def pptx_to_md(p: Path):
    from pptx import Presentation
    prs = Presentation(p)
    parts = []
    for i, slide in enumerate(prs.slides):
        lines = []
        for shape in slide.shapes:
            if shape.has_text_frame:
                for para in shape.text_frame.paragraphs:
                    txt = "".join(r.text for r in para.runs).strip()
                    if txt:
                        lines.append(txt)
        parts.append(f"## 幻灯片 {i+1}\n\n" + "\n\n".join(lines))
    return "\n\n".join(parts), f"PPTX, {len(parts)} 页"

def docx_to_md(p: Path):
    from docx import Document
    doc = Document(p)
    lines = []
    for para in doc.paragraphs:
        txt = para.text.strip()
        if not txt:
            continue
        style = (para.style.name or "").lower()
        if "heading 1" in style: lines.append(f"# {txt}")
        elif "heading 2" in style: lines.append(f"## {txt}")
        elif "heading 3" in style: lines.append(f"### {txt}")
        else: lines.append(txt)
    return "\n\n".join(lines), "DOCX"

def plain_copy(p: Path) -> tuple[str, str]:
    return p.read_text(encoding="utf-8", errors="replace"), "直接复制"

CONVERTERS = {
    ".pdf": pdf_to_md, ".pptx": pptx_to_md, ".docx": docx_to_md,
    ".md": plain_copy, ".txt": plain_copy,
}

def main():
    dry = "-n" in sys.argv
    created = updated = skipped = failed = 0
    for src in sorted(SRC.rglob("*")):
        if not src.is_file() or src.suffix.lower() not in CONVERTERS:
            continue
        rel = src.relative_to(SRC)
        if any(rel.parts[0] in SKIP_DIRS or part in SKIP_DIRS for part in rel.parts[:-1]):
            continue
        stem = src.stem
        if stem in EXCLUDE_STEMS:
            continue
        # 目标: vault/<课程>/<stem>.md ; 无子目录的放根
        sub = rel.parent if len(rel.parts) > 1 else Path()
        dest_dir = VAULT / sub
        dest = dest_dir / f"{stem}.md"
        fp = fingerprint(src)

        if dest.exists():
            head = dest.read_text(encoding="utf-8", errors="replace")[:200]
            if f"fp: {fp}" in head:
                skipped += 1
                continue

        try:
            result = CONVERTERS[src.suffix.lower()](src)
        except Exception as e:
            print(f"  ❌ {rel}: {type(e).__name__}: {e}")
            failed += 1
            continue
        if result is None:
            print(f"  ⚠️ 跳过(扫描件无文本层, 需 OCR): {rel}")
            failed += 1
            continue
        body, meta = result

        front = (
            "---\n"
            f"source: \"{src.name}\"\n"
            f"source_path: \"{rel}\"\n"
            f"fp: {fp}\n"
            f"type: {meta}\n"
            "---\n\n"
        )
        if dry:
            print(f"  [dry] {rel} → {dest.relative_to(VAULT)}")
            continue
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest.write_text(front + body, encoding="utf-8")
        tag = "🔄" if dest.exists() else "✅"
        print(f"  {tag} {rel}")
        if dest.exists():
            updated += 1
        else:
            created += 1

    print(f"\n完成: 新建 {created} / 更新 {updated} / 无变化 {skipped} / 失败或跳过 {failed}")

if __name__ == "__main__":
    main()
