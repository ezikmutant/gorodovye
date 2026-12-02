#!/bin/bash
# Сборка с ключом карты, который в проекте не лежит.
#
#     app/tool/build.sh              собрать и поставить на телефон
#     app/tool/build.sh --stand      то же, но с переключателем состояний
#     app/tool/build.sh --run        запустить с горячей перезагрузкой
#     app/tool/build.sh --run --device=ID   то же, сразу на это устройство
#                                    (id — из `flutter devices`): без него
#                                    Flutter спрашивает, если видит несколько
#     app/tool/build.sh --store      app bundle для Google Play и RuStore,
#                                    с ключом магазина, без стенда
#     app/tool/build.sh --rustore    APK для RuStore: только arm64, ключ магазина
#     app/tool/build.sh --universal  APK под все процессоры, ключ магазина —
#                                    поставить файлом на старый телефон
#     app/tool/build.sh --ios        собрать для iPhone (.ipa для TestFlight
#                                    и App Store); можно вместе с --stand
#     app/tool/build.sh --telegram   телеграм-версия (мини-приложение) —
#                                    в app/build/web/; выложить:
#                                    python3 execution/upload_telegram.py
#
# Ключ MapKit читается из `_private!/mapkit.key` и уезжает в сборку
# через `--dart-define`. В исходники он не попадает никогда: в коде стоит
# `String.fromEnvironment('MAPKIT_KEY')`, и без ключа приложение просто
# показывает заглушку вместо карты.
#
# Почему так, а не константой в файле. Ключ — чужой пропуск: по нему
# считают лимиты и выставляют счёт. Попав в исходник, он уедет в любую
# копию репозитория и останется там в истории навсегда, даже если потом
# его стереть. `_private!` не выкладывается никуда.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="$(dirname "$here")"
root="$(dirname "$app")"
keyfile="$root/_private!/mapkit.key"

if [ ! -f "$keyfile" ]; then
  echo "Нет $keyfile — карта соберётся заглушкой." >&2
  key=""
else
  key="$(tr -d '[:space:]' < "$keyfile")"
fi

defines=(--dart-define=MAPKIT_KEY="$key")

# Ключ AppMetrica (статистика, `lib/data/analytics.dart`) — оттуда же,
# из `_private!`. Нет файла — сборка без статистики, это не поломка.
metricafile="$root/_private!/appmetrica.key"
if [ -f "$metricafile" ]; then
  defines+=(--dart-define=APPMETRICA_KEY="$(tr -d '[:space:]' < "$metricafile")")
fi

# Хостинг тяжёлого слоя — Yandex Object Storage, бакет `gorodovye`.
# Адрес не секрет: файлы там открыты на чтение всем. Работает, только когда
# тяжёлый слой не положен в сборку (`snapshot_to_assets.py --light`);
# иначе приложение берёт всё из сборки и в сеть не ходит.
defines+=(--dart-define=MEDIA_BASE=https://storage.yandexcloud.net/gorodovye/)
mode="build"
device=""

for arg in "$@"; do
  case "$arg" in
    --stand) defines+=(--dart-define=stand=true) ;;
    --run)   mode="run" ;;
    --ios)   mode="ios" ;;
    --store) mode="store" ;;
    --rustore) mode="rustore" ;;
    --universal) mode="universal" ;;
    --telegram) mode="telegram" ;;
    --metrica-logs) defines+=(--dart-define=APPMETRICA_LOGS=true) ;;
    --device=*) device="${arg#--device=}" ;;
    *)       echo "не знаю аргумент: $arg" >&2; exit 1 ;;
  esac
done

cd "$app"

