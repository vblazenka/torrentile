#!/bin/bash
# Builds build/bloodrent.app, signed for this Mac only.
#   packaging/make-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."
command -v blood >/dev/null || PATH="$HOME/.blood/bin:$PATH"

app=build/bloodrent.app
mkdir -p build
blood build --release -o build/bloodrent
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
mv build/bloodrent "$app/Contents/MacOS/bloodrent"
cp packaging/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>org.bloodrent.app</string>
    <key>CFBundleName</key><string>bloodrent</string>
    <key>CFBundleExecutable</key><string>bloodrent</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDownloadsFolderUsageDescription</key><string>bloodrent saves what you download here.</string>
    <key>NSLocalNetworkUsageDescription</key><string>bloodrent exchanges data with peers on your network.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
