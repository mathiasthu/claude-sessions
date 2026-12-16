<p align="center">
  <img src="docs/icon-256.png" width="128" alt="Claude Sessions icon">
</p>

<h1 align="center">Claude Sessions</h1>

<p align="center">
  Run two Claude desktop accounts on one Mac, keep their sessions apart,<br>
  and copy a session across when you need to.
</p>

<p align="center">
  <a href="https://github.com/mathiasthu/claude-sessions/releases/latest"><img src="https://img.shields.io/github/v/release/mathiasthu/claude-sessions?label=download&color=E0703F" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-5B7CFA" alt="macOS 14+">
  <img src="https://img.shields.io/badge/SwiftUI-native-555" alt="SwiftUI">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-555" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/screenshot.jpg" width="820" alt="Claude Sessions window with Main and Account 2 side by side">
</p>

---

If you run a second copy of the Claude desktop app with its own profile (for a second account), each copy keeps its own list of Code sessions. Claude Sessions puts both lists in one window. Pick the sessions you want and copy them to the other account. Nothing syncs unless you ask.

## What it does

- **Both accounts side by side.** You can see which app is open and search by title or folder.
- **Copy only what you pick.** Click sessions, then press **Copy to Account 2** or **Copy to Main**.
- **Plain status on each row.** "Also in Main" means the other account has it. "Changed since last copy" means this account has a newer version.
- **Safe copying.** The receiving app has to be closed while its files change. If it's open, Claude Sessions asks first, quits it the normal way (like ⌘Q), copies, and opens it again. Each copy backs up the receiving profile to `~/.config-backups/claude-account-sync/` first.
- **Update both.** Both accounts run from the same Claude.app, and Claude can only install an update when every copy of it is closed. With two open, the update gets stuck, and an account that closed itself to update stays closed. When that happens, a bar at the top offers **Update both**: it asks first, quits both, waits for Claude's own installer, and reopens the ones that were open.
- **Updates itself.** Every push to `main` builds a new release. The app checks GitHub every few hours. It only installs a release signed with the project's Ed25519 key (the public key is built into the app), then asks whether to install it now or later. On yes it replaces itself and restarts. The old version goes to the Trash.

## Install

1. Download **Claude-Sessions.zip** from the [latest release](https://github.com/mathiasthu/claude-sessions/releases/latest) and unzip it.
2. Move **Claude Sessions.app** somewhere you can write to, such as `~/Applications` or your Desktop. Self-update needs to be able to replace the file.
3. The app is not notarized, so macOS will block it the first time. Right-click it, choose **Open**, then **Open** again. Or run:

   ```bash
   xattr -dr com.apple.quarantine "/path/to/Claude Sessions.app"
   ```

**Requirements:** macOS 14 or later, the Claude desktop app in `/Applications`, and `python3`. The one from Homebrew or the Xcode Command Line Tools both work.

## Setting up the second account

Claude Sessions expects two profiles:

| Name in the app | Profile folder |
|---|---|
| Main | `~/Library/Application Support/Claude` |
| Account 2 | `~/Library/Application Support/Claude-Account2` |

To start the second profile, launch Claude with its own data folder:

```bash
open -n -a /Applications/Claude.app --args --user-data-dir="$HOME/Library/Application Support/Claude-Account2"
```

Sign in to your second account there. Both apps use the same `~/.claude` folder, so chat transcripts already live in one place. What differs is each app's session list, and that's what this tool copies.

## How it works

The window is a small SwiftUI app. The file work is done by [`scripts/claude-account-sync.py`](scripts/claude-account-sync.py), which ships inside the app bundle.

- `--list` prints both profiles' sessions as JSON.
- `--only <ids>` copies just those sessions. It leaves out fields tied to the source login, such as bridge IDs, remote MCP config and connector keys.
- Without `--only` it also copies local MCP servers, trusted folders and desktop extensions.

Logins, cookies, cloud connectors and scheduled tasks are never copied.

Continue a session in one app at a time. Two apps writing to the same session will step on each other.

## Build from source

```bash
git clone https://github.com/mathiasthu/claude-sessions.git
cd claude-sessions
./build.sh            # dev build in dist/, never self-updates
open "dist/Claude Sessions.app"
```

`BUILD_NUMBER=42 ./build.sh` makes a release build (version 1.0.42). That's what [the release workflow](.github/workflows/release.yml) runs on every push to `main`. The app icon is drawn in code by [`icon/make-icon.swift`](icon/make-icon.swift).

To test "Update both" without touching your real Claude, run `tests/run.sh`. It uses a fake Claude app, fake profiles and a fake installer.

## Notes

- This is an unofficial tool, not made by or affiliated with Anthropic. It reads and writes the Claude desktop app's local files, and the format may change with app updates.
- Update log: `~/Library/Logs/claude-sessions-update.log`. Copy log: `~/Library/Logs/claude-account-sync.log`.

## License

[MIT](LICENSE)
