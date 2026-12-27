#!/bin/bash
# Builds dist/EdgePad.dmg. Needs only Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d)
APP="$TMP/EdgePad.app"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources" ../dist
cp ../assets/icon.icns "$APP/Contents/Resources/"
for A in arm64 x86_64; do swiftc -O -swift-version 5 -target $A-apple-macosx14.0 Sources/*.swift -o "$TMP/$A" & done; wait
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/EdgePad"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>EdgePad</string>
<key>CFBundleIdentifier</key><string>local.edgepad.mac</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundleName</key><string>EdgePad</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.6.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>© 2026 anothervivek</string>
</dict></plist>
P
codesign --force --sign - "$APP"
mkdir "$TMP/dmg"; cp -R "$APP" "$TMP/dmg/"; ln -s /Applications "$TMP/dmg/Applications"
rm -f ../dist/EdgePad.dmg
# The newer tool doesn't mount the image, so it avoids hdiutil's "Resource busy" failures.
diskutil image create from --format UDZO --volumeName EdgePad "$TMP/dmg" ../dist/EdgePad.dmg >/dev/null 2>&1 ||
  hdiutil create -quiet -ov -volname EdgePad -srcfolder "$TMP/dmg" -format UDZO ../dist/EdgePad.dmg
rm -rf "$TMP"; echo "Built dist/EdgePad.dmg"
