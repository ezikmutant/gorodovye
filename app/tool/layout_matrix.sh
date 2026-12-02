#!/bin/bash
# Вёрстка на шести телефонах — картинками, без эмулятора.
#
#     app/tool/layout_matrix.sh
#
# Рисует экраны тестом `test/layout_matrix_test.dart` и склеивает каждый
# экран в одну полосу: телефоны слева направо, от самого тесного
# (320×568) к самому просторному (430×932). Полосы — в
# `build/layout_matrix/sheets/`, переполнения раскладки — в
# `build/layout_matrix/report.txt`.

set -euo pipefail
cd "$(dirname "$0")/.."

rm -rf build/layout_matrix
LAYOUT_MATRIX=1 flutter test test/layout_matrix_test.dart --reporter compact || true

python3 - <<'PY'
import glob, os, subprocess, collections

raw = 'build/layout_matrix/raw'
out = 'build/layout_matrix/sheets'
os.makedirs(out, exist_ok=True)
screens = collections.defaultdict(list)
for f in sorted(glob.glob(os.path.join(raw, '*.png'))):
    screen = os.path.basename(f).split('__')[0]
    screens[screen].append(f)

def size(path):
    r = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'stream=width,height',
                        '-of', 'csv=p=0', path], capture_output=True, text=True)
    w, h = r.stdout.strip().split(',')[:2]
    return int(w), int(h)

for screen, files in screens.items():
    files.sort()
    height = max(size(f)[1] for f in files)
    args, pads = [], []
    for i, f in enumerate(files):
        args += ['-i', f]
        # Каждый кадр — по верхнему краю, снизу серый запас до самого высокого.
        pads.append(f'[{i}:v]pad=iw+40:{height}:20:0:color=0xD9D8D4[p{i}]')
    stack = ''.join(f'[p{i}]' for i in range(len(files)))
    graph = ';'.join(pads) + f';{stack}hstack=inputs={len(files)}'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', *args, '-filter_complex', graph,
                    os.path.join(out, screen + '.png')], check=True)
    print('полоса:', screen, len(files), 'телефонов')
PY

echo
cat build/layout_matrix/report.txt 2>/dev/null || echo "отчёта нет"
