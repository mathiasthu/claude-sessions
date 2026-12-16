#!/bin/bash
# Tests "Update both" against a fake Claude.app, fake profiles and a fake installer.
# The real Claude is never opened, quit or changed.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(cd "$(mktemp -d)" && pwd -P)"
BUNDLE_ID="io.github.mathiasthu.fake-claude"
swiftc -o "$ROOT/t" ClaudeApp.swift tests/main.swift
swiftc -o "$ROOT/fake-claude" tests/fake-claude.swift
swiftc -o "$ROOT/fake-shipit" tests/fake-shipit.swift

make_app() {  # <path> <version>
  mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources" "$1/Contents/Frameworks/Squirrel.framework/Resources"
  cp "$ROOT/fake-claude" "$1/Contents/MacOS/Claude"
  cp "$ROOT/fake-shipit" "$1/Contents/Frameworks/Squirrel.framework/Resources/ShipIt"
  printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>%s</string><key>CFBundleExecutable</key><string>Claude</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>%s</string></dict></plist>' "$BUNDLE_ID" "$2" > "$1/Contents/Info.plist"
}

setup() {  # <case> <staged version> <install|fail|none>
  D="$ROOT/$1"; mkdir -p "$D/shipit/update.X" "$D/profiles"
  export CLAUDE_SESSIONS_APP="$D/Claude.app" CLAUDE_SESSIONS_SHIPIT="$D/shipit" CLAUDE_SYNC_AS_ROOT="$D/profiles"
  make_app "$D/Claude.app" 1.0.9
  make_app "$D/shipit/update.X/Claude.app" "$2"
  echo "{\"updateBundleURL\":\"file://$D/shipit/update.X/Claude.app/\"}" > "$D/shipit/ShipItState.plist"
  MODE="$3"
}
start_installer() {
  [ "$MODE" = none ] && return
  "$CLAUDE_SESSIONS_APP/Contents/Frameworks/Squirrel.framework/Resources/ShipIt" "$CLAUDE_SESSIONS_APP" "$D/shipit/update.X/Claude.app" "$MODE" &
  sleep 1
}
FAILED=0
expect() {  # <what> <wanted> <got>
  if [[ "$3" == *"$2"* ]]; then echo "ok    $1"; else echo "FAIL  $1: wanted '$2', got '$3'"; FAILED=1; fi
}
installed() { plutil -extract CFBundleShortVersionString raw "$CLAUDE_SESSIONS_APP/Contents/Info.plist"; }

setup both 1.0.10 install; "$ROOT/t" open main; "$ROOT/t" open account2; start_installer
expect "both open: update is offered" 1.0.10 "$("$ROOT/t" waiting)"
expect "both open: stuck while they run" 1.0.9 "$(installed)"
expect "both open: installs" 'installed("1.0.10", notReopened: [])' "$("$ROOT/t" update)"
expect "both open: new version in place" 1.0.10 "$(installed)"
expect "both open: both reopened" main,account2 "$("$ROOT/t" running)"
expect "both open: no longer offered" none "$("$ROOT/t" waiting)"
"$ROOT/t" quit

setup one 1.0.10 install; "$ROOT/t" open main; start_installer
expect "only Main open: installs" 'installed("1.0.10", notReopened: [])' "$("$ROOT/t" update)"
R="$("$ROOT/t" running)"; expect "only Main open: Account 2 stays closed" "=main=" "=$R="
"$ROOT/t" quit

setup fail 1.0.10 fail; "$ROOT/t" open main; "$ROOT/t" open account2; start_installer
expect "installer fails: says so" notInstalled "$("$ROOT/t" update)"
expect "installer fails: both reopened" main,account2 "$("$ROOT/t" running)"
"$ROOT/t" quit

setup refuse 1.0.10 install; touch "$CLAUDE_SESSIONS_APP/Contents/Resources/FAKE_REFUSES_QUIT"
"$ROOT/t" open main; "$ROOT/t" open account2; start_installer
expect "Account 2 won't quit: says so (takes 60 s)" 'didNotQuit' "$("$ROOT/t" update)"
expect "Account 2 won't quit: nothing installed" 1.0.9 "$(installed)"
expect "Account 2 won't quit: Main reopened" main,account2 "$("$ROOT/t" running)"
"$ROOT/t" quit

setup old 1.0.8 install; "$ROOT/t" open main; start_installer
expect "older staged version: not offered" none "$("$ROOT/t" waiting)"
"$ROOT/t" quit
setup noinstaller 1.0.10 none
expect "installer not running: not offered" none "$("$ROOT/t" waiting)"

wait
exit $FAILED
