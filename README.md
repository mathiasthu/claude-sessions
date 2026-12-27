<p align="center">
  <img src="docs/icon-256.png" alt="Claude Sessions icon" width="112">
</p>

<h1 align="center">Claude Sessions</h1>

<p align="center">
  <strong>Two Claude desktop accounts on one Mac, side by side.</strong><br>
  Keep their sessions apart, and copy one across when you need to.
</p>

<p align="center">
  <a href="https://github.com/mathiasthu/claude-sessions/releases/latest"><strong>Download for macOS</strong></a><br>
  <sub>Free · Apple silicon · macOS 14 or later · needs the Claude desktop app and <code>python3</code></sub>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/window-dark.png">
    <img src="docs/window-light.png" alt="The Claude Sessions window. Main is on the left with two sessions selected and a button that says Copy 2 to Account 2. Account 2 is on the right." width="860">
  </picture>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014+-c85a2c?style=flat-square" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/built%20with-SwiftUI-c85a2c?style=flat-square" alt="Built with SwiftUI">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-c85a2c?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#setting-up-the-second-account">Second account</a> ·
  <a href="#copying-sessions">Copying</a> ·
  <a href="#updates">Updates</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#build-from-source">Build it</a>
</p>

If you run a second copy of the Claude desktop app with its own profile (for a second account), each copy keeps its own list of Code sessions. Claude Sessions puts both lists in one window. Nothing syncs unless you ask.

| Both accounts in one window | Copy only what you pick | Backed up first |
| --- | --- | --- |
| See which app is open, and search by title or folder. | Click the sessions you want, then press **Copy**. | Each copy first backs up the files it may change. |

> [!NOTE]
> This is an unofficial tool, not made by or affiliated with Anthropic. It reads and writes the Claude desktop app's local files, and the format may change with app updates.

## Install

1. Download **Claude-Sessions.zip** from the [latest release](https://github.com/mathiasthu/claude-sessions/releases/latest) and unzip it.
2. Move **Claude Sessions.app** somewhere you can write to, such as `~/Applications` or your Desktop. It has to be able to replace itself when it updates.
3. Try to open it once. The app isn't notarized, so macOS blocks it. Go to **System Settings → Privacy & Security** and click **Open Anyway**. On macOS 14, right-click the app and choose **Open** instead.

In Terminal, this does the same as step 3:

```bash
xattr -dr com.apple.quarantine "/path/to/Claude Sessions.app"
```

Claude has to be in `/Applications`. For `python3`, the one from Homebrew or the Xcode Command Line Tools both work.

## Setting up the second account

Start Claude with its own data folder, then sign in to your second account there:

```bash
open -n -a /Applications/Claude.app --args --user-data-dir="$HOME/Library/Application Support/Claude-Account2"
```

Claude Sessions looks for these two profiles:

| Name in the app | Profile folder |
| --- | --- |
| Main | `~/Library/Application Support/Claude` |
| Account 2 | `~/Library/Application Support/Claude-Account2` |

## Copying sessions

Click the sessions you want, then press **Copy to Account 2** or **Copy to Main**. A label on the row shows what the other account has:

| Label | Meaning |
| --- | --- |
| Also in Main, Also in Account 2 | The other account has this session too. |
| Changed since last copy | This account has a newer version. |

The receiving app has to be closed while its files change. If it's open, Claude Sessions asks first, quits it the normal way (like ⌘Q), copies, and opens it again. The backup goes to `~/.config-backups/claude-account-sync/`.

> [!TIP]
> Continue a session in one app at a time. Two apps writing to the same session will step on each other.

Logins, cookies, cloud connectors and scheduled tasks are never copied.

## Updates

**Claude itself.** Both accounts run from the same Claude.app, and Claude can only install an update when every copy of it is closed. With two open, the update gets stuck. When that happens, a bar at the top offers **Update both**: it asks first, quits both, waits for Claude's own installer, and reopens the ones that were open.

**Claude Sessions.** The app checks GitHub every few hours and asks before it installs anything. It only accepts a release signed with the project's Ed25519 key, whose public half is built into the app. The old version goes to the Trash.

## How it works

Both Claude apps use the same `~/.claude` folder, so chat transcripts already live in one place. What differs is each app's session list, and that's what this tool copies.

The window is a small SwiftUI app. The file work is done by [`scripts/claude-account-sync.py`](scripts/claude-account-sync.py), which ships inside the app.

<details>
<summary><b>Script options and logs</b></summary>

- `--list` prints both profiles' sessions as JSON.
- `--only <ids>` copies just those sessions. It leaves out fields tied to the source login, such as bridge IDs, remote MCP config and connector keys.
- Without `--only` it also copies local MCP servers, trusted folders and desktop extensions.

Copy log: `~/Library/Logs/claude-account-sync.log`. Update log: `~/Library/Logs/claude-sessions-update.log`.

</details>

## Build from source

```bash
git clone https://github.com/mathiasthu/claude-sessions.git
cd claude-sessions
./build.sh            # dev build in dist/, never self-updates
open "dist/Claude Sessions.app"
```

<details>
<summary><b>Release builds and tests</b></summary>

- `BUILD_NUMBER=42 ./build.sh` makes a release build (version 1.0.42). That's what [the release workflow](.github/workflows/release.yml) runs on every push to `main` that changes the app.
- `tests/run.sh` tests "Update both" without touching your real Claude. It uses a fake Claude app, fake profiles and a fake installer.
- The app icon is drawn in code by [`icon/make-icon.swift`](icon/make-icon.swift).

</details>

## License

[MIT](LICENSE)
