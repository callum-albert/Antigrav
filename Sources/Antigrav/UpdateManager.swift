import AppKit
import Foundation

struct ReleaseInfo: Equatable {
    let tagName: String
    let version: String
    let notes: String
    let htmlURL: URL
    let dmgURL: URL?
}

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(String)
    case available(ReleaseInfo)
    case downloading(ReleaseInfo)
    case readyToRestart(stagedAppURL: URL, workDir: URL, info: ReleaseInfo)
    case downloaded(URL, ReleaseInfo)
    case failed(String)
}

@MainActor
final class UpdateManager: ObservableObject {
    static let repoOwner = "callum-albert"
    static let repoName = "Antigrav"
    nonisolated static let fallbackVersion = "0.1.0"

    nonisolated static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? fallbackVersion
    }

    @Published var state: UpdateState = .idle
    @Published var autoCheckEnabled: Bool {
        didSet { UserDefaults.standard.set(autoCheckEnabled, forKey: "antigrav.autoCheckUpdates") }
    }
    @Published var dismissedVersion: String = ""

    init() {
        if UserDefaults.standard.object(forKey: "antigrav.autoCheckUpdates") == nil {
            self.autoCheckEnabled = true
        } else {
            self.autoCheckEnabled = UserDefaults.standard.bool(forKey: "antigrav.autoCheckUpdates")
        }
    }

    func scheduleAutoCheck() {
        guard autoCheckEnabled else { return }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await checkForUpdates(manual: false)
        }
    }

    func checkForUpdates(manual: Bool) async {
        if case .checking = state { return }
        if case .downloading = state { return }

        if manual {
            dismissedVersion = ""
            state = .checking
        }

        let urlStr = "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases/latest"
        guard let url = URL(string: urlStr) else { return }

        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Antigrav/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                if manual { state = .failed("无法获取服务器响应") }
                return
            }
            if http.statusCode == 404 {
                if manual { state = .upToDate(Self.currentVersion) }
                return
            }
            guard (200...299).contains(http.statusCode) else {
                if manual { state = .failed("GitHub API 返回 HTTP \(http.statusCode)") }
                return
            }

            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = obj["tag_name"] as? String,
                  let htmlStr = obj["html_url"] as? String,
                  let htmlURL = URL(string: htmlStr)
            else {
                if manual { state = .failed("解析发布信息失败") }
                return
            }

            let latestVer = Self.normalizeVersion(tag)
            let notes = (obj["body"] as? String) ?? ""
            var dmgURL: URL?
            if let assets = obj["assets"] as? [[String: Any]] {
                for a in assets {
                    let name = ((a["name"] as? String) ?? "").lowercased()
                    if name.hasSuffix(".dmg"),
                       let dl = a["browser_download_url"] as? String,
                       let u = URL(string: dl) {
                        dmgURL = u
                        break
                    }
                }
            }

            if Self.isNewer(latestVer, than: Self.currentVersion) {
                let info = ReleaseInfo(
                    tagName: tag,
                    version: latestVer,
                    notes: notes,
                    htmlURL: htmlURL,
                    dmgURL: dmgURL
                )
                state = .available(info)
            } else if manual {
                state = .upToDate(Self.currentVersion)
            }
        } catch {
            if manual {
                state = .failed("检查更新失败：\(error.localizedDescription)")
            }
        }
    }

    func downloadAndInstall(_ info: ReleaseInfo) async {
        guard let dmgURL = info.dmgURL else {
            NSWorkspace.shared.open(info.htmlURL)
            return
        }

        state = .downloading(info)
        do {
            var req = URLRequest(url: dmgURL)
            req.setValue("Antigrav/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
            let (tmpURL, resp) = try await URLSession.shared.download(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                state = .failed("下载更新包失败（HTTP \(http.statusCode)）")
                return
            }

            let targetAppPath = Bundle.main.bundlePath
            let canSelfReplace = targetAppPath.hasSuffix(".app")
                && !targetAppPath.hasPrefix("/Volumes/")
                && FileManager.default.isWritableFile(atPath: (targetAppPath as NSString).deletingLastPathComponent)

            if canSelfReplace {
                let workDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("antigrav_update_\(UUID().uuidString)")
                let dmgLocal = workDir.appendingPathComponent("Antigrav.dmg")
                let mountDir = workDir.appendingPathComponent("mnt")
                let stagedApp = workDir.appendingPathComponent("Antigrav.app")

                try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: tmpURL, to: dmgLocal)

                let extracted = try await Task.detached(priority: .userInitiated) { () -> Bool in
                    let attach = Process()
                    attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                    attach.arguments = [
                        "attach", dmgLocal.path,
                        "-nobrowse", "-quiet",
                        "-mountpoint", mountDir.path,
                    ]
                    try attach.run()
                    attach.waitUntilExit()
                    guard attach.terminationStatus == 0 else { return false }

                    defer {
                        let detach = Process()
                        detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                        detach.arguments = ["detach", mountDir.path, "-quiet", "-force"]
                        try? detach.run()
                        detach.waitUntilExit()
                    }

                    let srcApp = mountDir.appendingPathComponent("Antigrav.app")
                    guard FileManager.default.fileExists(atPath: srcApp.path) else { return false }
                    try FileManager.default.copyItem(at: srcApp, to: stagedApp)
                    return true
                }.value

                if extracted {
                    state = .readyToRestart(stagedAppURL: stagedApp, workDir: workDir, info: info)
                    return
                }
            }

            // Fallback: save DMG to Downloads and open it
            let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dstURL = downloadsDir.appendingPathComponent("Antigrav-\(info.tagName).dmg")
            try? FileManager.default.removeItem(at: dstURL)
            try FileManager.default.moveItem(at: tmpURL, to: dstURL)

            state = .downloaded(dstURL, info)
            NSWorkspace.shared.open(dstURL)
        } catch {
            state = .failed("更新失败：\(error.localizedDescription)")
        }
    }

    func applyUpdateAndRestart(stagedAppURL: URL, workDir: URL) {
        let targetApp = Bundle.main.bundlePath
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        OLD_PID="$1"
        STAGED_APP="$2"
        TARGET_APP="$3"
        WORK_DIR="$4"
        while kill -0 "$OLD_PID" 2>/dev/null; do sleep 0.2; done
        rm -rf "$TARGET_APP"
        mv "$STAGED_APP" "$TARGET_APP"
        xattr -cr "$TARGET_APP" 2>/dev/null || true
        open "$TARGET_APP"
        rm -rf "$WORK_DIR"
        """

        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "_", "\(pid)", stagedAppURL.path, targetApp, workDir.path]
        do {
            try helper.run()
            NSApp.terminate(nil)
        } catch {
            state = .failed("重启更新失败：\(error.localizedDescription)")
        }
    }

    func openReleasesPage() {
        if let url = URL(string: "https://github.com/\(Self.repoOwner)/\(Self.repoName)/releases") {
            NSWorkspace.shared.open(url)
        }
    }

    static func normalizeVersion(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        let n = max(a.count, b.count)
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
