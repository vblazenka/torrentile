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
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>BitTorrent magnet link</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>CFBundleURLSchemes</key><array><string>magnet</string></array>
        </dict>
    </array>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>BitTorrent file</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Default</string>
            <key>LSItemContentTypes</key><array><string>org.bittorrent.torrent</string></array>
        </dict>
    </array>
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key><string>org.bittorrent.torrent</string>
            <key>UTTypeDescription</key><string>BitTorrent file</string>
            <key>UTTypeConformsTo</key><array><string>public.data</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key><array><string>torrent</string></array>
                <key>public.mime-type</key><array><string>application/x-bittorrent</string></array>
            </dict>
        </dict>
    </array>
    <key>NSDownloadsFolderUsageDescription</key><string>bloodrent saves what you download here.</string>
    <key>NSLocalNetworkUsageDescription</key><string>bloodrent exchanges data with peers on your network.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
