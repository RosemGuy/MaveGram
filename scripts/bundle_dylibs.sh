#!/bin/bash
# Копирует в MaveGram.app/Contents/Frameworks все несистемные зависимости libtdjson.dylib
# (например libc++ из MacPorts) и переписывает пути на @loader_path, чтобы .app
# можно было перенести на Mac без MacPorts (в т.ч. на 10.8).
set -e
APP="$1"
FW="$APP/Contents/Frameworks"
[ -d "$FW" ] || { echo "нет $FW"; exit 1; }

is_system() {
    case "$1" in
        /usr/lib/*|/System/*|@loader_path/*|@executable_path/*|@rpath/*) return 0 ;;
        *) return 1 ;;
    esac
}

process() {
    local lib="$1" dep name
    install_name_tool -id "@loader_path/$(basename "$lib")" "$lib"
    otool -L "$lib" | tail -n +2 | awk '{print $1}' | while read -r dep; do
        [ -n "$dep" ] || continue
        if is_system "$dep"; then continue; fi
        name=$(basename "$dep")
        if [ ! -f "$FW/$name" ]; then
            echo "  + $name (из $dep)"
            cp "$dep" "$FW/$name"
            chmod u+w "$FW/$name"
            process "$FW/$name"
        fi
        install_name_tool -change "$dep" "@loader_path/$name" "$lib"
    done
}

echo "Упаковка зависимостей TDLib:"
process "$FW/libtdjson.dylib"
echo "Зависимости libtdjson.dylib:"
otool -L "$FW/libtdjson.dylib" | tail -n +2
