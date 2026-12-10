# Handoff

## Current state (2026-12-10)
- Public repo: github.com/mathiasthu/claude-sessions. Each push to `main` that touches code builds `build-<run_number>` with GitHub Actions and publishes `Claude-Sessions.zip` as the latest release.
- Installed copies check `releases/latest` 15 seconds after launch and then every 4 hours (`Updater.swift`). A newer build is downloaded, checked (sha256 digest, bundle id, version, `codesign --verify`), swapped in (the old bundle goes to the Trash) and relaunched. The updater skips while a copy is running.
- `./build.sh` with no `BUILD_NUMBER` makes a dev build (`CSDevBuild = true`) that never self-updates.
- `scripts/claude-account-sync.py` is the single copy of the sync script. It ships inside the app, and the maintainer's `~/bin/claude-account-sync.py` is a symlink to it.

## Gotchas
- The release workflow ignores pushes that only change `*.md`, `docs/**` or `LICENSE`.
- The app must sit in a writable folder or it can't replace itself. It logs this and carries on.
- Ad-hoc signed and not notarized. First launch from a browser download needs right-click > Open.
- `docs/screenshot.jpg` is made with fake data (`CLAUDE_SYNC_AS_ROOT=<fake tree>`). Never publish a screenshot of real sessions.

## Verified (2026-12-10)
- Signed self-update end to end: build-2 was installed on the maintainer's Desktop, a push produced build-3, and on relaunch the app downloaded it, checked the Ed25519 signature, swapped itself and restarted as 1.0.3 (see `~/Library/Logs/claude-sessions-update.log`).
- Release signing: the private key is in the repo secret `RELEASE_SIGNING_KEY`, with a local copy in `.release-signing-key` (gitignored, mode 600). The public key is in `Updater.swift`. Losing the private key means installed apps can never update again.
- Updates ask first from 1.0.6 on: a bar at the top of the window says "Update ready" with Install and Restart / Later. (1.0.4–1.0.5 used a modal alert, which froze the window, so it was replaced.) Later means it asks again at the next check: 15 seconds after launch, then every 4 hours.

## Not yet verified
- A real copy between two live, signed-in profiles through the app. The `--only` path was only tested on a fake profile tree.
