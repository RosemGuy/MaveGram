#!/bin/bash
# Сборка libtdjson.dylib для OS X 10.8+ прямо на Mavericks (10.9).
#
# Нужно на маке:
#   1. Xcode 6.2 или Command Line Tools для 10.9 (SDK, ld, install_name_tool)
#   2. MacPorts (https://www.macports.org — у него свой curl/cmake/clang под 10.9):
#        sudo port install cmake clang-17 macports-libcxx
#      (clang-16/15/14/13/11 тоже подойдут — нужен C++17; Apple clang из Xcode 6 не умеет.)
#
# Исходники TDLib и OpenSSL уже лежат в vendor/ (скачаны и подготовлены на хосте:
# сгенерированные файлы TDLib на месте, поэтому gperf и php на маке не нужны).
#
# Переменные окружения:
#   JOBS=2            число потоков сборки (по умолчанию — по ОЗУ, ~3 ГБ на поток)
#   CC=… CXX=…        свои компиляторы
#   MIN_OS=10.8       минимальная версия системы
#   USE_SYSTEM_LIBCXX=1  не использовать macports-libcxx (только если ваш clang справляется с системной)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/vendor"
OUT="$VENDOR/out"
BUILD="$VENDOR/build"
MIN_OS="${MIN_OS:-10.8}"
OPENSSL_TGZ="$VENDOR/openssl-1.1.1w.tar.gz"

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[31mОшибка: %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(uname)" = "Darwin" ] || die "скрипт запускается на маке (в ВМ с Mavericks)."
[ -d "$VENDOR/td" ] || die "нет $VENDOR/td"
[ -f "$OPENSSL_TGZ" ] || die "нет $OPENSSL_TGZ"

SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
[ -n "$SDK" ] && [ -d "$SDK" ] || die "не найден SDK. Установите Xcode/Command Line Tools: xcode-select --install"

# --- Компилятор с поддержкой C++17 ---
if [ -z "${CXX:-}" ]; then
    for v in 19 18 17 16 15 14 13 12 11; do
        if [ -x "/opt/local/bin/clang++-mp-$v" ]; then
            CXX="/opt/local/bin/clang++-mp-$v"; CC="/opt/local/bin/clang-mp-$v"; break
        fi
    done
fi
[ -n "${CXX:-}" ] || die "не найден clang с C++17. Выполните: sudo port install clang-17"
CC="${CC:-${CXX/clang++/clang}}"

CMAKE="$(command -v cmake || true)"
[ -n "$CMAKE" ] || CMAKE=/opt/local/bin/cmake
[ -x "$CMAKE" ] || die "нет cmake. Выполните: sudo port install cmake"

MEM_GB=$(( $(sysctl -n hw.memsize) / 1073741824 ))
JOBS="${JOBS:-$(( MEM_GB / 3 ))}"
[ "$JOBS" -ge 1 ] || JOBS=1

# --- libc++: системная на 10.8/10.9 слишком старая для C++17, берём из MacPorts ---
CXXFLAGS_EXTRA="-mmacosx-version-min=$MIN_OS"
LDFLAGS_EXTRA="-mmacosx-version-min=$MIN_OS -Wl,-dead_strip"
if [ -z "${USE_SYSTEM_LIBCXX:-}" ]; then
    LIBCXX_INC=""
    for d in /opt/local/include/libcxx/v1 /opt/local/libexec/llvm-*/include/c++/v1; do
        [ -f "$d/optional" ] && { LIBCXX_INC="$d"; break; }
    done
    LIBCXX_LIB=""
    for d in /opt/local/lib/libcxx /opt/local/libexec/llvm-*/lib; do
        if [ -f "$d/libc++.a" ] || [ -f "$d/libc++.1.dylib" ] || [ -f "$d/libc++.dylib" ]; then LIBCXX_LIB="$d"; break; fi
    done
    [ -n "$LIBCXX_INC" ] && [ -n "$LIBCXX_LIB" ] || die "не найдена libc++ из MacPorts. Выполните: sudo port install macports-libcxx
(или запустите с USE_SYSTEM_LIBCXX=1, если уверены, что системной хватит)"
    CXXFLAGS_EXTRA="$CXXFLAGS_EXTRA -nostdinc++ -isystem $LIBCXX_INC"
    if [ -f "$LIBCXX_LIB/libc++.a" ] && [ -f "$LIBCXX_LIB/libc++abi.a" ]; then
        # Статически — тогда в .app не придётся класть лишние dylib
        LDFLAGS_EXTRA="$LDFLAGS_EXTRA -nostdlib++ $LIBCXX_LIB/libc++.a $LIBCXX_LIB/libc++abi.a"
        echo "libc++: статически из $LIBCXX_LIB"
    else
        LDFLAGS_EXTRA="$LDFLAGS_EXTRA -nostdlib++ -L$LIBCXX_LIB -lc++ -Wl,-rpath,$LIBCXX_LIB"
        if [ -f "$LIBCXX_LIB/libc++abi.dylib" ] || [ -f "$LIBCXX_LIB/libc++abi.1.dylib" ]; then
            LDFLAGS_EXTRA="$LDFLAGS_EXTRA -lc++abi"
        fi
        echo "libc++: динамически из $LIBCXX_LIB (Makefile положит её в .app)"
    fi
fi
# Заглушки для функций, которых нет в 10.8/10.9 (clock_gettime и т.п.), если установлен legacy-support
if [ -f /opt/local/lib/libMacportsLegacySupport.a ]; then
    CXXFLAGS_EXTRA="$CXXFLAGS_EXTRA -isystem /opt/local/include/LegacySupport"
    LDFLAGS_EXTRA="$LDFLAGS_EXTRA /opt/local/lib/libMacportsLegacySupport.a"
fi

echo "SDK:      $SDK"
echo "CC/CXX:   $CC / $CXX"
echo "cmake:    $CMAKE"
echo "Потоков:  $JOBS (ОЗУ $MEM_GB ГБ)"
echo "Мин. ОС:  $MIN_OS"

mkdir -p "$BUILD" "$OUT/lib"

# --- OpenSSL (статически, только libcrypto/libssl; системные сертификаты не нужны вовсе) ---
if [ ! -f "$OUT/openssl/lib/libcrypto.a" ]; then
    say "OpenSSL 1.1.1w"
    rm -rf "$BUILD/openssl-1.1.1w"
    tar -xzf "$OPENSSL_TGZ" -C "$BUILD"
    (
        cd "$BUILD/openssl-1.1.1w"
        CC="$CC" ./Configure darwin64-x86_64-cc no-shared no-tests no-dso no-engine no-comp no-async \
            "-mmacosx-version-min=$MIN_OS" -isysroot "$SDK" \
            --prefix="$OUT/openssl" --openssldir="$OUT/openssl/ssl"
        make -j"$JOBS" build_libs
        make install_dev
    )
fi

# --- TDLib ---
say "TDLib (это долго: 30–90 минут в ВМ)"
TD_BUILD="$BUILD/td"
rm -f "$TD_BUILD/CMakeCache.txt"
mkdir -p "$TD_BUILD"
"$CMAKE" -S "$VENDOR/td" -B "$TD_BUILD" -G "Unix Makefiles" \
    -DCMAKE_BUILD_TYPE=MinSizeRel \
    -DCMAKE_SYSTEM_NAME=Darwin \
    -DCMAKE_CROSSCOMPILING=ON \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_OS" \
    -DCMAKE_OSX_ARCHITECTURES=x86_64 \
    -DCMAKE_OSX_SYSROOT="$SDK" \
    -DCMAKE_C_COMPILER="$CC" \
    -DCMAKE_CXX_COMPILER="$CXX" \
    -DCMAKE_CXX_FLAGS="$CXXFLAGS_EXTRA" \
    -DCMAKE_C_FLAGS="-mmacosx-version-min=$MIN_OS -DSQLCIPHER_OMIT_LOG_DEVICE" \
    -DCMAKE_SHARED_LINKER_FLAGS="$LDFLAGS_EXTRA" \
    -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_EXTRA" \
    -DCMAKE_MODULE_LINKER_FLAGS="$LDFLAGS_EXTRA" \
    -DOPENSSL_ROOT_DIR="$OUT/openssl" \
    -DOPENSSL_USE_STATIC_LIBS=TRUE \
    -DTD_ENABLE_LTO=OFF
"$CMAKE" --build "$TD_BUILD" --target tdjson -- -j"$JOBS"

LIB="$(find "$TD_BUILD" -name 'libtdjson*.dylib' -type f | head -n 1)"
[ -n "$LIB" ] || die "libtdjson.dylib не собралась"
cp "$LIB" "$OUT/lib/libtdjson.dylib"
chmod u+w "$OUT/lib/libtdjson.dylib"
strip -x "$OUT/lib/libtdjson.dylib"

say "Готово: $OUT/lib/libtdjson.dylib"
otool -L "$OUT/lib/libtdjson.dylib"
echo
echo "Минимальная версия ОС в бинарнике:"
otool -l "$OUT/lib/libtdjson.dylib" | grep -A3 LC_VERSION_MIN_MACOSX | grep version || true
echo
echo "Дальше: make && open build/MaveGram.app"
