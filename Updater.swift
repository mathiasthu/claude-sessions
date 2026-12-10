// Self-updater: checks the latest GitHub release and, when it is newer than
// this build, downloads it, verifies it, swaps the app bundle and relaunches.
// Local developer builds (CSDevBuild = true in Info.plist) never update.
import AppKit
import CryptoKit

final class Updater: @unchecked Sendable {
    static let shared = Updater()
    static let repo = "mathiasthu/claude-sessions"
    static let checkEvery: TimeInterval = 4 * 3600

    /// Set by the UI; the updater waits while a copy is running.
    @MainActor var isBusy: () -> Bool = { false }

    private let info = Bundle.main.infoDictionary ?? [:]
    private var currentBuild: Int { Int(info["CFBundleVersion"] as? String ?? "0") ?? 0 }
    private var isDevBuild: Bool { info["CSDevBuild"] as? Bool ?? true }
    private let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/claude-sessions-update.log")

    func start() {
        guard !isDevBuild else { log("dev build, updates off"); return }
        Task.detached {
            try? await Task.sleep(for: .seconds(15))
            while true {
                await self.check()
                try? await Task.sleep(for: .seconds(Updater.checkEvery))
            }
        }
    }

    private func log(_ msg: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: logURL) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: logURL)
        }
    }

    private struct Release: Decodable {
        let tag_name: String
        let assets: [Asset]
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
            let digest: String?
        }
    }

    func check() async {
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Updater.repo)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("claude-sessions-updater", forHTTPHeaderField: "User-Agent")
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { log("check: HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)"); return }
            let rel = try JSONDecoder().decode(Release.self, from: data)
            // tags look like build-42
            guard let latest = Int(rel.tag_name.replacingOccurrences(of: "build-", with: "")) else { return }
            guard latest > currentBuild else { return }
            guard let asset = rel.assets.first(where: { $0.name.hasSuffix(".zip") }) else { log("build \(latest): no zip"); return }
            if await MainActor.run(body: { isBusy() }) { log("build \(latest) available, app busy, later"); return }
            try await install(asset: asset, build: latest)
        } catch {
            log("check failed: \(error.localizedDescription)")
        }
    }

    private func install(asset: Release.Asset, build: Int) async throws {
        let fm = FileManager.default
        let appURL = Bundle.main.bundleURL
        let parent = appURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path), !appURL.path.contains("/AppTranslocation/") else {
            log("build \(build) available but \(parent.path) is not writable; download it from GitHub")
            return
        }
        log("downloading build \(build)")
        let (tmpZip, _) = try await URLSession.shared.download(from: asset.browser_download_url)

        if let digest = asset.digest, digest.hasPrefix("sha256:") {
            let hash = SHA256.hash(data: try Data(contentsOf: tmpZip)).map { String(format: "%02x", $0) }.joined()
            guard "sha256:" + hash == digest else { log("build \(build): checksum mismatch, skipped"); return }
        }

        let work = fm.temporaryDirectory.appendingPathComponent("claude-sessions-update-\(build)")
        try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        guard run("/usr/bin/ditto", ["-x", "-k", tmpZip.path, work.path]) == 0,
              let newApp = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" })
        else { log("build \(build): unzip failed"); return }

        let newInfo = Bundle(url: newApp)?.infoDictionary ?? [:]
        guard newInfo["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              Int(newInfo["CFBundleVersion"] as? String ?? "") == build
        else { log("build \(build): bundle id or version mismatch, skipped"); return }
        guard run("/usr/bin/codesign", ["--verify", "--deep", newApp.path]) == 0 else {
            log("build \(build): codesign verify failed, skipped"); return
        }
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        // Swap: old bundle to the Trash (recoverable), new one into place.
        if await MainActor.run(body: { isBusy() }) { log("build \(build): app became busy, later"); return }
        try fm.trashItem(at: appURL, resultingItemURL: nil)
        try fm.moveItem(at: newApp, to: appURL)
        log("installed build \(build), relaunching")

        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", appURL.path]
        try relaunch.run()
        await MainActor.run { NSApp.terminate(nil) }
    }

    @discardableResult
    private func run(_ exe: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
