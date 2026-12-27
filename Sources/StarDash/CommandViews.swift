import SwiftUI

// Disambiguate the property wrapper from the newer SDK's same-named macro.
private typealias ViewState<Value> = State<Value>

private func shortcutTint(_ symbol: String) -> Color {
    switch symbol {
    case "bolt.fill": return MetricPalette.disk
    case "hammer.fill": return MetricPalette.memory
    case "folder.fill": return MetricPalette.cpu
    case "network": return MetricPalette.upload
    case "arrow.clockwise": return MetricPalette.download
    default: return MetricPalette.cpu
    }
}

private struct ShortcutStyle: ButtonStyle {
    @ViewState private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(DashColor.ink.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.06 : 0)),
                        in: RoundedRectangle(cornerRadius: 11))
            .dashCard(radius: 11)
            .onHover { hovered = $0 }
    }
}

struct CommandShortcutsView: View {
    @ObservedObject var model: AppModel
    let edit: (CommandShortcut?) -> Void
    @ViewState private var pendingDelete: CommandShortcut?
    @ViewState private var error: String?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 2)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("快捷命令").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { edit(nil) } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(MetricPalette.cpu).background(MetricPalette.cpu.opacity(0.13), in: Circle())
                }
                .buttonStyle(.plain).help("添加命令").accessibilityLabel("添加命令")
            }
            if model.commands.isEmpty {
                Button("添加一条命令，点击图标在终端运行") { edit(nil) }
                    .buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 7) {
                        ForEach(model.commands) { command in
                            Button { model.runCommand(command) } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: command.icon)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(shortcutTint(command.icon))
                                        .frame(width: 25, height: 25)
                                        .background(shortcutTint(command.icon).opacity(0.12),
                                                    in: RoundedRectangle(cornerRadius: 7))
                                    Text(command.name).font(.system(size: 12, weight: .medium))
                                        .lineLimit(1).minimumScaleFactor(0.85)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 38)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(ShortcutStyle())
                            .help("\(command.name) · 在新终端窗口运行，右键编辑或删除\n\(command.command)")
                            .accessibilityLabel("运行命令：\(command.name)")
                            .contextMenu {
                                Button("编辑命令") { edit(command) }
                                Button("删除命令", role: .destructive) { pendingDelete = command }
                            }
                        }
                    }
                }
                .frame(height: CGFloat(min(3, (model.commands.count + 1) / 2)) * 45 - 7)
            }
            if let message = error ?? model.commandMessage {
                Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .alert("删除这个命令快捷方式？", isPresented: Binding(get: { pendingDelete != nil },
                                                         set: { if !$0 { pendingDelete = nil } })) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let command = pendingDelete {
                    do { try model.deleteCommand(command); error = nil }
                    catch { self.error = error.localizedDescription }
                }
                pendingDelete = nil
            }
        } message: { Text(pendingDelete?.name ?? "") }
    }
}

struct CommandEditorView: View {
    @ObservedObject var model: AppModel
    let original: CommandShortcut?
    let close: () -> Void
    @ViewState private var name: String
    @ViewState private var command: String
    @ViewState private var icon: String
    @ViewState private var error: String?

    init(model: AppModel, original: CommandShortcut?, close: @escaping () -> Void) {
        self.model = model
        self.original = original
        self.close = close
        _name = State(initialValue: original?.name ?? "")
        _command = State(initialValue: original?.command ?? "")
        _icon = State(initialValue: original?.icon ?? CommandShortcut.icons[0])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(shortcutTint(icon)).frame(width: 38, height: 38)
                    .background(shortcutTint(icon).opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                Text(original == nil ? "添加快捷命令" : "编辑快捷命令")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                ThemeSwitcher(selection: $model.theme)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("名称").fontWeight(.medium)
                TextField("例如：启动项目", text: $name)
                    .textFieldStyle(.plain).accessibilityLabel("命令名称")
                    .padding(11).dashCard(radius: 10)
            }
            HStack(spacing: 10) {
                Text("图标").font(.subheadline)
                ForEach(CommandShortcut.icons, id: \.self) { symbol in
                    let tint = shortcutTint(symbol)
                    Button { icon = symbol } label: {
                        Image(systemName: symbol).foregroundStyle(tint).frame(width: 32, height: 30)
                            .background(icon == symbol ? tint.opacity(0.18) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(icon == symbol ? tint : .clear))
                    }
                    .buttonStyle(.plain).accessibilityLabel("图标：\(symbol)")
                    .accessibilityAddTraits(icon == symbol ? .isSelected : [])
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("终端命令").fontWeight(.medium)
                TextEditor(text: $command).font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden).frame(height: 112).padding(9)
                    .dashCard(radius: 10).accessibilityLabel("终端命令")
                Text("保存时不执行。点击快捷命令后在新终端窗口运行，支持多行。")
                    .font(.caption).foregroundStyle(DashColor.muted)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消", action: close).buttonStyle(.plain).padding(.horizontal, 10).keyboardShortcut(.cancelAction)
                Button("保存") {
                    do {
                        let shortcut = try CommandShortcut(id: original?.id ?? UUID(), name: name, command: command, icon: icon)
                        try model.saveCommand(shortcut)
                        close()
                    } catch { self.error = error.localizedDescription }
                }
                .buttonStyle(DashActionStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          || command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20).frame(width: 430).fixedSize(horizontal: true, vertical: true)
        .foregroundStyle(DashColor.ink).background(DashColor.paper)
    }
}
