#!/usr/bin/env python3
"""Copy the Claude desktop app setup from one profile to the other.

Profiles on this Mac (both use the same ~/.claude, so CLAUDE.md, rules, skills,
plugins, memory and chat transcripts are already shared):
  main      ~/Library/Application Support/Claude
  account2  ~/Library/Application Support/Claude-Account2

What this copies (only what is app-side and not tied to the login):
  - Code tab sessions (sidebar list), so you can resume them in the other app
  - local MCP servers from claude_desktop_config.json
  - trusted folders and a few app preferences
  - desktop extensions

Never copied: logins/cookies/tokens, cloud connectors (sign in per account),
scheduled tasks (would run twice), archived sessions, session presets
(the app resets ccd-session-presets.json from its own store on start, so
copying it does not stick; recreate a preset by hand if needed).

The target app must be closed (it rewrites its files on quit). Every run backs
up the target's files first to ~/.config-backups/claude-account-sync/.

Usage:
  claude-account-sync.py                 main -> account2 (target must be closed)
  claude-account-sync.py --reverse       account2 -> main
  claude-account-sync.py --wait          wait for the target app to quit first
  claude-account-sync.py --relaunch      open the target app when done
  claude-account-sync.py --dry-run       show what would change, write nothing
  claude-account-sync.py --limit 10      only the 10 most recently active sessions
  claude-account-sync.py --only ID[,ID]  copy only these sessions (local_... ids);
                                         skips config and extensions
  claude-account-sync.py --list          print both profiles' sessions as JSON
                                         (used by ~/Desktop/Claude Sessions.app)

Env CLAUDE_SYNC_AS_ROOT overrides the Application Support folder (for tests).
"""
import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import tarfile
import time
from datetime import datetime

HOME = os.path.expanduser("~")
AS = os.environ.get("CLAUDE_SYNC_AS_ROOT") or os.path.join(HOME, "Library", "Application Support")
PROFILES = {"main": os.path.join(AS, "Claude"), "account2": os.path.join(AS, "Claude-Account2")}
APP = os.environ.get("CLAUDE_SESSIONS_APP") or "/Applications/Claude.app"
APP_BIN = APP + "/Contents/MacOS/Claude"
BACKUP_ROOT = os.path.join(HOME, ".config-backups", "claude-account-sync")
LOG = os.path.join(HOME, "Library", "Logs", "claude-account-sync.log")

# Preferences that are safe to share. Lists are merged, scalars copied only if missing.
PREF_LISTS = ["localAgentModeTrustedFolders"]
PREF_SCALARS = ["coworkPreferredBrowser", "coworkBrowserToolsEnabled", "quickEntryShortcut"]
# Session fields tied to the source login; dropped when copying a session.
SESSION_DROP = ["bridgeSessionIds", "remoteMcpServersConfig", "connectorKeyHolders",
                "chromeTabGroupId", "cliBinaryPin"]


def log(msg):
    line = f"{datetime.now():%Y-%m-%d %H:%M:%S} {msg}"
    print(line)
    try:
        with open(LOG, "a") as f:
            f.write(line + "\n")
    except OSError:
        pass


def running_profiles():
    """Return the set of profile dirs whose Claude main process is running."""
    out = subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout
    dirs = set()
    for line in out.splitlines():
        if not line.startswith(APP_BIN):
            continue
        marker = "--user-data-dir="
        if marker in line:
            dirs.add(line.split(marker, 1)[1].split(" --", 1)[0].strip())
        else:
            dirs.add(PROFILES["main"])
    return dirs


