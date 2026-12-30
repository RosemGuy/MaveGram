#!/bin/bash
# Собирает build/MaveGram.dmg с окном установки: фон, MaveGram.app слева, ярлык «Программы» справа.
#
# Фон рисуется вручную и кладётся в Resources/:
#   dmg-background.png      560×360  (обязательно, если нужен фон)
#   dmg-background@2x.png   1120×720 (необязательно, для Retina)
# Разметка — Resources/dmg-background-template.png. Нет фона — образ соберётся без него.
#
# Запускать на Mac из корня проекта (так делает `make dmg`): нужен Finder, чтобы разложить окно.
set -e
cd "$(dirname "$0")/.."
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH

NAME=${APP_NAME:-MaveGram}
APP="build/$NAME.app"
OUT="build/$NAME.dmg"
BG="Resources/dmg-background.png"
BG2="Resources/dmg-background@2x.png"
# Окно и иконки — в точках, начало координат в левом верхнем углу окна (как в шаблоне)
WIN_W=560; WIN_H=360
ICON=112
APP_X=150; APP_Y=170
APPS_X=410; APPS_Y=170

[ -d "$APP" ] || { echo "Нет $APP — сначала make app"; exit 1; }

STAGE=$(mktemp -d /tmp/mavegram-dmg.XXXXXX)
RW="$STAGE.rw.dmg"
trap 'hdiutil detach -quiet "/Volumes/$NAME" 2>/dev/null || true; rm -rf "$STAGE" "$RW"' EXIT

cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
HAS_BG=0
if [ -f "$BG" ]; then
    mkdir "$STAGE/.background"
    if [ -f "$BG2" ]; then
        # Один TIFF с обоими разрешениями — Finder сам берёт нужное
        tiffutil -cathidpicheck "$BG" "$BG2" -out "$STAGE/.background/background.tiff" >/dev/null
        BGFILE=background.tiff
    else
        cp "$BG" "$STAGE/.background/background.png"
        BGFILE=background.png
    fi
    HAS_BG=1
fi

hdiutil detach -quiet "/Volumes/$NAME" 2>/dev/null || true
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ "$RW"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$RW"

BG_LINE=""
[ $HAS_BG = 1 ] && BG_LINE="set background picture of opts to file \".background:$BGFILE\""
osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 200 + $WIN_W, 120 + $WIN_H}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to $ICON
        set text size of opts to 13
        $BG_LINE
        set position of item "$NAME.app" of container window to {$APP_X, $APP_Y}
        set position of item "Applications" of container window to {$APPS_X, $APPS_Y}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT

# Finder пишет .DS_Store не сразу
sync; sleep 2
chmod -Rf go-w "/Volumes/$NAME" 2>/dev/null || true
hdiutil detach -quiet "/Volumes/$NAME"
rm -f "$OUT"
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT"
echo "created: $OUT"
