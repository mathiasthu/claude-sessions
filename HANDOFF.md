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

## Not yet verified
- A real copy between two live, signed-in profiles through the app. The `--only` path was only tested on a fake profile tree.
