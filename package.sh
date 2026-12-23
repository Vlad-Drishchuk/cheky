#!/bin/zsh
# Збирає програму і пакує її в Чеки.dmg з намальованою підказкою.
set -e
cd "${0:a:h}"
N="Чеки $(cat VERSION)" # з версією, щоб не сплутати зі старим відкритим диском
[ -e "/Volumes/$N" ] && { echo "Спершу витягніть диск «$N» у Finder"; exit 1; }
[ "$1" = "--no-build" ] || ./build.sh
D=$(mktemp -d); T=$(mktemp -d)
ditto "Чеки.app" "$D/Чеки.app"
ln -s /Applications "$D/Програми"
cp Tools/Прочитай.txt "$D/Як встановити.txt"
mkdir "$D/.background"
swiftc Tools/dmgbg.swift -o "$T/bg" && "$T/bg" "$D/.background/bg.tiff"
hdiutil create -volname "$N" -srcfolder "$D" -fs HFS+ -format UDRW -size 30m -quiet "$T/rw.dmg"
hdiutil attach -quiet -noautoopen "$T/rw.dmg"
trap 'hdiutil detach -quiet "/Volumes/$N" 2>/dev/null || true' EXIT
osascript <<A
with timeout of 60 seconds
tell application "Finder"
  tell disk "$N"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set bounds of w to {200, 140, 840, 608}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 112
    set text size of o to 13
    set background picture of o to file ".background:bg.tiff"
    set position of item "Чеки.app" to {160, 190}
    set position of item "Програми" to {480, 190}
    set position of item "Як встановити.txt" to {320, 345}
    update without registering applications
    delay 2
    close
  end tell
end tell
end timeout
A
sync; [ -f "/Volumes/$N/.DS_Store" ]
hdiutil detach -quiet "/Volumes/$N"; trap - EXIT
hdiutil convert "$T/rw.dmg" -format UDZO -ov -quiet -o "Чеки.dmg"
rm -rf "$D" "$T"; echo "Готово: Чеки.dmg"
