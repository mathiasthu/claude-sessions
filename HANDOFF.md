# Handoff

## Update both (2026-12-16)
- A bar with an **Update both** button shows when a Claude update is downloaded, newer than the installed one, and its installer (ShipIt) is running and waiting. Code: `ClaudeApp.swift` (moved out of `ClaudeSessions.swift`, plus `updateClaude()`), bar: `ClaudeUpdateBar`.
- It only reopens profiles that were open. If a profile doesn't quit within 60 s, or the install fails, the profiles it closed are reopened.
- Detection reads `~/Library/Caches/com.anthropic.claudefordesktop.ShipIt/ShipItState.plist` (JSON despite its name). If Claude changes its updater, the bar simply stops showing.
- Checked: `tests/run.sh` (fake app, 15 checks) and a click-through of the real window against fake apps. Detection also found the real waiting update (19.30245.0).
- Not yet checked: a real Claude update through the button.
- Building locally: Command Line Tools 27 lack the SwiftUI macro plugin, so use `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./build.sh` (and the same for `tests/run.sh`), or accept the Xcode licence and use Xcode.

## Current state (2026-12-10)
- Public repo: github.com/mathiasthu/claude-sessions. Each push to `main` that touches code builds `build-<run_number>` with GitHub Actions and publishes `Claude-Sessions.zip` as the latest release.
- Installed copies check `releases/latest` 15 seconds after launch and then every 4 hours (`Updater.swift`). A newer build is downloaded, checked (sha256 digest, bundle id, version, `codesign --verify`), swapped in (the old bundle goes to the Trash) and relaunched. The updater skips while a copy is running.
- `./build.sh` with no `BUILD_NUMBER` makes a dev build (`CSDevBuild = true`) that never self-updates.
- `scripts/claude-account-sync.py` is the single copy of the sync script. It ships inside the app, and the maintainer's `~/bin/claude-account-sync.py` is a symlink to it.

## Gotchas
- The release workflow ignores pushes that only change `*.md`, `docs/**` or `LICENSE`.
- The app must sit in a writable folder or it can't replace itself. It logs this and carries on.
- Ad-hoc signed and not notarized. First launch from a browser download: System Settings > Privacy & Security > Open Anyway (macOS 15 and later), right-click > Open on macOS 14. The steps follow Apple's notice and haven't been tried with this app.
- The release is built for Apple silicon only (`lipo -archs` on 1.0.9 says arm64).
- `docs/window-light.png` and `docs/window-dark.png` (README, 2026-12-27) show the real window with invented sessions, rendered off-screen from a scratch copy of the code. The version in the corner (1.0.9) is part of the picture. `docs/screenshot.jpg` is the old picture and no longer used. Never publish a screenshot of real sessions.
- Keep README pictures under `docs/`: a push that touches any other kind of file builds a release.

## Verified (2026-12-10)
- Signed self-update end to end: build-2 was installed on the maintainer's Desktop, a push produced build-3, and on relaunch the app downloaded it, checked the Ed25519 signature, swapped itself and restarted as 1.0.3 (see `~/Library/Logs/claude-sessions-update.log`).
- Release signing: the private key is in the repo secret `RELEASE_SIGNING_KEY`, with a local copy in `.release-signing-key` (gitignored, mode 600). The public key is in `Updater.swift`. Losing the private key means installed apps can never update again.
- Updates ask first from 1.0.6 on: a bar at the top of the window says "Update ready" with Install and Restart / Later. (1.0.4–1.0.5 used a modal alert, which froze the window, so it was replaced.) Later means it asks again at the next check: 15 seconds after launch, then every 4 hours.

## Not yet verified
- A real copy between two live, signed-in profiles through the app. The `--only` path was only tested on a fake profile tree.
