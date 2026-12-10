// Claude Sessions: see both Claude desktop profiles' Code sessions side by side
// and copy chosen sessions from one profile to the other.
// The copying is done by the bundled claude-account-sync.py (--list / --only),
// which backs up the target first. Build: ./build.sh
import SwiftUI
import AppKit

let home = FileManager.default.homeDirectoryForCurrentUser.path
let syncScript = Bundle.main.path(forResource: "claude-account-sync", ofType: "py") ?? home + "/bin/claude-account-sync.py"
let python = FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/python3") ? "/opt/homebrew/bin/python3" : "/usr/bin/python3"
let appBin = "/Applications/Claude.app/Contents/MacOS/Claude"
let account2Dir = home + "/Library/Application Support/Claude-Account2"
let autoSyncOffFlag = home + "/.config/claude-account-sync/auto-sync-off"
/// The "Auto-copy when switching" option only matters if the optional switch scripts are installed.
let hasSwitchScripts = FileManager.default.fileExists(atPath: home + "/bin/claude-account2-switch.sh")

enum Profile: String, CaseIterable, Identifiable {
    case main, account2
    var id: String { rawValue }
    var name: String { self == .main ? "Main" : "Account 2" }
    var other: Profile { self == .main ? .account2 : .main }
}

struct Session: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let lastActivityAt: Double
    let cwd: String
    let archived: Bool
    let hasTranscript: Bool
    let inOther: String   // "no" | "same" | "older"
    var folder: String { cwd.isEmpty ? "" : (cwd as NSString).lastPathComponent }
    var date: Date { Date(timeIntervalSince1970: lastActivityAt / 1000) }
}

struct Listing: Codable {
    let running: [String]
    let profiles: [String: [Session]]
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
    var args = ["-n", "-a", "/Applications/Claude.app"]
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

@MainActor
final class Store: ObservableObject {
    @Published var sessions: [Profile: [Session]] = [:]
    @Published var running: Set<Profile> = []
    @Published var selected: [Profile: Set<String>] = [.main: [], .account2: []]
    @Published var status = "Loading…"
    @Published var busy = false
    @Published var pendingCopy: Profile?
    @Published var updateReady: String?
    @Published var autoSyncOn = !FileManager.default.fileExists(atPath: autoSyncOffFlag)
    private var timer: Timer?

    init() {
        Updater.shared.isBusy = { [weak self] in self?.busy ?? false }
        Updater.shared.onUpdateReady = { [weak self] v in self?.updateReady = v }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            Task { @MainActor in if self?.busy == false { self?.refresh(quiet: true) } }
        }
    }

    func refresh(quiet: Bool = false) {
        Task.detached {
            let (code, out) = run(python, [syncScript, "--list"])
            let listing = try? JSONDecoder().decode(Listing.self, from: Data(out.utf8))
            await MainActor.run {
                guard code == 0, let l = listing else {
                    self.status = "Could not read sessions: \(out.prefix(200))"; return
                }
                for p in Profile.allCases { self.sessions[p] = l.profiles[p.rawValue] ?? [] }
                self.running = Set(l.running.compactMap(Profile.init(rawValue:)))
                if !quiet { self.status = "Up to date" }
            }
        }
    }

    func setAutoSync(_ on: Bool) {
        let fm = FileManager.default
        if on { try? fm.removeItem(atPath: autoSyncOffFlag) }
        else {
            try? fm.createDirectory(atPath: (autoSyncOffFlag as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: autoSyncOffFlag, contents: Data("Created by Claude Sessions.app\n".utf8))
        }
        autoSyncOn = !fm.fileExists(atPath: autoSyncOffFlag)
    }

    func toggleApp(_ p: Profile) {
        busy = true
        let isRunning = running.contains(p)
        status = isRunning ? "Quitting \(p.name)…" : "Opening \(p.name)…"
        Task.detached {
            if isRunning { _ = quitApp(p) } else { openApp(p); try? await Task.sleep(for: .seconds(3)) }
            await MainActor.run { self.busy = false; self.refresh() }
        }
    }

    func copy(from src: Profile) {
        let ids = Array(selected[src] ?? [])
        guard !ids.isEmpty else { return }
        let dst = src.other
        let wasRunning = running.contains(dst)
        busy = true
        status = wasRunning ? "Quitting \(dst.name) to copy…" : "Copying…"
        Task.detached {
            if wasRunning && !quitApp(dst) {
                await MainActor.run {
                    self.busy = false
                    self.status = "\(dst.name) did not quit within 60 s. Nothing copied."
                }
                return
            }
            var args = [syncScript, "--only", ids.joined(separator: ",")]
            if src == .account2 { args.append("--reverse") }
            let (code, out) = run(python, args)
            if wasRunning { openApp(dst) }
            let summary = out.split(separator: "\n").first { $0.contains("sessions") }
                .map { String($0.dropFirst(20)) } ?? out.split(separator: "\n").last.map(String.init) ?? ""
            await MainActor.run {
                self.busy = false
                self.status = code == 0 ? "Copied to \(dst.name): \(summary)" : "Copy failed: \(summary)"
                if code == 0 { self.selected[src] = [] }
                self.refresh(quiet: true)
            }
        }
    }
}

// MARK: - Look

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

extension Profile {
    var tint: Color { self == .main ? Color(hex: 0xE0703F) : Color(hex: 0x5B7CFA) }
    var initial: String { self == .main ? "M" : "2" }
}

// MARK: - Session row

struct SessionRow: View {
    let s: Session
    let profile: Profile
    let selected: Bool
    let toggle: () -> Void
    @State private var hover = false

