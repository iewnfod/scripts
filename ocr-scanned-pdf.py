#!/usr/bin/env python3
"""ocr-scanned-pdf.py — 扫描版 PDF → OCR → Markdown 进 vault
用法: ocr-scanned-pdf.py <pdf路径> [--dpi 200]
pymupdf 光栅化每页 → tesseract OCR → vault 同目录 <stem>.md
"""
import sys, subprocess, tempfile, hashlib
from pathlib import Path

PDF = Path(sys.argv[1])
DPI = 200
if "--dpi" in sys.argv:
    DPI = int(sys.argv[sys.argv.index("--dpi") + 1])

VAULT = Path.home() / "Nextcloud/Obsidian/HKU/HKU"
SRC = Path.home() / "Nextcloud/HKU"
rel = PDF.relative_to(SRC)
dest_dir = VAULT / rel.parent
dest = dest_dir / f"{PDF.stem}.md"

import fitz

doc = fitz.open(PDF)
total = len(doc)
print(f"OCR {PDF.name}: {total} 页 @ {DPI}dpi")
parts = []
with tempfile.TemporaryDirectory() as td:
    for i, page in enumerate(doc):
        pix = page.get_pixmap(dpi=DPI)
        img = Path(td) / f"p{i}.png"
        pix.save(img)
        r = subprocess.run(
            ["tesseract", str(img), "stdout", "-l", "eng", "--psm", "3"],
            capture_output=True, text=True)
        text = r.stdout.strip()
        text = "\n".join(line for line in text.splitlines() if line.strip())
        parts.append(f"## 第 {i+1} 页\n\n{text or '<!-- OCR 未识别出文本 -->'}")
        if (i + 1) % 20 == 0 or i + 1 == total:
            print(f"  进度: {i+1}/{total}")
doc.close()

st = PDF.stat()
fp = hashlib.sha256(f"{PDF.name}|{st.st_mtime_ns}|{st.st_size}".encode()).hexdigest()[:10]
front = f'---\nsource: "{PDF.name}"\nsource_path: "{rel}"\nfp: {fp}\ntype: OCR, {total} 页\n---\n\n'
dest_dir.mkdir(parents=True, exist_ok=True)
dest.write_text(front + "\n\n".join(parts), encoding="utf-8")
print(f"✅ 完成: {dest}")
