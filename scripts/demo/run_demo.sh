#!/bin/sh
# Запускает MaveGram с выдуманными чатами вместо Telegram: без аккаунта, сети и настоящих данных.
# Нужен собранный build/MaveGram.app. Копия получает свой bundle ID, настройки основного приложения не трогает.
#   ./scripts/demo/run_demo.sh           главное окно
#   MG_DEMO_AUTH=1 ./scripts/demo/run_demo.sh    окно входа
#   ./scripts/demo/run_demo.sh -AppleLanguages '(en)'    на английском
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/build/demo"
APP="$OUT/MaveGram.app"
[ -d "$ROOT/build/MaveGram.app" ] || { echo "Сначала собери приложение: make"; exit 1; }
rm -rf "$APP"; mkdir -p "$OUT"
cp -R "$ROOT/build/MaveGram.app" "$APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.mavgram.demo" "$APP/Contents/Info.plist"
/usr/bin/clang -dynamiclib -fobjc-arc -mmacosx-version-min=10.9 -framework Cocoa \
    -o "$OUT/libtddemo.dylib" "$ROOT/scripts/demo/MGDemoTD.m"
MG_TDJSON_PATH="$OUT/libtddemo.dylib" exec "$APP/Contents/MacOS/MaveGram" "$@"
