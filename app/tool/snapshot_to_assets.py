#!/usr/bin/env python3
"""Кладёт снапшот внутрь сборки приложения.

    dist/snapshot/  →  app/assets/snapshot/

Почему копией, а не ссылкой на `../../dist`. Ассеты Flutter обязаны лежать
внутри пакета: в `pubspec.yaml` путь с `..` не разрешён, а симлинк на папку
собирается через раз и по-разному на разных машинах. Копия — единственный
способ, который ведёт себя одинаково всегда.

Почему внутрь сборки, а не по сети. Решено в `directives/directive_content_admin.md`:
«лёг сервер или пропала сеть — пустая карта ровно в тот момент, когда человек
стоит во дворе и ищет». Снапшот едет в APK, а сеть нужна только чтобы узнать,
что вышла версия новее.

    python3 app/tool/snapshot_to_assets.py            скопировать
    python3 app/tool/snapshot_to_assets.py --check    только проверить свежесть

Свежесть проверяется всегда: снапшот старше контента — это тихая ошибка,
которая стоит полдня. Городовой заведён в лаборатории, в приложении его нет,
и ищется несуществующий баг в слое данных.
"""

import argparse
import json
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
ROOT = os.path.dirname(APP)

SRC = os.path.join(ROOT, "dist", "snapshot")
DST = os.path.join(APP, "assets", "snapshot")
CONTENT = os.path.join(ROOT, "content")


def newest(path):
    """Время самого свежего файла в дереве."""
    out = 0.0
    for base, _, files in os.walk(path):
        for f in files:
            out = max(out, os.path.getmtime(os.path.join(base, f)))
    return out


def main():
    ap = argparse.ArgumentParser(description="Снапшот → ассеты приложения")
    ap.add_argument("--check", action="store_true",
                    help="только проверить свежесть, не копировать")
    ap.add_argument("--light", action="store_true",
                    help="только лёгкий слой: тексты, постеры и клипы шторки. "
                         "Фото и фигурки для камеры приложение докачает")
    args = ap.parse_args()

    if not os.path.isfile(os.path.join(SRC, "content.json")):
        sys.exit("Нет dist/snapshot/content.json — сначала "
                 "python3 execution/publish_content.py")

    meta = json.load(open(os.path.join(SRC, "version.json"), encoding="utf-8"))

    if newest(CONTENT) > newest(SRC):
        sys.exit("Снапшот старше контента: в content/ есть правки, которых "
                 "в нём нет.\nПересобрать: python3 execution/publish_content.py")

    count = len(json.load(open(os.path.join(SRC, "content.json"),
                               encoding="utf-8"))["gorodovye"])

    if args.check:
        print("  Снапшот версии %d, %d городовых — свежий."
              % (meta["version"], count))
        return

    # Целиком, как и сам снапшот: остаток прошлой копии — это городовой,
    # которого автор убрала из контента, а он остался в приложении.
    shutil.rmtree(DST, ignore_errors=True)
    if args.light:
        # Лёгкий слой (`directive_content_admin.md`, «Два слоя»): тексты
        # и постеры. Постеры берутся по ссылкам из самого content.json,
        # а не по маске имени: что нужно без сети, решает снапшот.
        content = json.load(open(os.path.join(SRC, "content.json"),
                                 encoding="utf-8"))
        os.makedirs(os.path.join(DST, "assets"))
        shutil.copy2(os.path.join(SRC, "content.json"), DST)
        for g in content["gorodovye"]:
            # Клип шторки — тоже лёгкий слой: он виден в первую секунду.
            for key in ("posterUrl", "videoSheetUrl", "videoSheetFirstUrl"):
                if g.get(key):
                    shutil.copy2(os.path.join(SRC, g[key]),
                                 os.path.join(DST, g[key]))
    else:
        shutil.copytree(SRC, DST)

    # Приложению нужно знать, лежит ли тяжёлый слой в сборке: тогда оно
    # берёт файлы отсюда и в сеть не ходит вовсе. Метка пишется в копию
    # version.json, content.json не трогается — по его хэшу сверяются версии.
    json.dump(dict(meta, heavyBundled=not args.light, sheetBundled=True),
              open(os.path.join(DST, "version.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)

    size = sum(os.path.getsize(os.path.join(b, f))
               for b, _, fs in os.walk(DST) for f in fs)
    print("  app/assets/snapshot/  версия %d, %d городовых, %.1f МБ"
          % (meta["version"], count, size / 1048576))


if __name__ == "__main__":
    main()
