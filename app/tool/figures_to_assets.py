#!/usr/bin/env python3
"""Фигурки интерфейса в ассеты приложения.

    img/Городовой/*.png  →  app/assets/figures/*.webp

Это **не контент**, и через снапшот они не идут. Городовой из `content/`
привязан к точке на карте и заводится в лаборатории; спящий и с лупой —
часть интерфейса, как иконка: они стоят в пустых состояниях и ни к какому
месту не относятся. Поэтому лежат рядом со шрифтами, а не в снапшоте.

Альфа проверяется замером, как у постеров в `execution/publish_content.py`:
потерянная альфа — белый прямоугольник вокруг фигурки на цветном фоне,
и заметить это на глаз можно не сразу.

    python3 app/tool/figures_to_assets.py
"""

import math
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
ROOT = os.path.dirname(APP)

SRC = os.path.join(ROOT, "img", "Городовой")
DST = os.path.join(APP, "assets", "figures")

ALPHA_PSNR_MIN = 40.0

# Имя файла у автора → имя ассета и надо ли центровать. Перевод имени нужен:
# кириллица в путях ассетов работает, но ищется хуже и ломается при переносе
# между системами.
#
# **Центровка, а не кроп по числам из макета.** В `323:6056` фигурка с лупой
# вложена картинкой 373 внутрь окна 296 со сдвигом (−35.17, −30) — то есть
# увеличена и обрезана. Перенести эти числа сюда нельзя: экспортированный
# автором PNG кадрирован иначе, чем заливка внутри Figma, и по макетному
# кропу у городового отрезало сапоги (проверено 2026-09-09).
#
# Что здесь вместо этого: у картинки меряется рамка непрозрачного, и холст
# добивается полями так, чтобы фигурка встала **в середину квадрата**.
# Отрезать при этом нечего по построению. У «Ничего не найдено» поля сейчас
# 7.5 % сверху и 2.5 % снизу — фигурка сидит низко, и без центровки она
# в кадре 296 съезжает вниз против макета.
#
# Спящие лежат в макете как есть (`318:2109`, 296 без смещения) — их
# не трогаем: любая обработка развела бы код с макетом на ровном месте.
NAMES = {
    "Variant=1.png": ("sleeping-1.webp", False),
    "Variant=2.png": ("sleeping-2.webp", False),
    "Variant=3.png": ("sleeping-3.webp", False),
    "Ничего не найдено.png": ("nothing-found.webp", True),
}

# Сервисные клипы: фигурка движется и на сервисных страницах (автор,
# 11.09.2026). Прозрачность там не нужна — клип заливается фоном своей
# страницы, как клип шторки. Рядом кладётся его точный первый кадр: он стоит,
# пока плеер заводится, и подмену на видео не видно (бесшовный старт).
#
# Источник — прозрачный webm из конвейера (`execution/video_prepare.py`,
# `.tmp/video/<id>.webm`): петля в нём уже найдена и вырезана. Появился ролик
# для новой страницы — прогнать его через конвейер и дописать строку сюда.
CLIP_SIDE, CLIP_FPS, CLIP_CRF = 480, 24, 26
CLIPS = {
    # id в конвейере: (имя ассета, фон страницы)
    "sleeping-3": ("sleeping-3", "0xF6F5F3"),  # пустой альбом, surface-subtle
    "nothing-found": ("nothing-found", "0xF6F5F3"),  # фильтр ничего не нашёл, фон альбома
    "about": ("about", "0xFFFFFF"),  # «О Городовых», surface-default
    # Тайный городовой: тот же экран, но при включённом тайном слое
    # (`ds/patterns.md`). Фон тот же — клипы меняются перетеканием.
    "about-secret": ("about-secret", "0xFFFFFF"),
}


def alpha_bbox(ffmpeg, path):
    """Рамка непрозрачного: (сторона, левый, верхний, правый, нижний)."""
    raw = subprocess.run(
        [ffmpeg, "-v", "error", "-i", path, "-vf", "alphaextract",
         "-f", "rawvideo", "-pix_fmt", "gray", "-"],
        capture_output=True).stdout
    side = math.isqrt(len(raw))
    if side * side != len(raw):
        sys.exit("ожидается квадратная картинка: %s" % path)
    rows = [raw[y * side:(y + 1) * side] for y in range(side)]
    # Порог 8, а не 0: у краёв фигурки альфа сходит на нет, и единичные
    # значения вроде 1–2 растянули бы рамку на весь холст.
    filled = [y for y, r in enumerate(rows) if max(r) > 8]
    cols = [x for x in range(side)
            if any(rows[y][x] > 8 for y in range(side))]
    if not filled or not cols:
        sys.exit("картинка пустая: %s" % path)
    return side, cols[0], filled[0], cols[-1], filled[-1]


