#!/usr/bin/env python3
"""Validate static Google Play store material dimensions, types and text limits."""
from pathlib import Path
import hashlib
import struct

ROOT = Path(__file__).resolve().parent
checks = []
def verify(ok, message):
    if not ok:
        raise AssertionError(message)
    checks.append(message)

def png(path, dimensions, color_type, limit):
    data = path.read_bytes()
    verify(data.startswith(b'\x89PNG\r\n\x1a\n') and data[12:16] == b'IHDR', f'{path.name}: valid PNG header')
    width, height, depth, ctype = struct.unpack('>IIBB', data[16:26])
    verify((width, height) == dimensions, f'{path.name}: {width}x{height}')
    verify((depth, ctype) == (8, color_type), f'{path.name}: 8-bit {"RGBA" if color_type == 6 else "RGB"}')
    verify(len(data) <= limit, f'{path.name}: {len(data):,} bytes under size limit')
    print(f'{hashlib.sha256(data).hexdigest()}  {path.relative_to(ROOT)}')

png(ROOT / 'graphics/app-icon-512.png', (512, 512), 6, 1024 * 1024)
png(ROOT / 'graphics/feature-graphic-1024x500.png', (1024, 500), 2, 8 * 1024 * 1024)
names = ['01-task-lists.png', '02-home-widget.png', '03-lock-screen.png',
         '04-add-task.png', '05-completed-tasks.png', '06-settings.png']
actual = sorted(p.name for p in (ROOT / 'phone-screenshots').glob('*.png'))
verify(actual == names, 'Six phone screenshots in expected order')
for name in names:
    png(ROOT / 'phone-screenshots' / name, (1080, 1920), 2, 8 * 1024 * 1024)
for file, limit in [('app-name.txt', 30), ('short-description.txt', 80), ('full-description.txt', 4000), ('release-notes.txt', 500)]:
    text = (ROOT / file).read_text(encoding='utf-8').strip()
    verify(0 < len(text) <= limit, f'{file}: {len(text)}/{limit} characters')
    print(f'{file}: {len(text)}/{limit} characters')
rows = [line.split('|') for line in (ROOT / 'SCREENSHOTS_AND_ALT_TEXT.md').read_text(encoding='utf-8').splitlines()
        if line.startswith('| ') and line.split('|')[1].strip().isdigit()]
verify(len(rows) == 6, 'Six alternative-text descriptions')
for row, name in zip(rows, names):
    verify(name in row[2] and 0 < len(row[3].strip()) <= 140, f'{name}: alt text within 140 characters')
print(f'PASS: {len(checks)} static asset and metadata checks')
