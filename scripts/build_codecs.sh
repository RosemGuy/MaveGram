#!/bin/bash
# Собирает декодеры, которых нет в OS X 10.8/10.9:
#   libwebpdecoder.dylib — картинки стикеров (WebP)
#   libopus.dylib        — голосовые сообщения (Ogg Opus)
# Результат: vendor/out/lib/. После этого: make app (или сборка в Xcode) положит их в MaveGram.app.
set -e
cd "$(dirname "$0")/.."
ROOT="$PWD"
MIN_OS=${MIN_OS:-10.8}
CC=${CC:-/usr/bin/clang}
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH

bash "$ROOT/scripts/build_webp.sh"

VER=1.5.2
TARBALL="$ROOT/vendor/src/opus-$VER.tar.gz"
URL="https://downloads.xiph.org/releases/opus/opus-$VER.tar.gz"
mkdir -p "$ROOT/vendor/src" "$ROOT/vendor/build" "$ROOT/vendor/out/lib"
if [ ! -f "$TARBALL" ]; then
    echo "Скачиваю opus $VER…"
    curl -fL -o "$TARBALL" "$URL"
fi
B="$ROOT/vendor/build/opus-$VER"
rm -rf "$B"
tar xzf "$TARBALL" -C "$ROOT/vendor/build"
cd "$B"
echo "Собираю libopus…"
CC="$CC" CFLAGS="-arch x86_64 -mmacosx-version-min=$MIN_OS -O2" LDFLAGS="-mmacosx-version-min=$MIN_OS" \
    ./configure --disable-doc --disable-extra-programs --disable-static >/dev/null
make -j4 >/dev/null
cp .libs/libopus.0.dylib "$ROOT/vendor/out/lib/libopus.dylib"
chmod u+w "$ROOT/vendor/out/lib/libopus.dylib"
install_name_tool -id @loader_path/libopus.dylib "$ROOT/vendor/out/lib/libopus.dylib"
strip -x "$ROOT/vendor/out/lib/libopus.dylib"
echo "Готово: vendor/out/lib/libopus.dylib"
otool -L "$ROOT/vendor/out/lib/libopus.dylib" | tail -n +2