# Телеграм-версия: то же приложение, собранное для браузера (`lib/telegram/`,
# `store/telegram.md`). У веб-карты Яндекса свой ключ — «JavaScript API
# и HTTP Геокодер», не ключ MapKit: `_private!/yandex-js.key`. Нет файла —
# на месте карты заглушка, остальное работает.
#
# Ни ключа MapKit, ни ключа AppMetrica сюда не передаём: MapKit в браузер
# не собирается, у AppMetrica веб-версии нет. Стенд — нельзя: его ручки
# не для людей.
#
# `--base-href /gorodovye/tg/` — папка на хостинге (`upload_telegram.py`).
# `--no-web-resources-cdn` — движок отрисовки лежит рядом, а не на CDN Google:
# одним внешним адресом меньше.
if [ "$mode" = "telegram" ]; then
  for d in "${defines[@]}"; do
    [ "$d" = "--dart-define=stand=true" ] && { echo "--telegram и --stand вместе нельзя." >&2; exit 1; }
  done
  web_defines=(--dart-define=MEDIA_BASE=https://storage.yandexcloud.net/gorodovye/)
  jskeyfile="$root/_private!/yandex-js.key"
  if [ -f "$jskeyfile" ]; then
    web_defines+=(--dart-define=YANDEX_JS_KEY="$(tr -d '[:space:]' < "$jskeyfile")")
  else
    echo "Нет $jskeyfile — карта соберётся заглушкой." >&2
  fi
  flutter build web --release --no-wasm-dry-run --no-web-resources-cdn \
    --base-href /gorodovye/tg/ "${web_defines[@]}"
  # Dela Gothic One — японский шрифт, в нём кандзи: 2,4 МБ, которые браузер
  # качает при каждом первом открытии (Flutter грузит все шрифты из
  # FontManifest сразу). В интерфейсе он с 09.09.2026 не стоит, но файл
  # оставлен решением автора (`FontFamily.display`). В веб-сборке оставляем
  # латиницу, кириллицу, ударения и знаки — 64 КБ. Исходник и телефонные
  # сборки не трогаем. Нужен `fonttools` (python3 -m pip install --user
  # fonttools); нет его — шрифт уедет целым, остальное соберётся.
  dela="build/web/assets/assets/fonts/DelaGothicOne-Regular.ttf"
  if python3 -c "import fontTools" 2>/dev/null; then
    python3 -m fontTools.subset "$dela" --output-file="$dela.sub" \
      --unicodes="U+0000-024F,U+0300-036F,U+0400-052F,U+2000-206F,U+20A0-20CF,U+2100-214F,U+2190-21FF" \
      --layout-features='*' && mv "$dela.sub" "$dela"
  else
    echo "Нет fonttools — Dela Gothic уедет целым (2,4 МБ)." >&2
  fi
  echo "Готово: $app/build/web — выложить: python3 execution/upload_telegram.py"
  exit 0
fi

if [ "$mode" = "run" ]; then
  exec flutter run --release ${device:+-d "$device"} "${defines[@]}"
fi

# Магазин: app bundle, подписанный ключом загрузки из `_private!`
# (`android/app/build.gradle.kts`). Стенд сюда не пускаем никогда:
# его ручки — перенос городовых, сброс — не для людей.
if [ "$mode" = "store" ]; then
  for d in "${defines[@]}"; do
    [ "$d" = "--dart-define=stand=true" ] && { echo "--store и --stand вместе нельзя." >&2; exit 1; }
  done
  aab="$app/build/app/outputs/bundle/release/app-release.aab"
  rm -f "$aab"
  # Flutter в конце проверяет, что из библиотек убраны отладочные символы,
  # и для проверки ему нужны Android cmdline-tools — их на этом Mac нет.
  # Пакет при этом собран и подписан (проверено 02.10.2026: символы лежат
  # в BUNDLE-METADATA, людям не скачиваются). Поэтому судим по файлу,
  # а не по коду выхода.
  GORODOVYE_STORE_SIGNING=1 flutter build appbundle --release "${defines[@]}" || true
  [ -f "$aab" ] || { echo "Пакет не собрался." >&2; exit 1; }
  echo "Готово: $aab"
  exit 0
fi

# RuStore: APK, подписанный нашим ключом, — AAB туда грузится только вместе
# с ключом подписи, а его мы не отдаём (решение 02.10.2026). Только arm64:
# APK магазин отдаёт целиком, и под все архитектуры он весил бы ~135 МБ.
# Номер версии у такого APK на 2000 больше — Flutter метит архитектуру;
# в RuStore поэтому всегда грузим именно его, без смены способа.
if [ "$mode" = "rustore" ]; then
  for d in "${defines[@]}"; do
    [ "$d" = "--dart-define=stand=true" ] && { echo "--rustore и --stand вместе нельзя." >&2; exit 1; }
  done
  apk="$app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
  rm -f "$apk"
  GORODOVYE_STORE_SIGNING=1 flutter build apk --release --split-per-abi \
    --target-platform android-arm64 "${defines[@]}" || true
  [ -f "$apk" ] || { echo "APK не собрался." >&2; exit 1; }
  echo "Готово: $apk"
  exit 0
fi

# Универсальный APK — файлом на телефон, который не подключить к Mac
# (03.10.2026: старый телефон для проверки). Под все процессоры: у старых
# телефонов бывает 32-битный armv7, и arm64-сборка на них не встаёт.
# Весит больше (~135 МБ, замер 11.09.2026). Ключ магазина — тот же, что
# у RuStore: потом можно поставить версию из RuStore поверх, не удаляя.
if [ "$mode" = "universal" ]; then
  for d in "${defines[@]}"; do
    [ "$d" = "--dart-define=stand=true" ] && { echo "--universal и --stand вместе нельзя." >&2; exit 1; }
  done
  apk="$app/build/app/outputs/flutter-apk/app-release.apk"
  rm -f "$apk"
  GORODOVYE_STORE_SIGNING=1 flutter build apk --release "${defines[@]}" || true
  [ -f "$apk" ] || { echo "APK не собрался." >&2; exit 1; }
  echo "Готово: $apk"
  exit 0
fi

# iPhone. Нужны Xcode и вход в аккаунт Apple Developer в Xcode
# (Xcode → Settings → Accounts), а в проекте — команда подписи:
# ios/Runner.xcworkspace → Runner → Signing & Capabilities → Team.
# Библиотеки — через Swift Package Manager (`pubspec.yaml`), CocoaPods
# не нужен. Готовый `.ipa` — в build/ios/ipa/, его загружают в App Store
# Connect приложением Transporter или из Xcode (Organizer).
if [ "$mode" = "ios" ]; then
  if ! xcodebuild -version >/dev/null 2>&1; then
    echo "Нет Xcode — без него iPhone-версию не собрать." >&2
    echo "Поставить из App Store на Mac, потом:" >&2
    echo "  sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer" >&2
    echo "  sudo xcodebuild -runFirstLaunch" >&2
    exit 1
  fi
  exec flutter build ipa --release "${defines[@]}"
fi

# Только arm64 — и по-настоящему только. `--target-platform` ограничивает
# лишь библиотеки самого Flutter, а MapKit везёт свои под все три
# архитектуры: APK выходил 135 МБ, из них 65 — копии карты под x86_64
# и armv7, которых телефон не читает. `--split-per-abi` кладёт в APK
# натуральные библиотеки одной архитектуры (замер 11.09.2026).
#
# У такого APK номер версии больше на 2000 — так Flutter метит архитектуру.
# Поставить поверх него сборку без разделения не выйдет: система сочтёт
# её старее. Тогда сначала удалить приложение.
#
# Для Google Play так собирать **нельзя**: туда идёт app bundle, магазин
# сам режет его под устройство. Этот скрипт — про телефон на столе.
flutter build apk --release --split-per-abi --target-platform android-arm64 "${defines[@]}"

adb="$HOME/Library/Android/sdk/platform-tools/adb"
[ -x "$adb" ] || adb="adb"
# Телефон по Wi-Fi часто виден дважды — по адресу и по имени службы, и
# `adb install` без уточнения отказывается выбирать. Ставим на первый.
serial="$("$adb" devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
[ -n "$serial" ] || { echo "Телефон не подключён." >&2; exit 1; }
"$adb" -s "$serial" install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
