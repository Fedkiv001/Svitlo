#!/bin/zsh
set -eu
cd "$(dirname "$0")"
root="Світло.app/Contents"
mkdir -p "$root/MacOS"
cat > "$root/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>ua.local.svitlo.ternopil12</string>
<key>CFBundleExecutable</key><string>Svitlo</string>
<key>CFBundleName</key><string>Світло</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
swiftc -module-cache-path "${TMPDIR:-/tmp}/SvitloCache" -target arm64-apple-macos14.0 -parse-as-library Schedule.swift Widget.swift -o "$root/MacOS/Svitlo"
codesign --force --sign - "Світло.app"
