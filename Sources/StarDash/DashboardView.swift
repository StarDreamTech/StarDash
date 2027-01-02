import SwiftUI
import ServiceManagement

extension NSImage {
    static let starDashMark: NSImage = {
        let image = NSImage(named: "StarDashTemplate") ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)!
        image.isTemplate = true
        image.accessibilityDescription = "星盘"
        return image
    }()
}

private struct IslandPinButton: View {
    @ObservedObject var island: IslandModel
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: island.pinned ? "pin.fill" : "pin")
                .foregroundStyle(island.pinned ? DashColor.accent : DashColor.muted)
                .frame(width: 18, height: 20)
        }
        .help(island.pinned ? "取消固定，移开鼠标自动收起" : "固定灵动岛")
        .accessibilityLabel(island.pinned ? "取消固定灵动岛" : "固定灵动岛")
    }
}

struct DashboardView: View {
    @ObservedObject var model: AppModel
    let floating: Bool
    let switchMode: () -> Void
    let resize: () -> Void
    let setPinned: () -> Void
    let quit: () -> Void
    let editCommand: (CommandShortcut?) -> Void
    var manageShelf: () -> Void = {}
    var island: IslandModel?
    static let width: CGFloat = 372

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 7) {
                Image(nsImage: NSImage(named: "AppIcon") ?? .starDashMark)
                    .resizable().frame(width: 33, height: 33).accessibilityHidden(true)
                Text("星盘").font(.system(size: 16, weight: .semibold))
                UpdateNotice(lifecycle: model.lifecycle)
                Spacer(minLength: 3)
                if model.showBattery, model.snapshot.battery.present != false {
                    BatteryStatus(reading: model.snapshot.battery)
                }
                if let island {
                    IslandPinButton(island: island, toggle: setPinned)
                } else if floating {
                    Button { model.pinned.toggle(); setPinned() } label: {
                        Image(systemName: model.pinned ? "pin.fill" : "pin")
                    }
                    .help(model.pinned ? "取消置顶" : "置顶悬浮窗口")
                    .accessibilityLabel(model.pinned ? "取消置顶" : "置顶悬浮窗口")
                }
                if island == nil {
                    Button(action: switchMode) {
                        Image(systemName: floating ? "menubar.rectangle" : "rectangle.on.rectangle")
                    }
                    .help(floating ? "回到菜单栏面板" : "切换为悬浮窗口")
                    .accessibilityLabel(floating ? "回到菜单栏面板" : "切换为悬浮窗口")
                }
            }
            .buttonStyle(.borderless)

            ShelfStrip(shelf: model.shelf, manage: manageShelf, resize: resize)
            DashboardMetrics(model: model)
            AwakeView(awake: model.awake, minutes: $model.minutes, compact: model.compact)
            CommandShortcutsView(model: model, edit: editCommand)
            Divider()
            HStack(spacing: 10) {
                ThemeSwitcher(selection: $model.theme)
                Spacer(minLength: 2)
                Menu {
                    Toggle("CPU", isOn: $model.showCPU)
                    Toggle("内存", isOn: $model.showMemory)
                    Toggle("存储空间", isOn: $model.showStorage)
                    Toggle("网速", isOn: $model.showNetwork)
                    Toggle("电池", isOn: $model.showBattery)
                } label: { Label("显示", systemImage: "slider.horizontal.3") }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("显示项目")
                Button { model.compact.toggle() } label: {
                    Label(model.compact ? "展开" : "精简", systemImage: model.compact ? "chevron.down" : "chevron.up")
                }
                .accessibilityLabel(model.compact ? "展开面板" : "精简面板")
                Menu {
                    Button("管理菜单栏收纳…", action: manageShelf)
                    Divider()
                    LifecycleMenu(lifecycle: model.lifecycle, quit: quit)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("更多")
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).buttonStyle(.plain)
            LifecycleMessage(lifecycle: model.lifecycle)
        }
        .padding(16)
        .frame(width: Self.width)
        .fixedSize(horizontal: true, vertical: true)
        .foregroundStyle(DashColor.ink)
        .background(DashColor.paper)
        .onChange(of: model.compact) { _ in resize() }
        .onChange(of: model.showCPU) { _ in resize() }
        .onChange(of: model.showMemory) { _ in resize() }
        .onChange(of: model.showStorage) { _ in resize() }
        .onChange(of: model.showNetwork) { _ in resize() }
        .onChange(of: model.showBattery) { _ in resize() }
        .onChange(of: model.snapshot.battery.present) { _ in resize() }
        .onReceive(model.awake.$message) { _ in resize() }
        .onReceive(model.awake.$deadline) { _ in resize() }
        .onChange(of: model.commands.count) { _ in resize() }
        .onChange(of: model.commandMessage) { _ in resize() }
        .onReceive(model.lifecycle.$message) { _ in resize() }
    }

}

