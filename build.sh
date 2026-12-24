#!/bin/zsh
# Збирає «Чеки.app» поруч із цим файлом.
set -e
cd "${0:a:h}"
VERSION=$(cat VERSION); REPO=$(cat REPO 2>/dev/null || true)
P=(); T=$(mktemp -d); A="$T/Чеки.app"
mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"
# Окремо для Apple Silicon та Intel, потім в один файл.
for arch in arm64 x86_64; do
  swiftc -swift-version 5 -O -parse-as-library -target $arch-apple-macos14.0 Sources/*.swift -o "$T/$arch" &
  P+=($!)
done
swiftc Tools/icon.swift -o "$T/icon" && "$T/icon" "$T/AppIcon.iconset" && iconutil -c icns "$T/AppIcon.iconset" -o "$A/Contents/Resources/AppIcon.icns"
for p in $P; do wait $p; done
lipo -create "$T/arm64" "$T/x86_64" -output "$A/Contents/MacOS/Cheky"
KEY=$(cat UPDATE_KEY.pub)
cp Sources/seed.json "$A/Contents/Resources/"
cp -R Fonts "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Чеки</string>
<key>CFBundleDisplayName</key><string>Чеки</string>
<key>CFBundleIdentifier</key><string>local.cheky.app</string>
<key>CFBundleExecutable</key><string>Cheky</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>ChekyRepo</key><string>$REPO</string>
<key>ChekyUpdateKey</key><string>$KEY</string>
<key>CFBundleDevelopmentRegion</key><string>uk</string>
<key>ATSApplicationFontsPath</key><string>Fonts</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Фото чека</string><key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.image</string><string>com.adobe.pdf</string></array>
</dict></array>
</dict></plist>
P
codesign --force --sign - "$A"
[ -d "Чеки.app" ] && rm -rf "Чеки.app"
mv "$A" .; rm -rf "$T"; echo "Готово: Чеки.app"
