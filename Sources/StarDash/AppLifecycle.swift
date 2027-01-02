import AppKit
import Combine
import ServiceManagement

func dashError(_ message: String) -> NSError {
    NSError(domain: "StarDash", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

struct ReleaseVersion: Comparable, Equatable {
    let parts: [Int]

    init?(_ text: String) {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let components = value.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3,
              components.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && $0.isNumber }) }),
              components.compactMap({ Int($0) }).count == 3 else { return nil }
        parts = components.compactMap { Int($0) }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}

struct PublishedRelease: Decodable {
    let tag_name: String
    let draft: Bool
    let prerelease: Bool

    func newer(than current: String) throws -> Bool {
        guard !draft, !prerelease, let latest = ReleaseVersion(tag_name), let installed = ReleaseVersion(current) else {
            throw dashError("发布版本号无效，未执行更新。")
        }
        return latest > installed
    }
}

enum HomebrewUpdate {
    static let cask = "stardreamtech/tap/stardash"
    static var executable: URL? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }.map { URL(fileURLWithPath: $0) }
    }

    static func run(_ executable: URL, _ arguments: [String], log: FileHandle? = nil) throws -> Data {
        let process = Process()
        let output = log == nil ? Pipe() : nil
        process.executableURL = executable
        process.arguments = arguments
        // Passing the Pipe lets Process close the parent's write end when it launches.
        // A retained write handle would keep the reader waiting for EOF after brew exits.
        if let output { process.standardOutput = output }
        else { process.standardOutput = log }
        process.standardError = log ?? FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        process.environment = environment
        try process.run()
        let data = output?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw dashError("Homebrew 执行失败（\(process.terminationStatus)），当前星盘继续运行。请查看更新日志。")
        }
        return data
    }

    static func installedVersion(_ data: Data) throws -> String {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let casks = object["casks"] as? [[String: Any]], casks.count == 1,
              casks[0]["token"] as? String == "stardash",
              casks[0]["tap"] as? String == "stardreamtech/tap",
              let installed = casks[0]["installed"] as? String, !installed.isEmpty else {
            throw dashError("请先通过 Homebrew 安装 stardreamtech/tap/stardash，再使用此更新功能。")
        }
        return installed
    }
}

final class AppLifecycle: ObservableObject {
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.1" }
    @Published private(set) var loginStatus = "disabled"
    @Published private(set) var updateState = "idle"
    @Published private(set) var latestVersion: String?
    @Published private(set) var message: String?
    @Published private(set) var automaticChecks: Bool
    @Published private(set) var availableVersion: String?
    private(set) var lastCheck: Date?
    private(set) var checkError: String?
    private var updateTimer: Timer?
    private var checkTask: Task<Void, Never>?
    private var manualCheck = false
    private let defaults: UserDefaults
    private let lookup: () async throws -> PublishedRelease?

    var nextCheck: Date? { updateTimer?.fireDate }
    var busy: Bool { updateState == "installing" || updateState == "restarting" }

    var updateStatus: [String: Any] {
        let dateFormat = ISO8601DateFormatter()
        return ["state": updateState, "latest_version": latestVersion as Any? ?? NSNull(),
                "automatic": automaticChecks,
                "last_check": lastCheck.map(dateFormat.string(from:)) as Any? ?? NSNull(),
                "next_check": nextCheck.map(dateFormat.string(from:)) as Any? ?? NSNull(),
                "message": (updateState == "failed" ? checkError ?? message : message) as Any? ?? NSNull(),
                "log_path": logURL.path]
    }

