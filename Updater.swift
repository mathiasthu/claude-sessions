// Self-updater: checks the latest GitHub release and, when it is newer than
// this build, downloads and verifies it, asks the user, then swaps the app bundle and relaunches.
// Local developer builds (CSDevBuild = true in Info.plist) never update.
import AppKit
import CryptoKit

final class Updater: @unchecked Sendable {
    static let shared = Updater()
    static let repo = "mathiasthu/claude-sessions"
    static let checkEvery: TimeInterval = 4 * 3600
    /// Ed25519 public key; releases must carry Claude-Sessions.zip.sig made with the
    /// matching private key (kept only in the repo's RELEASE_SIGNING_KEY secret).
    static let releasePublicKey = "cT6LIxw5HwwRUVOyjoYx4J5YFXxD0X12R5scEUj2S94="

    /// Set by the UI; the updater waits while a copy is running.
    @MainActor var isBusy: () -> Bool = { false }
    /// Set by the UI; called with the version string when a verified update is ready.
    @MainActor var onUpdateReady: (String) -> Void = { _ in }
    private var pending: (app: URL, build: Int)?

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
            if let p = pending, p.build == latest {            // already downloaded: show the bar again
                await MainActor.run { onUpdateReady("1.0.\(latest)") }
                return
            }
            guard let asset = rel.assets.first(where: { $0.name.hasSuffix(".zip") }) else { log("build \(latest): no zip"); return }
            if await MainActor.run(body: { isBusy() }) { log("build \(latest) available, app busy, later"); return }
            let sig = rel.assets.first(where: { $0.name == asset.name + ".sig" })?.browser_download_url
            try await install(asset: asset, sigAssetURL: sig, build: latest)
        } catch {
            log("check failed: \(error.localizedDescription)")
        }
    }

    private func install(asset: Release.Asset, sigAssetURL: URL?, build: Int) async throws {
        let fm = FileManager.default
        let appURL = Bundle.main.bundleURL
        let parent = appURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path), !appURL.path.contains("/AppTranslocation/") else {
            log("build \(build) available but \(parent.path) is not writable; download it from GitHub")
            return
        }
        log("downloading build \(build)")
        let (tmpZip, _) = try await URLSession.shared.download(from: asset.browser_download_url)

        // Signature is required: no valid .sig, no update.
        guard let sigAsset = sigAssetURL else { log("build \(build): no signature, skipped"); return }
        let (sigData, _) = try await URLSession.shared.data(from: sigAsset)
        guard let sig = Data(base64Encoded: String(decoding: sigData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)),
              let pubRaw = Data(base64Encoded: Updater.releasePublicKey),
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: pubRaw),
              pub.isValidSignature(sig, for: try Data(contentsOf: tmpZip))
        else { log("build \(build): signature invalid, skipped"); return }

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
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) == 0 else {
            log("build \(build): codesign verify failed, skipped"); return
        }

        // Ask first: the window shows an "Update ready" bar; nothing changes until the user clicks Install.
        let version = newInfo["CFBundleShortVersionString"] as? String ?? "build \(build)"
        pending = (newApp, build)
        log("build \(build) ready, waiting for the user")
        await MainActor.run { onUpdateReady(version) }
    }

    /// Called from the "Install and Restart" button.
    func installPending() async {
        guard let (newApp, build) = pending else { return }
        let fm = FileManager.default
        let appURL = Bundle.main.bundleURL
        if await MainActor.run(body: { isBusy() }) { log("build \(build): app busy, not installing"); return }
        do {
            try fm.trashItem(at: appURL, resultingItemURL: nil)
            try fm.moveItem(at: newApp, to: appURL)
        } catch {
            log("build \(build): install failed: \(error.localizedDescription)"); return
        }
        log("installed build \(build), relaunching")
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", appURL.path]
        try? relaunch.run()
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
