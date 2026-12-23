#!/bin/bash
# Ставить або оновлює «Чеки» до останньої версії з GitHub.
set -euo pipefail
URL="https://github.com/Vlad-Drishchuk/cheky/releases/latest/download/Cheky.zip"
DEST="${CHEKY_DEST:-/Applications}"
APP="$DEST/Чеки.app"
[ "$(uname)" = "Darwin" ] || { echo "«Чеки» працюють лише на Mac."; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || { echo "Потрібна macOS 14 або новіша."; exit 1; }
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; APP="$DEST/Чеки.app"; mkdir -p "$DEST"; fi
if pgrep -f "$APP/Contents/MacOS/Cheky" >/dev/null; then echo "Програма відкрита. Збережіть чеки, закрийте її та запустіть установку ще раз."; exit 1; fi
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
echo "Завантажую останню версію…"
curl -fsSL --proto '=https' "$URL" -o "$T/Cheky.zip"
ditto -x -k "$T/Cheky.zip" "$T/new"
codesign --verify --strict "$T/new/Чеки.app"
V=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$T/new/Чеки.app/Contents/Info.plist")
if [ -d "$APP" ]; then mv "$APP" "$HOME/.Trash/Чеки $(date +%Y%m%d-%H%M%S).app"; fi
ditto "$T/new/Чеки.app" "$APP"
echo "Готово: «Чеки» $V встановлено в $DEST."
[ -n "${CHEKY_DEST:-}" ] || open "$APP"