    var logURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/StarDash/update.log")
    }

    init(defaults: UserDefaults = .standard,
         lookup: @escaping () async throws -> PublishedRelease? = { try await UpdateChecker.latest() }) {
        self.defaults = defaults
        self.lookup = lookup
        automaticChecks = defaults.object(forKey: "automaticUpdateChecks") as? Bool ?? true
        refreshLoginStatus()
    }

    func refreshLoginStatus() {
        switch SMAppService.mainApp.status {
        case .enabled: loginStatus = "enabled"
        case .requiresApproval: loginStatus = "requires_approval"
        case .notRegistered: loginStatus = "disabled"
        case .notFound: loginStatus = "unavailable"
        @unknown default: loginStatus = "unknown"
        }
    }

    func setStartAtLogin(_ enabled: Bool) throws {
        guard Bundle.main.bundleURL.pathExtension == "app" else { throw dashError("请从 StarDash.app 设置开机自启动。") }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLoginStatus()
            message = loginStatus == "requires_approval" ? "请在系统设置 → 通用 → 登录项中允许星盘。" : nil
        } catch {
            refreshLoginStatus()
            throw dashError("无法修改开机自启：\(error.localizedDescription)")
        }
    }

    func showError(_ error: Error) { message = error.localizedDescription }

    func setAutomaticChecks(_ enabled: Bool) {
        guard enabled != automaticChecks else { return }
        automaticChecks = enabled
        defaults.set(enabled, forKey: "automaticUpdateChecks")
        if enabled {
            startAutomaticChecks()
        } else {
            updateTimer?.invalidate()
            updateTimer = nil
            if !manualCheck { cancelCheck() }
        }
    }

    func startAutomaticChecks() {
        guard automaticChecks, !busy, checkTask == nil else { return }
        beginCheck(manual: false)
    }

    func scheduleCheck(after delay: TimeInterval) {
        updateTimer?.invalidate()
        guard automaticChecks else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.startAutomaticChecks()
        }
        timer.tolerance = min(delay * 0.05, 300)
        updateTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stopUpdateChecks() {
        updateTimer?.invalidate()
        updateTimer = nil
        cancelCheck()
    }

    private func cancelCheck() {
        checkTask?.cancel()
        checkTask = nil
        if updateState == "checking" {
            updateState = availableVersion != nil ? "available" : "idle"
            if manualCheck { message = nil }
        }
    }

    func checkForUpdates() throws {
        guard !busy else { throw dashError("正在安装更新，请稍后再试。") }
        beginCheck(manual: true)
    }

    private func beginCheck(manual: Bool) {
        // A manual request during a background check shares its result.
        if manual {
            manualCheck = true
            message = "正在检查更新…"
        } else if manualCheck && (updateState == "current" || updateState == "unpublished" || message == checkError) {
            message = nil
        }
        guard checkTask == nil else { return }
        updateTimer?.invalidate()
        updateTimer = nil
        manualCheck = manual
        checkError = nil
        updateState = "checking"
        checkTask = Task { @MainActor [weak self, lookup] in
            let result: Result<PublishedRelease?, Error>
            do { result = .success(try await lookup()) }
            catch { result = .failure(error) }
            guard !Task.isCancelled, let self else { return }
            self.checkTask = nil
            self.lastCheck = Date()
            do {
                let release = try result.get()
                let newer = try release?.newer(than: Self.version) ?? false
                self.latestVersion = release?.tag_name
                self.availableVersion = newer ? self.latestVersion : nil
                self.updateState = release == nil ? "unpublished" : (newer ? "available" : "current")
                if self.manualCheck {
                    self.message = release == nil ? "尚未发布正式版本。" : (newer ? nil : "当前已是最新版本。")
                }
                self.scheduleCheck(after: UpdateChecker.daily)
            } catch {
                self.updateState = "failed"
                self.checkError = error.localizedDescription
                if self.manualCheck { self.showError(error) }
                self.scheduleCheck(after: UpdateChecker.retry)
            }
        }
    }

    func installUpdate() throws {
        guard !busy else { throw dashError("正在检查或安装更新，请稍后再试。") }
        guard let brew = HomebrewUpdate.executable else { throw dashError("未找到 Homebrew；请先安装 Homebrew 和星盘的 Cask。") }
        let app = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let allowed = [URL(fileURLWithPath: "/Applications/StarDash.app"),
                       FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/StarDash.app")]
        guard allowed.contains(app) else { throw dashError("请从 Homebrew 安装的 Applications/StarDash.app 执行更新。") }
        let manager = FileManager.default
        try manager.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try Data().write(to: logURL, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: logURL.path)
        let log = try FileHandle(forWritingTo: logURL)
        let originalVersion = Self.version
        stopUpdateChecks()
        checkError = nil
        updateState = "installing"
        message = "正在通过 Homebrew 更新，仅在安装新版后重启…"
        DispatchQueue.global(qos: .utility).async { [weak self] in
            defer { try? log.close() }
            let result = Result {
                _ = try HomebrewUpdate.installedVersion(HomebrewUpdate.run(brew, ["info", "--json=v2", "--cask", HomebrewUpdate.cask]))
                _ = try HomebrewUpdate.run(brew, ["update"], log: log)
                _ = try HomebrewUpdate.run(brew, ["upgrade", "--cask", HomebrewUpdate.cask], log: log)
                let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String: Any]
                guard plist?["CFBundleIdentifier"] as? String == "tech.stardream.StarDash",
                      let installed = plist?["CFBundleShortVersionString"] as? String else {
                    throw dashError("升级后应用校验失败，未重启当前进程。")
                }
                return installed
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.finishUpdate(result, running: originalVersion, restart: self.restart)
            }
        }
    }

    func finishUpdate(_ result: Result<String, Error>, running: String, restart: () throws -> Void) {
        manualCheck = true
        updateState = "idle"
        do {
            let installed = try result.get()
            guard let local = ReleaseVersion(installed), let current = ReleaseVersion(running), local >= current else {
                throw dashError("升级后应用校验失败，未重启当前进程。")
            }
            if let latest = latestVersion, let published = ReleaseVersion(latest), local < published {
                throw dashError("Homebrew 尚未同步 \(latest)，当前应用保持运行。")
            }
            // brew upgrade also exits successfully when the cask is already current.
            guard local > current else {
                updateState = "current"
                message = "当前已是最新版本，无需重启。"
                scheduleCheck(after: UpdateChecker.daily)
                return
            }
            try restart()
        } catch {
            updateState = "failed"
            checkError = error.localizedDescription
            scheduleCheck(after: UpdateChecker.retry)
            showError(error)
        }
    }

    func restart() throws {
        guard !busy else { throw dashError("正在更新，请等待更新完成再重启。") }
        let app = Bundle.main.bundleURL
        guard app.pathExtension == "app", FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/StarDash").path) else {
            throw dashError("请从 StarDash.app 重启应用。")
        }
        // The helper waits for the old process to exit before opening the same app bundle.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", "-c", "for i in {1..100}; do /bin/kill -0 \"$1\" 2>/dev/null || exec /usr/bin/open -g -n \"$2\" --args --background; /bin/sleep 0.1; done; exit 1", "stardash-restart", String(ProcessInfo.processInfo.processIdentifier), app.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        stopUpdateChecks()
        updateState = "restarting"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }
}
