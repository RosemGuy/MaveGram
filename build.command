#!/bin/bash
# MaveGram — полная сборка одной командой. Двойной клик в Finder открывает это в Терминале.
# Шаги: проверка инструментов → (при согласии) установка пакетов MacPorts → TDLib → приложение → DMG.
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[31mОшибка: %s\033[0m\n' "$*" >&2; read -r -p "Нажмите Enter, чтобы закрыть…" _ || true; exit 1; }

[ "$(uname)" = "Darwin" ] || die "запускать нужно на маке."
echo "MaveGram: сборка на OS X $(sw_vers -productVersion)"

# 1. Xcode / Command Line Tools
say "Проверка Xcode / Command Line Tools"
if ! xcrun --show-sdk-path >/dev/null 2>&1; then
    echo "Нужны Command Line Tools. Сейчас откроется установщик — после установки запустите build.command снова."
    xcode-select --install || true
    die "Command Line Tools не установлены."
fi
echo "SDK: $(xcrun --show-sdk-path)"

# 2. MacPorts и пакеты
say "Проверка MacPorts"
export PATH="/opt/local/bin:/opt/local/sbin:$PATH"
command -v port >/dev/null 2>&1 || die "нет MacPorts. Установите пакет для вашей версии OS X с https://www.macports.org/install.php
(скачайте его на хосте и скопируйте в ВМ, если Safari на 10.9 не открывает сайт)."

HAVE_CLANG=""
for v in 19 18 17 16 15 14 13 12 11; do [ -x "/opt/local/bin/clang++-mp-$v" ] && { HAVE_CLANG=$v; break; }; done
NEED=""
command -v cmake >/dev/null 2>&1 || NEED="$NEED cmake"
[ -n "$HAVE_CLANG" ] || NEED="$NEED clang-17"
[ -d /opt/local/lib/libcxx ] || [ -d /opt/local/include/libcxx ] || NEED="$NEED macports-libcxx"
if [ -n "$NEED" ]; then
    echo "Не хватает пакетов:$NEED"
    read -r -p "Установить через 'sudo port install$NEED'? (это может занять пару часов) [y/N] " ans
    case "$ans" in
        y|Y|д|Д) sudo port -N install $NEED ;;
        *) die "установите вручную: sudo port install$NEED" ;;
    esac
fi

# 3. TDLib
if [ -f vendor/out/lib/libtdjson.dylib ]; then
    say "TDLib уже собрана (vendor/out/lib/libtdjson.dylib) — пропускаю. Удалите vendor/out, чтобы пересобрать."
else
    say "Сборка TDLib"
    ./scripts/build_tdlib.sh
fi

# 4. Приложение
say "Сборка MaveGram.app"
make app ${API_ID:+API_ID=$API_ID API_HASH=$API_HASH}

# 5. DMG
say "Упаковка в DMG"
make dmg

say "Готово!"
echo "  Приложение: $(pwd)/build/MaveGram.app"
echo "  Образ:      $(pwd)/build/MaveGram.dmg"
open build
read -r -p "Запустить MaveGram сейчас? [Y/n] " run
case "$run" in n|N|н|Н) ;; *) open build/MaveGram.app ;; esac
