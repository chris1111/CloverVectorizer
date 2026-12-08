#!/bin/bash
# Double-click: builds CloverVectorizer.app next to this script (needs Xcode / Command Line Tools).
cd "$(dirname "$0")" || exit 1
fail() { echo; echo "Build failed."; exit 1; }
rm -rf .build
swift build -c release || fail
APP="CloverVectorizer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/CloverVectorizer "$APP/Contents/MacOS/CloverVectorizer"
cp -R Resources/. "$APP/Contents/Resources/"
rm -f "$APP/Contents/Resources/AppIcon.png"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>CloverVectorizer</string>
    <key>CFBundleIdentifier</key><string>com.chris1111.CloverVectorizer</string>
    <key>CFBundleName</key><string>Clover Vectorizer</string>
    <key>CFBundleDisplayName</key><string>Clover Vectorizer</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>2.11</string>
    <key>CFBundleVersion</key><string>17</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo
echo "Built $(pwd)/$APP"
# show it in the Finder (not on a CI runner)
if [ -z "$CI" ]; then open -R "$APP" || true; fi
exit 0
