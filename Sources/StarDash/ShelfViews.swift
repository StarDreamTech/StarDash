import SwiftUI

struct ShelfStrip: View {
    @ObservedObject var shelf: MenuShelf
    let manage: () -> Void
    let resize: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button(action: manage) {
                HStack(spacing: 7) {
                    Image(systemName: "menubar.rectangle").foregroundStyle(DashColor.accent)
                    Text("菜单栏收纳").fontWeight(.semibold)
                    if !shelf.selected.isEmpty {
                        Text("\(shelf.selected.count)").monospacedDigit().foregroundStyle(DashColor.muted)
                    }
                    Spacer()
                    Text(shelf.selected.isEmpty ? "选择应用" : "管理")
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(.system(size: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("选择收纳的应用或恢复菜单栏图标")
            if !shelf.collected.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.collected) { icon in
                            ShelfButton(icon: icon, shelf: shelf)
                                .frame(width: 30, height: 30)
                                .help(icon.name)
                        }
                    }.padding(.vertical, 2)
                }.frame(height: 35)
            }
            if let text = shelf.message ?? hint {
                Text(text).font(.caption).foregroundStyle(DashColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .dashCard()
        .onChange(of: shelf.collected.isEmpty) { _ in resize() }
        .onChange(of: shelf.message ?? hint) { _ in resize() }
    }

    private var hint: String? {
        if shelf.selected.isEmpty { return nil }
        if !shelf.trusted { return "请在管理中检查权限。" }
        if shelf.collected.isEmpty { return "已选应用运行后会显示在这里。" }
        if !shelf.hideOriginals { return "仅显示面板入口，原图标保留在菜单栏。" }
        return nil
    }
}

struct ShelfManager: View {
    @ObservedObject var shelf: MenuShelf
    let close: () -> Void
    private var apps: [ShelfIcon] {
        var seen = Set<String>()
        return shelf.icons.filter { seen.insert($0.bundle).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(DashColor.accent)
                Text("菜单栏收纳").font(.system(size: 18, weight: .semibold))
                Spacer()
                if shelf.trusted {
                    Button { shelf.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain).help("重新扫描应用").disabled(shelf.scanning)
                }
            }
            Text("左键或右键点击面板图标可打开菜单。退出星盘时恢复原图标。")
                .font(.system(size: 12)).foregroundStyle(DashColor.muted).fixedSize(horizontal: false, vertical: true)
            if !shelf.trusted {
                VStack(spacing: 0) {
                    permission("辅助功能", "读取菜单项，执行你点选的操作", shelf.trusted, "前往设置") {
                        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                        _ = AXIsProcessTrustedWithOptions(options)
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }.dashCard()
                Text("授权后，星盘才能读取第三方应用的菜单。只有你选择的应用会出现在面板中。")
                    .font(.caption).foregroundStyle(DashColor.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                if shelf.supported {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("收起原图标").fontWeight(.medium)
                            Text("实验功能，可能影响通知中心。关闭后保留面板入口。")
                                .font(.caption).foregroundStyle(DashColor.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Toggle("收起原图标", isOn: Binding(get: { shelf.hideOriginals }, set: shelf.setHiding))
                            .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    }.padding(12).dashCard()
                } else {
                    Text("当前系统仅支持在面板中打开菜单，原图标仍会显示。")
                        .font(.caption).foregroundStyle(DashColor.muted)
                }
                HStack {
                    Text("正在运行的应用").fontWeight(.medium)
                    Spacer()
                    Text("已选 \(shelf.selected.count) 个").monospacedDigit()
                }.font(.system(size: 12)).foregroundStyle(DashColor.muted)
                ScrollView {
                    VStack(spacing: 0) {
                        if apps.isEmpty {
                            Text(shelf.scanning ? "正在读取菜单栏…" : "暂未找到可收纳的第三方图标。")
                                .foregroundStyle(DashColor.muted).padding(24)
                        }
                        ForEach(apps) { icon in
                            row(icon.bundle, name: icon.name, image: icon.image)
                        }
                        ForEach(shelf.selected.subtracting(apps.map(\.bundle)).sorted(), id: \.self) { id in
                            row(id, name: id, image: nil)
                        }
                    }
                }
                .frame(maxWidth: .infinity).frame(height: 256).dashCard()
            }
            if let message = shelf.message {
                Text(message).font(.caption).foregroundStyle(DashColor.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("全部恢复") { shelf.restoreAll() }
                    .disabled(shelf.selected.isEmpty)
                Spacer()
                Button("完成", action: close).buttonStyle(DashActionStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .foregroundStyle(DashColor.ink)
        .padding(20).frame(width: 426).fixedSize(horizontal: true, vertical: true)
        .background(DashColor.paper)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in shelf.refresh() }
    }

    private func permission(_ name: String, _ detail: String, _ done: Bool, _ action: String,
                            _ request: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? .green : DashColor.muted)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(DashColor.muted)
            }
            Spacer()
            if !done { Button(action, action: request).controlSize(.small) }
        }.padding(12)
    }

    private func row(_ id: String, name: String, image: NSImage?) -> some View {
        HStack(spacing: 9) {
            Image(nsImage: image ?? .starDashMark).resizable().frame(width: 26, height: 26)
            Text(name).lineLimit(1).truncationMode(.middle).help(id)
            Spacer(minLength: 3)
            Group {
                if shelf.verifying.contains(id) { Text("确认中") }
                else if image == nil { Text("未运行") }
                else if shelf.hidden.contains(id) { Text("已收纳") }
                else if shelf.selected.contains(id) { Text("保留原图标") }
            }.font(.caption).foregroundStyle(DashColor.muted)
            Toggle(name, isOn: Binding(get: { shelf.selected.contains(id) },
                                      set: { _ in shelf.toggle(id) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
                .accessibilityLabel("收纳 " + name)
                .disabled(!shelf.verifying.isEmpty)
        }
        .padding(.horizontal, 12).frame(height: 46)
    }
}
