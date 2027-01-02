import AppKit
import Foundation
import IOKit.pwr_mgt

enum SelfTests {
    private static func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        guard value() else { throw NSError(domain: "StarDash.SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    static func run() throws {
        let old = CPUTicks(values: [100, 100, 100, 100])
        let new = CPUTicks(values: [120, 110, 160, 110])
        try check(new.usage(since: old) == 40, "CPU 忙闲计算错误")
        try check(old.usage(since: old) == nil, "CPU 无增量时不能显示假零值")
        let wrapOld = CPUTicks(values: [UInt32.max - 1, 10, 10, 10])
        let wrapNew = CPUTicks(values: [1, 11, 13, 11])
        try check(wrapNew.usage(since: wrapOld) == 62.5, "CPU 计数溢出处理错误")

        let previous: [UInt16: NetworkCounter] = [1: .init(received: 1000, sent: 2000)]
        let current: [UInt16: NetworkCounter] = [1: .init(received: 3000, sent: 3000)]
        let rate = NetworkRate.between(previous, current, seconds: 2)
        try check(rate?.download == 1000 && rate?.upload == 500, "网速方向或采样间隔错误")
        try check(NetworkRate.between(previous, current, seconds: 0) == nil, "零采样间隔应拒绝")
        let reset: [UInt16: NetworkCounter] = [1: .init(received: 1, sent: 1), 2: .init(received: 900000, sent: 900000)]
        let resetRate = NetworkRate.between(previous, reset, seconds: 1)
        try check(resetRate?.download == 0 && resetRate?.upload == 0, "接口重置或新增不应产生流量尖峰")
        try check(MetricText.countdown(-1) == "00:00:00", "倒计时不能为负")
        try check(MetricText.countdown(3661) == "01:01:01", "倒计时格式错误")
        try check(MetricText.rate(1_500_000) == "1.5 MB/s", "流量单位错误")
        try check(MetricText.rate(.nan) == "不可用", "无效数据不能显示为零")

        let sampler = MetricsSampler()
        let first = sampler.sample()
        try check(first.cpuPercent == nil && first.network == nil, "首次采样必须等待增量")
        // A short sampling interval may return unchanged counters on a busy host.
        var live = first
        for _ in 0..<5 where live.cpuPercent == nil {
            Thread.sleep(forTimeInterval: 0.2)
            live = sampler.sample()
        }
        try check(live.cpuPercent.map { (0...100).contains($0) } == true, "本机 CPU 采集失败")
        try check(live.memory.map { $0.used > 0 && $0.used <= $0.total } == true, "本机内存采集失败")
        try check(live.network.map { $0.download >= 0 && $0.upload >= 0 } == true, "本机网络采集失败")
        try check(live.battery.present != nil, "本机供电来源读取失败")
        let awake = KeepAwake()
        awake.start(seconds: -1)
        try check(!awake.isActive && awake.message != nil, "无效防休眠时间应拒绝")
        print("PASS: 16 项计算、异常边界及本机采集检查")
        try storageAndHistory(live)
        try commands()
        try cli()
        try updates()
        try menuShelf()
        try island()
        if Bundle.main.bundleURL.pathExtension == "app" {
            try check(NSImage(named: "AppIcon")?.isValid == true, "应用图标未打包")
            try check(NSImage(named: "StarDashTemplate")?.isValid == true && NSImage.starDashMark.isTemplate,
                      "菜单栏模板图标不可用")
            try check(Bundle.main.object(forInfoDictionaryKey: "NSAppleEventsUsageDescription") != nil,
                      "应用缺少终端自动化用途说明")
            print("PASS: 应用图标、菜单栏模板和自动化用途说明")
        }
    }

    private static func storageAndHistory(_ live: MetricsSnapshot) throws {
        try check(StorageReading(total: 0, available: 0) == nil &&
                  StorageReading(total: 1, available: 2) == nil &&
                  StorageReading(total: 1, available: -1) == nil, "拒绝容量异常的卷")
        let disk = StorageReading(total: 400, available: 100)
        try check(disk?.used == 300 && disk?.fraction == 0.75, "进度条应显示磁盘已用比例")
        try check(live.storage.map { $0.total > 0 && $0.available + $0.used == $0.total } == true, "启动磁盘采集失败")
        try check(MetricText.storage(1_000_000_000) == "1.0 GB" && MetricText.storage(2_500_000_000_000) == "2.50 TB",
                  "磁盘容量应以十进制显示")
        try check(MetricText.rate(17_200, compact: true) == "17 KB/s" && MetricText.rate(1.25e9) == "1.2 GB/s",
                  "速率单位或紧凑格式错误")
        var history = NetworkHistory()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let sample = NetworkRate(download: 1200, upload: 700)
        for i in 0...40 { history.record(sample, at: start.addingTimeInterval(Double(i * 2))) }
        try check(history.points.count == 31 && history.points.first?.date == start.addingTimeInterval(20),
                  "曲线应只包含最近 60 秒的采样")
        history.record(sample, at: start.addingTimeInterval(110))
        try check(history.points.count == 1, "休眠间隔不应跨段连线")
        history.record(nil, at: start.addingTimeInterval(112))
        try check(history.points.isEmpty, "采集失败不能绘制假零点")
        print("PASS: 启动磁盘、速率格式、网速时间窗口及采样中断")
    }

    private static func menuShelf() throws {
        let suite = "StarDash.MenuTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let target = "org.example.visible", other = "org.example.other"
        let protected: Set<String> = ["tech.stardream.StarDash", "com.apple.wifi", "COM.APPLE.WiFi", "unidentified"]
        let all = protected.union([target, other])
        let selection = protected.union([target, "org.example.stopped"])
        let plan = ShelfPlan(running: all, selected: selection, available: all)
        try check(plan.hidden == [target] && plan.allowed == protected.union([other]), "只收起已选择的第三方图标")
        let gone = ShelfPlan(running: all, selected: selection, available: [other])
        try check(gone.hidden.isEmpty && gone.allowed == all, "菜单消失时释放收纳")
        defaults.set(Array(selection), forKey: "shelfSelection")
        let shelf = MenuShelf(defaults: defaults)
        try check(shelf.selected == [target, "org.example.stopped"], "忽略系统图标与星盘自身")
        shelf.setHiding(false)
        shelf.toggle(target)
        let reloaded = MenuShelf(defaults: defaults)
        try check(!reloaded.hideOriginals && reloaded.selected == ["org.example.stopped"], "保存选择与只显示入口偏好")
        reloaded.restoreAll()
        try check(MenuShelf(defaults: defaults).selected.isEmpty, "全部恢复后不再收纳")
        print("PASS: 菜单栏图标归属、应用退出、只显示入口、选择持久化与全部恢复")
    }

    private static func updates() throws {
        let suite = "StarDash.UpdateTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var checks = 0
        let lifecycle = AppLifecycle(defaults: defaults) {
            checks += 1
            switch checks {
            case 1:
                return try await UpdateChecker.latest { request in
                    let api = request.url?.host == "api.github.com"
                    let page = URL(string: "https://github.com/StarDreamTech/StarDash/releases/tag/v99.0.0")!
                    return (Data(), HTTPURLResponse(url: api ? request.url! : page,
                                                    statusCode: api ? 403 : 200, httpVersion: nil, headerFields: nil)!)
                }
            case 2: throw URLError(.notConnectedToInternet)
            default: return PublishedRelease(tag_name: AppLifecycle.version, draft: false, prerelease: false)
            }
        }
        defer { lifecycle.stopUpdateChecks() }
        func waitFor(_ state: String, minimumChecks: Int = 0) throws {
            let limit = Date().addingTimeInterval(3)
            while (lifecycle.updateState != state || checks < minimumChecks) && Date() < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            try check(lifecycle.updateState == state && checks >= minimumChecks, "更新检查未进入 \(state)")
        }
        lifecycle.startAutomaticChecks()
        lifecycle.startAutomaticChecks()
        try check(!lifecycle.busy && lifecycle.message == nil, "后台检查应保持静默，允许退出")
        try waitFor("available")
        try check(checks == 1 && lifecycle.availableVersion == "v99.0.0", "限流时应从官方发布页识别新版")
        try check(abs((lifecycle.nextCheck?.timeIntervalSinceNow ?? 0) - 86400) < 5, "下次自动检查应为一天后")
        var restarts = 0
        func complete(_ result: Result<String, Error>) {
            lifecycle.stopUpdateChecks()
            lifecycle.finishUpdate(result, running: AppLifecycle.version) { restarts += 1 }
        }
        complete(.success(AppLifecycle.version))
        try check(restarts == 0 && lifecycle.updateState == "failed" && lifecycle.availableVersion == "v99.0.0",
                  "Homebrew 落后于已知发布版时应保留更新提示，不能误报最新或重启")
        try check(abs((lifecycle.nextCheck?.timeIntervalSinceNow ?? 0) - 3600) < 5, "发布未同步应安排重试")
        lifecycle.scheduleCheck(after: 0.05)
        try waitFor("failed", minimumChecks: 2)
        try check(lifecycle.availableVersion != nil && lifecycle.message == nil, "断网应静默保留已发现的新版")
        try check(abs((lifecycle.nextCheck?.timeIntervalSinceNow ?? 0) - 3600) < 5, "断网应在一小时后重试")
        lifecycle.setAutomaticChecks(false)
        try check(!AppLifecycle(defaults: defaults).automaticChecks && lifecycle.nextCheck == nil, "关闭应持久化并取消定时器")
        try lifecycle.checkForUpdates()
        try waitFor("current")
        try check(lifecycle.availableVersion == nil && lifecycle.message != nil && lifecycle.nextCheck == nil,
                  "关闭自动检查时仍应允许手动检查")
        complete(.success(AppLifecycle.version))
        try check(restarts == 0 && lifecycle.updateState == "current" && lifecycle.nextCheck == nil,
                  "同版本不能重启或重新启用已关闭的自动检查")
        lifecycle.setAutomaticChecks(true)
        try lifecycle.checkForUpdates()
        try waitFor("current")
        try check(checks == 4 && lifecycle.nextCheck != nil, "同时触发的检查应合并并恢复计划")
        complete(.success("v" + AppLifecycle.version))
        try check(restarts == 0 && lifecycle.updateState == "current" && !lifecycle.busy &&
                  lifecycle.message?.contains("无需重启") == true, "同版本应保持运行并提示无需重启")
        try check(abs((lifecycle.nextCheck?.timeIntervalSinceNow ?? 0) - 86400) < 5, "同版本应恢复每日检查")
        for result in [Result<String, Error>.success("0.0.0"), .success("invalid"), .failure(dashError("brew failed"))] {
            complete(result)
            try check(restarts == 0 && lifecycle.updateState == "failed", "降级、无效版本或升级失败时不能重启")
        }
        complete(.success("99.0.0"))
        try check(restarts == 1, "安装更高版本应恰好重启一次")
        print("PASS: Homebrew 同版本保持运行、发布未同步、降级和失败不重启、升版重启一次")
        lifecycle.stopUpdateChecks()
        try check(lifecycle.nextCheck == nil, "退出后不能继续调度检查")
        print("PASS: 启动与定时检查、限流回退、静默重试、手动检查合并、开关持久化和停止")
    }

    private static func island() throws {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 54, width: 1512, height: 895)
        let notch = CGRect(x: 663.5, y: 950, width: 185, height: 32)
        let frames = IslandLayout.frames(screen: screen, visible: visible, notch: notch,
                                         content: CGSize(width: 372, height: 600))
        try check(frames.collapsed.height >= 42, "收起时需容纳两行状态")
        try check(frames.collapsed.width == 185 && abs(frames.collapsed.midX - 756) < 0.1, "收起时应贴住刘海宽度并居中")
        try check(frames.collapsed.maxY == notch.minY, "收起时顶部应接到刘海下沿")
        try check(frames.collapsed.minY < notch.minY, "收起时要在刘海下方露出一截")
        try check(frames.collapsed.maxX <= notch.maxX + 0.1, "收起时不能盖住刘海两侧的菜单栏")
        try check(frames.hitCollapsed.contains(CGPoint(x: 756, y: 966)), "指针在刘海中间应算进入")
        try check(!frames.hitCollapsed.contains(CGPoint(x: 200, y: 970)), "菜单栏两端不算灵动岛")
        try check(frames.expanded.maxY == notch.minY && frames.expanded.width == 372, "展开应从刘海向下长出")
        try check(frames.hitExpanded.contains(CGPoint(x: 756, y: frames.expanded.midY)), "展开后面板中间仍算在里面")
        try check(frames.hitExpanded.contains(CGPoint(x: 756, y: 966)), "展开后刘海位置仍算在里面")

        let plain = IslandLayout.frames(screen: screen, visible: visible, notch: nil,
                                        content: CGSize(width: 372, height: 400))
        try check(plain.collapsed.maxY <= visible.maxY && plain.expanded.maxY <= visible.maxY, "没有刘海时应收在菜单栏下面")

        let short = IslandLayout.frames(screen: screen, visible: visible, notch: notch,
                                        content: CGSize(width: 372, height: 1250))
        try check(short.expanded.minY >= visible.minY + 8, "过高面板应留在可见区内滚动")

        var pointer = IslandPointer()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        try check(pointer.update(inside: false, now: start, holdOpen: true) == .none && !pointer.expanded,
                  "悬浮窗打开菜单时不能自动展开灵动岛")
        try check(pointer.update(inside: true, now: start, holdOpen: false) == .none, "刚碰到不应立刻展开")
        try check(pointer.update(inside: true, now: start.addingTimeInterval(0.09), holdOpen: false) == .expand, "停在上面应展开")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(0.1), holdOpen: false) == .none, "刚离开不应立刻收起")
        try check(pointer.update(inside: true, now: start.addingTimeInterval(0.2), holdOpen: false) == .none, "离开途中又回来应保持展开")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(0.3), holdOpen: false) == .none, "再次离开开始计时")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(0.63), holdOpen: false) == .collapse, "离开一会儿应收起")
        var click = IslandPointer()
        try check(click.reveal(now: start) == .expand && !click.pinned, "普通点击只能临时展开")
        try check(click.update(inside: false, now: start.addingTimeInterval(0.6), holdOpen: false) == .none,
                  "从菜单栏移入时应留出时间")
        _ = click.update(inside: true, now: start.addingTimeInterval(0.7), holdOpen: false)
        _ = click.update(inside: false, now: start.addingTimeInterval(0.75), holdOpen: false)
        try check(click.update(inside: false, now: start.addingTimeInterval(1.1), holdOpen: false) == .collapse,
                  "移入后离开应立即按正常延迟收起")
        _ = click.reveal(now: start)
        _ = click.update(inside: false, now: start.addingTimeInterval(1.3), holdOpen: false)
        try check(click.update(inside: false, now: start.addingTimeInterval(1.7), holdOpen: false) == .collapse,
                  "点击后未移入也应收起")
        _ = click.setPinned(true)
        try check(click.dismiss() == .collapse && !click.pinned && !click.expanded, "再次点击应取消固定并收起")
        _ = click.update(inside: true, now: start, holdOpen: false)
        try check(click.update(inside: true, now: start.addingTimeInterval(1), holdOpen: false) == .none
                  && !click.expanded, "主动收起时不应立即重新展开")
        _ = click.update(inside: false, now: start.addingTimeInterval(1.1), holdOpen: false)
        _ = click.update(inside: true, now: start.addingTimeInterval(1.2), holdOpen: false)
        try check(click.update(inside: true, now: start.addingTimeInterval(1.3), holdOpen: false) == .expand,
                  "再次悬停应展开")
        try check(pointer.setPinned(true) == .expand, "点图钉应固定展开")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(2), holdOpen: false) == .none && pointer.expanded,
                  "固定后指针离开也保持展开")
        _ = pointer.setPinned(false)
        try check(pointer.update(inside: false, now: start.addingTimeInterval(2.1), holdOpen: true) == .none && pointer.expanded,
                  "菜单打开时不能收起")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(2.2), holdOpen: false) == .none, "菜单关掉后才开始计时")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(2.53), holdOpen: false) == .collapse, "菜单关闭并且指针在外面应能收起")

        _ = pointer.setPinned(true)
        try check(pointer.update(inside: true, now: start, holdOpen: true, editingCommand: true) == .collapse,
                  "打开命令编辑器应立即收起固定的灵动岛")
        try check(pointer.update(inside: true, now: start.addingTimeInterval(3), holdOpen: true, editingCommand: true) == .none
                  && !pointer.expanded && pointer.pinned, "编辑期间悬停或菜单跟踪不能抢回面板")
        try check(pointer.update(inside: false, now: start.addingTimeInterval(4), holdOpen: false) == .expand,
                  "退出命令编辑器应恢复固定")
        _ = pointer.setPinned(false)
        try check(pointer.update(inside: true, now: start.addingTimeInterval(5), holdOpen: false, editingCommand: true) == .collapse,
                  "悬停展开后添加命令也应收起")
        try check(pointer.update(inside: true, now: start.addingTimeInterval(6), holdOpen: false) == .none &&
                  pointer.update(inside: true, now: start.addingTimeInterval(6.1), holdOpen: false) == .expand,
                  "结束编辑后应正常恢复悬停计时")

        if let live = NSScreen.screens.first(where: { IslandLayout.notch(on: $0) != nil }),
           let liveNotch = IslandLayout.notch(on: live) {
            try check(abs(liveNotch.midX - live.frame.midX) < 2 && liveNotch.minY >= live.visibleFrame.maxY - 2,
                      "本机刘海应在内置屏顶部正中")
        }
        print("PASS: 灵动岛位置、临时展开与自动收起、图钉和编辑期间避让")
    }

    private static func cli() throws {
        let id = UUID().uuidString
        let valid = DashTheme.allCases.map { ["settings", "set", "theme", $0.rawValue] } + [["settings", "set", "showStorage", "false"], ["status"], ["show", "floating"], ["settings", "set", "compact", "true"],
                     ["awake", "start", "--minutes", "1440"], ["startup", "enable"], ["update", "install"],
                     ["commands", "add", "--name", "--json", "--command", "printf '%s' '$HOME'\npwd"],
                     ["commands", "edit", id, "--command", "pwd"], ["commands", "run", id], ["commands", "remove", id]]
        for arguments in valid { try DashCLI.validate(arguments) }
        let invalid = [[], ["settings", "set", "theme", "true"], ["status", "extra"], ["settings", "set", "minutes", "true"],
                       ["settings", "set", "compact", "yes"], ["awake", "start", "--minutes", "0"],
                       ["awake", "start", "--minutes", "1441"], ["awake", "start", "--minutes", "nan"],
                       ["commands", "run", "not-a-uuid"], ["commands", "edit", id],
                       ["commands", "add", "--name", "test"],
                       ["commands", "add", "--name", "test", "--name", "again", "--command", "pwd"],
                       ["commands", "add", "--name", "test", "--command", "pwd", "--typo", "x"]]
        for arguments in invalid {
            var rejected = false
            do { try DashCLI.validate(arguments) } catch { rejected = true }
            try check(rejected, "CLI 应拒绝无效参数：\(arguments)")
        }
        let options = try DashCLI.options(["--command", "printf '%s' '$HOME'\npwd"], allowed: ["--command"])
        try check(options["--command"] == "printf '%s' '$HOME'\npwd", "CLI 不能更改命令内容")
        try check(ReleaseVersion("v0.10.0")! > ReleaseVersion("0.3.0")!, "版本必须按数字比较")
        try check(ReleaseVersion("0.3.0") == ReleaseVersion("v0.3.0"), "v 前缀处理错误")
        for invalid in ["1", "1.2", "1.2.3.4", "-1.0.0", "1.0.0-beta", "1.0.0;pwd", "1..0", "１.0.0"] {
            try check(ReleaseVersion(invalid) == nil, "必须拒绝无效发布版本：\(invalid)")
        }
        let current = PublishedRelease(tag_name: "v0.3.0", draft: false, prerelease: false)
        let newer = PublishedRelease(tag_name: "v0.4.0", draft: false, prerelease: false)
        let same = try current.newer(than: "0.3.0")
        let upgrade = try newer.newer(than: "0.3.0")
        try check(!same && upgrade, "相同版本与升级判断错误")
        let installed = ControlJSON.data(["casks": [["token": "stardash", "tap": "stardreamtech/tap", "installed": "0.3.0"]]])
        let installedVersion = try HomebrewUpdate.installedVersion(installed)
        try check(installedVersion == "0.3.0", "未识别官方 Cask")
        for bad in [["casks": []], ["casks": [["token": "stardash", "tap": "other/tap", "installed": "0.3.0"]]],
                    ["casks": [["token": "stardash", "tap": "stardreamtech/tap", "installed": NSNull()]]]] as [[String: Any]] {
            var rejected = false
            do { _ = try HomebrewUpdate.installedVersion(ControlJSON.data(bad)) } catch { rejected = true }
            try check(rejected, "未安装或非官方 Cask 必须拒绝")
        }
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            let printTool = URL(fileURLWithPath: "/usr/bin/printf")
            let data = try? HomebrewUpdate.run(printTool, ["%s", "stardash"])
            if data == Data("stardash".utf8) { finished.signal() }
        }
        try check(finished.wait(timeout: .now() + 5) == .success, "更新查询子进程未返回完整输出或未读到 EOF")
        let failed = try? HomebrewUpdate.run(URL(fileURLWithPath: "/usr/bin/false"), [], log: .nullDevice)
        try check(failed == nil, "更新子进程退出失败时应报告错误")
        print("PASS: CLI 参数、版本比较、官方 Homebrew 安装校验、查询输出完成及子进程失败处理")
    }

    private static func commands() throws {
        let suite = "StarDash.SelfTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(defaults: defaults)
        try check(model.theme == .system && model.theme.appearance == nil, "默认应跟随系统")
        model.theme = .dark
        try check(AppModel(defaults: defaults).theme == .dark, "外观选择应持久化")
        defaults.set("obsolete", forKey: "theme")
        try check(AppModel(defaults: defaults).theme == .system, "未知外观应回退到跟随系统")
        try check(model.showStorage, "存储应默认显示")
        model.showStorage = false
        try check(!AppModel(defaults: defaults).showStorage, "存储开关应保存")
        let command = try CommandShortcut(name: "  中文命令  ", command: "printf '%s\\n' \"it's fine\"\npwd", icon: "unknown")
        try check(command.name == "中文命令" && command.icon == "terminal.fill", "名称清理或图标回退错误")
        try check((try? CommandShortcut(name: " ", command: "pwd")) == nil, "空名称必须拒绝")
        try check((try? CommandShortcut(name: "测试", command: "\n ")) == nil, "空命令必须拒绝")
        try check((try? CommandShortcut(name: "测试", command: "pwd\0")) == nil, "空字符必须拒绝")
        try model.saveCommand(command)
        try check(AppModel(defaults: defaults).commands == [command], "命令重启恢复错误")
        let edited = try CommandShortcut(id: command.id, name: "已编辑", command: "pwd")
        try model.saveCommand(edited)
        try check(model.commands == [edited], "编辑不能新增重复项")
        try model.deleteCommand(edited)
        try check(AppModel(defaults: defaults).commands.isEmpty, "删除命令未保存")
        let corrupt = Data("not-json".utf8)
        defaults.set(corrupt, forKey: "commands")
        let damaged = AppModel(defaults: defaults)
        try check(damaged.commandMessage != nil, "损坏的命令数据必须提示")
        var rejected = false
        do { try damaged.saveCommand(command) } catch { rejected = true }
        try check(rejected && defaults.data(forKey: "commands") == corrupt && damaged.commands.isEmpty,
                  "保存失败必须保留原始数据及内存状态")

        let raw = #"printf '%s\n' "it's fine" '中文 空格' '$HOME $(exit 9) `exit 8`' | cat"# + "\ncd ~/项目 && pwd"
        let event = TerminalCommand.commandEvent(raw, pid: getpid())
        try check(event.eventClass == kAECoreSuite && event.eventID == kAEDoScript, "应由终端直接执行命令")
        try check(event.numberOfItems == 1 && event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue == raw,
                  "应原样发送唯一的命令参数，不指定已有窗口、不插入脚本或退出指令")
        try check(TerminalCommand.failureMessage(Int(errAEEventNotPermitted)).contains("自动化"), "拒绝时应说明如何授权")
        try check(TerminalCommand.failureMessage(Int(errAETimeout)).contains("重复执行"), "超时后应避免重复执行")
        print("PASS: 命令增改删、恢复与损坏数据保护、终端新窗口、原文传递及权限提示")
    }

    static func power() throws {
        let awake = KeepAwake()
        defer { awake.stop() }
        awake.start(seconds: 2)
        try check(awake.isActive, awake.message ?? "创建防休眠断言失败")
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let active = try systemAssertionIsListed()
        try check(active, "系统防休眠状态未开启")
        Thread.sleep(forTimeInterval: 3.2)
        // CopyProperties retains the creation level after timeout; check powerd's effective state instead.
        let stillActive = try systemAssertionIsListed()
        try check(!stillActive, "主线程暂停时，系统未按时结束防休眠")
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        try check(!awake.isActive && awake.deadline == nil, "防休眠到期未清理")
        awake.start(seconds: 10)
        try check(awake.isActive, "第二次创建断言失败")
        awake.stop()
        try check(!awake.isActive && awake.remaining == 0, "手动结束未清理")
        let afterStop = try systemAssertionIsListed()
        try check(!afterStop, "手动结束后系统仍持有防休眠断言")
        awake.stop()
        try check(!awake.isActive, "重复结束应保持关闭")
        print("PASS: 防休眠创建、主线程暂停时系统超时、到期清理、手动结束与重复清理")
    }

    private static func systemAssertionIsListed() throws -> Bool {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "assertions"]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        try check(process.terminationStatus == 0, "无法读取系统电源断言")
        return String(decoding: data, as: UTF8.self).contains("pid \(ProcessInfo.processInfo.processIdentifier)(")
    }
}
