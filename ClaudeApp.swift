// The Claude desktop app itself: finding, opening and quitting each profile's
// copy, and installing a Claude update that waits for both copies to close.
import AppKit

private let env = ProcessInfo.processInfo.environment
let home = FileManager.default.homeDirectoryForCurrentUser.path

// The three overrides exist so tests can run against a fake app and fake profiles.
let claudeApp = env["CLAUDE_SESSIONS_APP"] ?? "/Applications/Claude.app"
let installerDir = env["CLAUDE_SESSIONS_SHIPIT"] ?? home + "/Library/Caches/com.anthropic.claudefordesktop.ShipIt"
let account2Dir = (env["CLAUDE_SYNC_AS_ROOT"] ?? home + "/Library/Application Support") + "/Claude-Account2"

let appBin = claudeApp + "/Contents/MacOS/Claude"
let installerBin = claudeApp + "/Contents/Frameworks/Squirrel.framework/Resources/ShipIt"

enum Profile: String, CaseIterable, Identifiable {
    case main, account2
    var id: String { rawValue }
    var name: String { self == .main ? "Main" : "Account 2" }
    var other: Profile { self == .main ? .account2 : .main }
}

@discardableResult
func run(_ exe: String, _ args: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    do { try p.run() } catch { return (-1, "\(error)") }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

/// pid of the main Claude process of a profile (not its helper processes).
func pid(of profile: Profile) -> pid_t? {
    let (_, out) = run("/bin/ps", ["-axo", "pid=,command="])
    for line in out.split(separator: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard let sp = t.firstIndex(of: " "), let n = Int32(t[..<sp]) else { continue }
        let cmd = t[sp...].trimmingCharacters(in: .whitespaces)
        guard cmd.hasPrefix(appBin), !cmd.contains("--type=") else { continue }
        let isA2 = cmd.contains("--user-data-dir=" + account2Dir)
        if (profile == .account2) == isA2 && (profile == .account2 || !cmd.contains("--user-data-dir=")) { return n }
    }
    return nil
}

func openApp(_ profile: Profile) {
    var args = ["-n", "-a", claudeApp]
    if profile == .account2 { args += ["--args", "--user-data-dir=" + account2Dir] }
    run("/usr/bin/open", args)
}

/// Ask the app to quit like Cmd+Q. Returns true once it is gone (waits up to 60 s).
func quitApp(_ profile: Profile) -> Bool {
    guard let p = pid(of: profile) else { return true }
    DispatchQueue.main.sync { _ = NSRunningApplication(processIdentifier: p)?.terminate() }
    for _ in 0..<120 {
        Thread.sleep(forTimeInterval: 0.5)
        if pid(of: profile) == nil { Thread.sleep(forTimeInterval: 2); return true }
    }
    return false
}

// MARK: - Claude updates
// Both profiles run from one Claude.app. Claude's installer (ShipIt) waits until
// every copy has quit, so with two profiles open an update never installs, and a
// copy that quit itself to update stays closed.

private func version(ofApp path: String) -> String? {
    NSDictionary(contentsOfFile: path + "/Contents/Info.plist")?["CFBundleShortVersionString"] as? String
}

private func installerRunning() -> Bool {
    run("/bin/ps", ["-axo", "command="]).1.split(separator: "\n").contains { $0.hasPrefix(installerBin) }
}

/// Version of a downloaded Claude update whose installer is waiting, if there is one.
func waitingClaudeUpdate() -> String? {
    guard let data = FileManager.default.contents(atPath: installerDir + "/ShipItState.plist"),
          let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let staged = (state["updateBundleURL"] as? String).flatMap(URL.init(string:)),
          let new = version(ofApp: staged.path), let current = version(ofApp: claudeApp),
          new.compare(current, options: .numeric) == .orderedDescending,
          installerRunning()
    else { return nil }
    return new
}

enum ClaudeUpdateResult: Equatable {
    case installed(String, notReopened: [Profile])
    case nothingWaiting
    case didNotQuit(Profile)
    case notInstalled
}

/// Quit every open profile, let the waiting installer finish, then reopen the ones
/// that were open. Whatever goes wrong, profiles closed here are opened again.
func updateClaude(installTimeout: TimeInterval = 180, progress: (String) -> Void) -> ClaudeUpdateResult {
    guard waitingClaudeUpdate() != nil, let before = version(ofApp: claudeApp) else { return .nothingWaiting }
    var closed: [Profile] = []
    /// Returns the profiles that did not come back.
    func reopen() -> [Profile] {
        for p in closed where pid(of: p) == nil { openApp(p); Thread.sleep(forTimeInterval: 2) }
        return closed.filter { pid(of: $0) == nil }
    }

    for p in Profile.allCases where pid(of: p) != nil {
        progress("Quitting \(p.name)…")
        guard quitApp(p) else { _ = reopen(); return .didNotQuit(p) }
        closed.append(p)
    }

    progress("Installing the Claude update…")
    let deadline = Date().addingTimeInterval(installTimeout)
    while installerRunning() && Date() < deadline { Thread.sleep(forTimeInterval: 1) }
    Thread.sleep(forTimeInterval: 2)   // the installer may reopen one profile itself

    progress("Reopening…")
    let missing = reopen()
    guard let now = version(ofApp: claudeApp), now != before else { return .notInstalled }
    return .installed(now, notReopened: missing)
}