def centre_pad(ffmpeg, path):
    """На сколько нарастить холст и куда положить исходник.

    Возвращает `(прирост, слева, сверху)`. Считается так: поля вокруг рамки
    непрозрачного должны стать равными по каждой оси, а холст — остаться
    квадратным. Прирост берётся по той оси, где перекос больше; по второй
    оси он распределяется между двумя полями.
    """
    side, left, top, right, bottom = alpha_bbox(ffmpeg, path)
    right_gap, bottom_gap = side - 1 - right, side - 1 - bottom
    grow = max(abs(right_gap - left), abs(bottom_gap - top))
    # Целочисленное деление, а не округление: лишний пиксель уходит в поле,
    # которое и так больше, и сдвига на глаз не даёт.
    return grow, (right_gap - left + grow) // 2, (bottom_gap - top + grow) // 2


def run(cmd):
    p = subprocess.run(cmd, capture_output=True, text=True)
    if p.returncode:
        sys.exit("%s\n%s" % (" ".join(cmd[:3]), p.stderr.strip()))
    return p.stdout + p.stderr


def main():
    ffmpeg = shutil.which("ffmpeg") or os.path.join(ROOT, "execution", "bin", "ffmpeg")
    if not os.path.isfile(ffmpeg) and not shutil.which("ffmpeg"):
        sys.exit("Нет ffmpeg.")

    os.makedirs(DST, exist_ok=True)
    print()

    for src_name, (out_name, centre) in NAMES.items():
        src = os.path.join(SRC, src_name)
        if not os.path.isfile(src):
            sys.exit("Нет %s" % src)
        dst = os.path.join(DST, out_name)

        shift = []
        if centre:
            grow, dx, dy = centre_pad(ffmpeg, src)
            # `pad` добавляет прозрачное поле, ничего не срезая: фигурка
            # остаётся целой, меняется только её место в кадре.
            shift = ["-vf", "pad=iw+%d:ih+%d:%d:%d:color=#00000000"
                     % (grow, grow, dx, dy)]
            print("  %-20s центровка: холст +%d, сдвиг (%d, %d)"
                  % (out_name, grow, dx, dy))

        run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", src]
            + shift
            + ["-c:v", "libwebp", "-quality", "90", "-compression_level", "6", dst])

        # Альфу сверяем с тем же преобразованием: иначе сравнивались бы
        # разные кадры и PSNR ничего не сказал бы.
        out = run([ffmpeg, "-hide_banner", "-y", "-i", src, "-i", dst,
                   "-filter_complex",
                   ("[0:v]%salphaextract[a];[1:v]alphaextract[b];[a][b]psnr"
                    % (shift[1] + "," if shift else "")),
                   "-f", "null", "-"])
        m = re.search(r"average:(inf|[\d.]+)", out)
        if not m:
            sys.exit("не смог замерить альфу: %s" % src_name)
        psnr = float("inf") if m.group(1) == "inf" else float(m.group(1))
        if psnr < ALPHA_PSNR_MIN:
            sys.exit("альфа поехала при переводе: %s (PSNR %.1f)" % (src_name, psnr))

        size = os.path.getsize(dst)
        print("  %-20s %5.0f КБ   альфа цела (PSNR %s)"
              % (out_name, size / 1024, "∞" if psnr == float("inf") else "%.0f" % psnr))

    for vid, (out_name, bg) in CLIPS.items():
        webm = os.path.join(ROOT, ".tmp", "video", vid + ".webm")
        if not os.path.isfile(webm):
            print("  %-20s нет %s — пропущен" % (out_name, os.path.relpath(webm, ROOT)))
            continue
        mp4 = os.path.join(DST, out_name + ".mp4")
        first = os.path.join(DST, out_name + ".first.webp")
        # Декодер libvpx обязателен: встроенный vp9 теряет альфу, и фон
        # страницы не подложился бы под фигурку.
        run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
             "-c:v", "libvpx-vp9", "-i", webm, "-filter_complex",
             "color=c=%s:s=16x16[c];[c][0:v]scale2ref[bg][v];"
             "[bg][v]overlay=shortest=1,scale=%d:%d:flags=lanczos,fps=%d,format=yuv420p"
             % (bg, CLIP_SIDE, CLIP_SIDE, CLIP_FPS),
             "-c:v", "libx264", "-crf", str(CLIP_CRF), "-preset", "slow",
             "-an", "-movflags", "+faststart", mp4])
        # Первый кадр — с готового файла, чтобы совпасть с видео пиксель
        # в пиксель.
        run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", mp4,
             "-frames:v", "1", "-c:v", "libwebp", "-quality", "90", first])
        print("  %-20s клип %4.0f КБ, первый кадр %3.0f КБ, фон %s"
              % (out_name, os.path.getsize(mp4) / 1024,
                 os.path.getsize(first) / 1024, bg))

    print()


if __name__ == "__main__":
    main()
