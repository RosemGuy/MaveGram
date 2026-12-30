#!/bin/bash
# Собирает libwebpdecoder.dylib (только декодер WebP) для OS X 10.8+.
# Нужна, чтобы показывать стикеры: OS X до 11 не умеет WebP.
# Результат: vendor/out/lib/libwebpdecoder.dylib
set -e
cd "$(dirname "$0")/.."
ROOT="$PWD"
VER=1.4.0
TARBALL="$ROOT/vendor/src/libwebp-$VER.tar.gz"
URL="https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-$VER.tar.gz"
MIN_OS=${MIN_OS:-10.8}
CC=${CC:-/usr/bin/clang}

mkdir -p "$ROOT/vendor/src" "$ROOT/vendor/build" "$ROOT/vendor/out/lib"
if [ ! -f "$TARBALL" ]; then
    echo "Скачиваю libwebp $VER…"
    curl -fL -o "$TARBALL" "$URL"
fi

B="$ROOT/vendor/build/libwebp-$VER"
rm -rf "$B"
tar xzf "$TARBALL" -C "$ROOT/vendor/build"
cd "$B"

FLAGS="-arch x86_64 -mmacosx-version-min=$MIN_OS -O2 -fPIC -DNDEBUG"
make -f makefile.unix -j4 src/libwebpdecoder.a CC="$CC" CFLAGS="$FLAGS" >/dev/null

"$CC" -dynamiclib -arch x86_64 -mmacosx-version-min=$MIN_OS \
    -Wl,-all_load src/libwebpdecoder.a \
    -install_name @loader_path/libwebpdecoder.dylib \
    -o "$ROOT/vendor/out/lib/libwebpdecoder.dylib"
strip -x "$ROOT/vendor/out/lib/libwebpdecoder.dylib"
echo "Готово: vendor/out/lib/libwebpdecoder.dylib"
otool -L "$ROOT/vendor/out/lib/libwebpdecoder.dylib" | tail -n +2