def load(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def write_atomic(path, data, dry):
    if dry:
        return
    tmp = path + ".sync-tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent="\t")
    if os.path.getsize(tmp) == 0:
        raise RuntimeError(f"empty temp file for {path}")
    json.load(open(tmp))  # must parse
    if os.path.exists(path):
        shutil.copymode(path, tmp)
    os.replace(tmp, path)


def account_dir(profile):
    """claude-code-sessions/<account>/<org> of a profile: the one used most recently.
    (A profile keeps old folders after a re-login or account change, so pick by the
    newest session file, not by session count.)"""
    cands = glob.glob(os.path.join(profile, "claude-code-sessions", "*", "*"))
    cands = [c for c in cands if os.path.isdir(c)]
    if not cands:
        return None

    def newest(c):
        return max((os.path.getmtime(f) for f in glob.glob(os.path.join(c, "local_*.json"))), default=0)
    return max(cands, key=newest)


def backup(dst, dry):
    os.makedirs(BACKUP_ROOT, exist_ok=True)
    name = f"{datetime.now():%Y%m%d-%H%M%S}-{os.path.basename(dst)}.tgz"
    path = os.path.join(BACKUP_ROOT, name)
    items = ["claude_desktop_config.json", "ccd-session-presets.json", "extensions-installations.json",
             "claude-code-sessions", "Claude Extensions Settings"]
    if dry:
        log(f"[dry] would back up {items} to {path}")
        return path
    with tarfile.open(path, "w:gz") as t:
        for it in items:
            p = os.path.join(dst, it)
            if os.path.exists(p):
                t.add(p, arcname=it)
    if os.path.getsize(path) == 0:
        raise RuntimeError("backup is empty, stopping")
    log(f"backup: {path} ({os.path.getsize(path)} bytes)")
    return path


def sync_desktop_config(src, dst, dry):
    s = load(os.path.join(src, "claude_desktop_config.json"), {})
    dpath = os.path.join(dst, "claude_desktop_config.json")
    d = load(dpath, {})
    changed = []
    for name, cfg in s.get("mcpServers", {}).items():
        d.setdefault("mcpServers", {})
        if name not in d["mcpServers"]:
            d["mcpServers"][name] = cfg
            changed.append(f"mcp server {name}")
    sp, dp = s.get("preferences", {}), d.setdefault("preferences", {})
    for k in PREF_LISTS:
        merged = list(dp.get(k, []))
        add = [x for x in sp.get(k, []) if x not in merged]
        if add:
            dp[k] = merged + add
            changed.append(f"{k} +{len(add)}")
    for k in PREF_SCALARS:
        if k in sp and k not in dp:
            dp[k] = sp[k]
            changed.append(k)
    if changed:
        write_atomic(dpath, d, dry)
    log(f"desktop config: {', '.join(changed) or 'nothing new'}")


def sync_extensions(src, dst, dry):
    added = []
    for sub in ["Claude Extensions", "Claude Extensions Settings"]:
        sdir, ddir = os.path.join(src, sub), os.path.join(dst, sub)
        if not os.path.isdir(sdir):
            continue
        for name in sorted(os.listdir(sdir)):
            sp, dp = os.path.join(sdir, name), os.path.join(ddir, name)
            if os.path.exists(dp):
                continue
            added.append(f"{sub}/{name}")
            if dry:
                continue
            os.makedirs(ddir, exist_ok=True)
            if os.path.isdir(sp):
                shutil.copytree(sp, dp, symlinks=True)
            else:
                shutil.copy2(sp, dp)
    s = load(os.path.join(src, "extensions-installations.json"))
    if s:
        dpath = os.path.join(dst, "extensions-installations.json")
        d = load(dpath, {"extensions": {}})
        new = {k: v for k, v in s.get("extensions", {}).items() if k not in d.setdefault("extensions", {})}
        if new:
            d["extensions"].update(new)
            for k, v in s.items():
                d.setdefault(k, v)
            write_atomic(dpath, d, dry)
            added.append(f"extensions-installations +{len(new)}")
    log(f"extensions: {', '.join(added) or 'nothing new'}")


def sync_presets(src, dst, src_acct, dst_acct, dry):
    s = load(os.path.join(src, "ccd-session-presets.json"), {})
    dpath = os.path.join(dst, "ccd-session-presets.json")
    d = load(dpath, {"byAccount": {}})
    sp = s.get("byAccount", {}).get(src_acct, {}).get("presets", [])
    da = d.setdefault("byAccount", {}).setdefault(dst_acct, {"presets": [], "builtIns": {}})
    have = {p.get("id") for p in da.setdefault("presets", [])}
    new = [p for p in sp if p.get("id") not in have]
    if new:
        da["presets"].extend(new)
        write_atomic(dpath, d, dry)
    log(f"presets: {', '.join(p.get('name', '?') for p in new) or 'nothing new'}")


def transcript_exists(cli_id):
    return bool(cli_id) and bool(glob.glob(os.path.join(HOME, ".claude", "projects", "*", cli_id + ".jsonl")))


def list_sessions():
    """JSON for the Claude Sessions app: every session of both profiles."""
    out = {"running": sorted(k for k, p in PROFILES.items() if p in running_profiles()), "profiles": {}}
    ids = {}
    for key, prof in PROFILES.items():
        d = account_dir(prof)
        rows = []
        for sf in glob.glob(os.path.join(d, "local_*.json")) if d else []:
            s = load(sf) or {}
            sid = os.path.basename(sf)[:-5]
            rows.append({"id": sid, "title": s.get("title") or "(untitled)",
                         "lastActivityAt": s.get("lastActivityAt", 0), "cwd": s.get("cwd", ""),
                         "archived": bool(s.get("isArchived")),
                         "hasTranscript": transcript_exists(s.get("cliSessionId"))})
        rows.sort(key=lambda r: r["lastActivityAt"], reverse=True)
        out["profiles"][key] = rows
        ids[key] = {r["id"]: r["lastActivityAt"] for r in rows}
    for key, other in (("main", "account2"), ("account2", "main")):
        for r in out["profiles"][key]:
            o = ids[other].get(r["id"])
            r["inOther"] = "no" if o is None else ("same" if o >= r["lastActivityAt"] else "older")
    print(json.dumps(out))
    return 0


def sync_sessions(src_dir, dst_dir, dry, limit=0, only=None):
    copied, updated, skipped = 0, 0, []
    cands = []
    for sf in glob.glob(os.path.join(src_dir, "local_*.json")):
        if only is not None and os.path.basename(sf)[:-5] not in only:
            continue
        s = load(sf)
        if s and (only is not None or not s.get("isArchived")):
            cands.append((s.get("lastActivityAt", 0), sf, s))
    cands.sort(key=lambda c: c[0], reverse=True)
    if limit:
        cands = cands[:limit]
    for _, sf, s in cands:
        if not transcript_exists(s.get("cliSessionId")):
            skipped.append(s.get("title", os.path.basename(sf)))
            continue
        df = os.path.join(dst_dir, os.path.basename(sf))
        d = load(df)
        if d and d.get("lastActivityAt", 0) >= s.get("lastActivityAt", 0):
            continue
        for k in SESSION_DROP:
            s.pop(k, None)
        if isinstance(s.get("enabledMcpTools"), dict):
            s["enabledMcpTools"] = {k: v for k, v in s["enabledMcpTools"].items() if k.startswith("local:")}
        if not dry:
            os.makedirs(dst_dir, exist_ok=True)
        write_atomic(df, s, dry)
        if d:
            updated += 1
        else:
            copied += 1
    log(f"sessions{f' (last {limit})' if limit else ''}: {copied} new, {updated} updated" + (f", {len(skipped)} skipped (no transcript): {', '.join(skipped)}" if skipped else ""))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--reverse", action="store_true", help="copy account2 -> main")
    ap.add_argument("--wait", action="store_true", help="wait (up to 2 h) for the target app to quit")
    ap.add_argument("--relaunch", action="store_true", help="open the target app afterwards")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--limit", type=int, default=0, help="only the N most recently active sessions (0 = all)")
    ap.add_argument("--only", default="", help="comma-separated local_... session ids; sessions only")
    ap.add_argument("--list", action="store_true", help="print both profiles' sessions as JSON")
    a = ap.parse_args()
    if a.list:
        return list_sessions()
    only = {x.strip() for x in a.only.split(",") if x.strip()} or None

    src_key, dst_key = ("account2", "main") if a.reverse else ("main", "account2")
    src, dst = PROFILES[src_key], PROFILES[dst_key]
    dry = a.dry_run
    log(f"--- sync {src_key} -> {dst_key}{' (dry run)' if dry else ''}")

    if not dry:
        deadline = time.time() + 7200
        while dst in running_profiles():
            if not a.wait:
                log(f"stop: the {dst_key} Claude app is open. Quit it (Cmd+Q) and run again, or use --wait.")
                return 2
            if time.time() > deadline:
                log("stop: waited 2 hours, target app still open")
                return 2
            time.sleep(2)
        time.sleep(2)  # let it finish writing files

    src_dir, dst_dir = account_dir(src), account_dir(dst)
    if not src_dir or not dst_dir:
        log("stop: could not find the sessions folder in one of the profiles (sign in to both apps once)")
        return 1
    src_acct, dst_acct = src_dir.split(os.sep)[-2], dst_dir.split(os.sep)[-2]

    backup(dst, dry)
    if only is None:
        sync_desktop_config(src, dst, dry)
        sync_extensions(src, dst, dry)
    sync_sessions(src_dir, dst_dir, dry, a.limit, only)
    log("done")

    if a.relaunch and not dry:
        if dst_key == "main":
            subprocess.run(["open", "-n", "-a", APP])
        else:
            subprocess.run(["open", "-n", "-a", APP, "--args", f"--user-data-dir={dst}"])
        log(f"relaunched {dst_key} app")
    return 0


if __name__ == "__main__":
    sys.exit(main())
