#!/bin/zsh
# Випускає версію з файлу VERSION на GitHub: ./release.sh "Що нового"
set -e
cd "${0:a:h}"
V=$(cat VERSION); REPO=$(cat REPO)
[ -n "$1" ] || { echo 'Напишіть, що нового: ./release.sh "…"'; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Спершу збережіть зміни в git"; exit 1; }
[ "$2" = "--no-build" ] || ./package.sh
[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "Чеки.app/Contents/Info.plist")" = "$V" ] || { echo "Програма зібрана не з версії $V"; exit 1; }
T=$(mktemp -d)
swiftc Tools/sign.swift -o "$T/sign"
[ "$("$T/sign" key)" = "$(cat UPDATE_KEY.pub)" ] || { echo "Ключ підпису не той, що в програмі"; exit 1; }
ditto -c -k --keepParent "Чеки.app" "$T/Cheky.zip"
"$T/sign" file "$T/Cheky.zip" > "$T/Cheky.zip.sig"
cp "Чеки.dmg" "$T/Cheky.dmg"
U="https://github.com/$REPO/releases/download/v$V"
echo "{\"tag_name\":\"v$V\",\"assets\":[{\"name\":\"Cheky.zip\",\"browser_download_url\":\"$U/Cheky.zip\"},{\"name\":\"Cheky.zip.sig\",\"browser_download_url\":\"$U/Cheky.zip.sig\"}]}" > "$T/latest.json"
git push origin HEAD
gh release create "v$V" "$T/Cheky.zip" "$T/Cheky.zip.sig" "$T/Cheky.dmg" "$T/latest.json" install.sh --repo "$REPO" --target "$(git rev-parse HEAD)" --title "Чеки $V" --notes "$1"
rm -rf "$T"
