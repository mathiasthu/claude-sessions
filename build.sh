#!/bin/bash
# Build "Claude Sessions.app" into an output folder (default: dist/).
#   ./build.sh               local dev build (version 0, never self-updates)
#   BUILD_NUMBER=42 ./build.sh  release build 1.0.42 (used by GitHub Actions)
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:-dist}"
APP="$OUT/Claude Sessions.app"
mkdir -p "$OUT"
[ -e "$APP" ] && mv "$APP" "$(mktemp -d)/"   # move a previous build out of the way
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -parse-as-library -O -o "$APP/Contents/MacOS/ClaudeSessions" ClaudeSessions.swift ClaudeApp.swift Updater.swift
cp Info.plist "$APP/Contents/Info.plist"
cp scripts/claude-account-sync.py "$APP/Contents/Resources/claude-account-sync.py"

if [ -n "${BUILD_NUMBER:-}" ]; then
  plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "1.0.$BUILD_NUMBER" "$APP/Contents/Info.plist"
  plutil -replace CSDevBuild -bool false "$APP/Contents/Info.plist"
else
  plutil -replace CSDevBuild -bool true "$APP/Contents/Info.plist"
fi

ICS="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$ICS"
for sz in 16 32 128 256 512; do
  sips -z $sz $sz icon/icon-1024.png --out "$ICS/icon_${sz}x${sz}.png" >/dev/null
  sips -z $((sz*2)) $((sz*2)) icon/icon-1024.png --out "$ICS/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICS" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP" >/dev/null
codesign --verify --deep "$APP"
[ -s "$APP/Contents/MacOS/ClaudeSessions" ]
echo "built $APP ($(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist"))"