    /// One plain sentence about the other account, or nothing.
    var note: (String, Color)? {
        switch s.inOther {
        case "same": return ("Also in \(profile.other.name)", .secondary)
        case "older": return ("Changed since last copy", .orange)
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16))
                .foregroundStyle(selected ? profile.tint : Color.secondary.opacity(0.45))
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                HStack(spacing: 0) {
                    Text(s.date, format: .relative(presentation: .named))
                    if !s.folder.isEmpty { Text("  ·  " + s.folder).lineLimit(1) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let (text, tint) = note {
                Text(text).font(.caption).foregroundStyle(tint)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? profile.tint.opacity(0.12) : (hover ? Color.primary.opacity(0.04) : .clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .onHover { hover = $0 }
        .help(s.cwd)
    }
}

// MARK: - Account pane

struct AccountPane: View {
    let profile: Profile
    @ObservedObject var store: Store
    let search: String
    let hideInBoth: Bool
    let copy: (Profile) -> Void

    var rows: [Session] {
        (store.sessions[profile] ?? []).filter { s in
            !s.archived &&
            !(hideInBoth && s.inOther == "same") &&
            (search.isEmpty || s.title.localizedCaseInsensitiveContains(search) || s.folder.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        let isRunning = store.running.contains(profile)
        let sel = store.selected[profile] ?? []
        let visible = rows
        VStack(spacing: 0) {
            // Header: who, running or not, open/quit
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(profile.tint.gradient)
                    Text(profile.initial).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.name).font(.system(size: 15, weight: .semibold))
                    Text(isRunning ? "Open" : "Closed")
                        .font(.caption).foregroundStyle(isRunning ? .green : .secondary)
                }
                Spacer()
                Button(isRunning ? "Quit" : "Open") { store.toggleApp(profile) }
                    .disabled(store.busy)
            }
            .padding(12)

            Divider()

            if visible.isEmpty {
                ContentUnavailableView(search.isEmpty ? "Nothing to show" : "No matches",
                                       systemImage: search.isEmpty ? "tray" : "magnifyingglass")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(visible) { s in
                            SessionRow(s: s, profile: profile, selected: sel.contains(s.id)) {
                                if sel.contains(s.id) { store.selected[profile, default: []].remove(s.id) }
                                else { store.selected[profile, default: []].insert(s.id) }
                            }
                        }
                    }
                    .padding(6)
                }
            }

            Divider()

            // Footer: the one action
            HStack {
                if sel.isEmpty {
                    Text("Click sessions to select them").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Clear") { store.selected[profile] = [] }.buttonStyle(.borderless).font(.caption)
                }
                Spacer()
                Button {
                    copy(profile)
                } label: {
                    Text(sel.isEmpty ? "Copy to \(profile.other.name)"
                                     : "Copy \(sel.count) to \(profile.other.name)")
                        .monospacedDigit()
                }
                .buttonStyle(.borderedProminent)
                .tint(profile.other.tint)
                .disabled(sel.isEmpty || store.busy)
            }
            .padding(10)
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

// MARK: - Update bar

struct UpdateBar: View {
    let version: String
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text("Update ready: Claude Sessions " + version)
                .font(.callout.weight(.medium))
            Spacer()
            Button("Later") { store.updateReady = nil }
            Button("Install and Restart") { install() }
                .buttonStyle(.borderedProminent)
                .disabled(store.busy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.1))
    }

    func install() {
        Task { await Updater.shared.installPending() }
    }
}

// MARK: - Window

struct ContentView: View {
    @StateObject var store = Store()
    @State var search = ""
    @AppStorage("hideInBoth") var hideInBoth = false

    var body: some View {
        VStack(spacing: 0) {
            if let v = store.updateReady {
                UpdateBar(version: v, store: store)
            }
            HStack(spacing: 14) {
                AccountPane(profile: .main, store: store, search: search, hideInBoth: hideInBoth, copy: request)
                AccountPane(profile: .account2, store: store, search: search, hideInBoth: hideInBoth, copy: request)
            }
            .padding(14)

            // Bottom bar: status left, settings right
            HStack(spacing: 8) {
                if store.busy { ProgressView().controlSize(.small) }
                Text(store.status).lineLimit(1).foregroundStyle(.secondary)
                Text("v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"))
                    .foregroundStyle(.tertiary)
                    .help("Updates install automatically from GitHub releases")
                Spacer()
                Toggle("Hide sessions already in both", isOn: $hideInBoth)
                if hasSwitchScripts {
                    Toggle("Auto-copy when switching accounts",
                           isOn: Binding(get: { store.autoSyncOn }, set: { store.setAutoSync($0) }))
                        .help("On: the Switch to Account 2 / Switch to Main buttons copy your last 10 sessions every time. Off: accounts stay separate.")
                }
            }
            .toggleStyle(.checkbox)
            .font(.caption)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.bar)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 900, minHeight: 560)
        .searchable(text: $search, placement: .toolbar, prompt: "Search")
        .toolbar {
            ToolbarItem {
                Button { store.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(store.busy)
                    .keyboardShortcut("r")
            }
        }
        .navigationTitle("Claude Sessions")
        .alert(item: $store.pendingCopy) { src in
            Alert(title: Text("Close \(src.other.name) to copy?"),
                  message: Text("\(src.other.name) is open. It will close, get the \(store.selected[src]?.count ?? 0) session(s), then open again. Anything running in it stops."),
                  primaryButton: .default(Text("Close, copy, reopen")) { store.copy(from: src) },
                  secondaryButton: .cancel())
        }
    }

    func request(_ src: Profile) {
        if store.running.contains(src.other) { store.pendingCopy = src } else { store.copy(from: src) }
    }
}

@main
struct ClaudeSessionsApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        Updater.shared.start()
    }
    var body: some Scene {
        WindowGroup("Claude Sessions") { ContentView() }
            .windowResizability(.contentMinSize)
            .windowToolbarStyle(.unified)
    }
}