private struct UpdateNotice: View {
    @ObservedObject var lifecycle: AppLifecycle

    var body: some View {
        if let version = lifecycle.availableVersion {
            Button {
                do { try lifecycle.installUpdate() } catch { lifecycle.showError(error) }
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(.red).frame(width: 6, height: 6)
                    Text("更新到 \(version)").font(.caption.weight(.medium))
                }
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color.indigo.opacity(0.1), in: Capsule())
            }
            .help("安装新版本后，星盘会重启并结束当前防休眠任务")
            .disabled(lifecycle.busy)
        }
    }
}

private struct LifecycleMenu: View {
    @ObservedObject var lifecycle: AppLifecycle
    let quit: () -> Void

    var body: some View {
        Toggle("开机自启动", isOn: Binding(get: { lifecycle.loginStatus == "enabled" || lifecycle.loginStatus == "requires_approval" }, set: { enabled in
            do { try lifecycle.setStartAtLogin(enabled) } catch { lifecycle.showError(error) }
        }))
        if lifecycle.loginStatus == "requires_approval" {
            Button("在系统设置中允许自启动") { SMAppService.openSystemSettingsLoginItems() }
        }
        Divider()
        Toggle("自动检查更新", isOn: Binding(get: { lifecycle.automaticChecks },
                                           set: { lifecycle.setAutomaticChecks($0) }))
        Button("检查更新") {
            do { try lifecycle.checkForUpdates() } catch { lifecycle.showError(error) }
        }.disabled(lifecycle.busy)
        Button("通过 Homebrew 更新") {
            do { try lifecycle.installUpdate() } catch { lifecycle.showError(error) }
        }.disabled(lifecycle.busy)
        Button("重启星盘") {
            do { try lifecycle.restart() } catch { lifecycle.showError(error) }
        }.disabled(lifecycle.busy)
        Divider()
        Button("退出星盘", action: quit).disabled(lifecycle.busy)
    }
}

private struct LifecycleMessage: View {
    @ObservedObject var lifecycle: AppLifecycle

    var body: some View {
        if let message = lifecycle.message {
            Text(message).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AwakeView: View {
    @ObservedObject var awake: KeepAwake
    @Binding var minutes: Int
    let compact: Bool

    var body: some View {
        if !compact || awake.isActive || awake.message != nil {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    Image(systemName: awake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: 16)).foregroundStyle(awake.isActive ? MetricPalette.disk : MetricPalette.cpu)
                    Text("定时防休眠").fontWeight(.medium)
                    Spacer()
                    if awake.isActive {
                        Text(MetricText.countdown(awake.remaining))
                            .monospacedDigit().accessibilityLabel("剩余 \(MetricText.countdown(awake.remaining))")
                    } else {
                        Menu {
                            Picker("时长", selection: $minutes) {
                                Text("15 分钟").tag(15)
                                Text("30 分钟").tag(30)
                                Text("1 小时").tag(60)
                                Text("2 小时").tag(120)
                            }.pickerStyle(.inline)
                        } label: {
                            Text(minutes < 60 ? "\(minutes) 分钟" : "\(minutes / 60) 小时")
                        }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("持续时间")
                    }
                    Button(awake.isActive ? "结束" : "开始") {
                        if awake.isActive { awake.stop() } else { awake.start(seconds: TimeInterval(minutes * 60)) }
                    }
                    .buttonStyle(DashActionStyle(destructive: awake.isActive))
                    .accessibilityLabel(awake.isActive ? "结束防休眠" : "开始防休眠")
                }
                .font(.system(size: 12))
                if let message = awake.message {
                    Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 10)
            .dashCard()
            .help("防止系统因空闲进入睡眠，允许屏幕熄灭，不改变合盖或手动睡眠。")
        }
    }
}
