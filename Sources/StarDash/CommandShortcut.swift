import AppKit
import Carbon

struct CommandShortcut: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var command: String
    var icon: String

    static let icons = ["terminal.fill", "bolt.fill", "hammer.fill", "folder.fill", "network", "arrow.clockwise"]

    init(id: UUID = UUID(), name: String, command: String, icon: String = "terminal.fill") throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "StarDash.Command", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "请填写名称和命令。"])
        }
        guard !command.contains("\0") else {
            throw NSError(domain: "StarDash.Command", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "命令不能包含空字符。"])
        }
        self.id = id
        self.name = name
        self.command = command
        self.icon = Self.icons.contains(icon) ? icon : Self.icons[0]
    }
}

enum TerminalCommand {
    private static let terminalID = "com.apple.Terminal"
    private static let queue = DispatchQueue(label: "StarDash.terminal", qos: .userInitiated)

    // Terminal.sdef: "do script" (core/dosc) without an "in" parameter creates a new window.
    // Send text as the direct parameter, never as AppleScript source or a shell wrapper.
    static func commandEvent(_ command: String, pid: pid_t) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(kAEDoScript),
                                           targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: command), forKeyword: AEKeyword(keyDirectObject))
        return event
    }

    static func failureMessage(_ code: Int) -> String {
        switch code {
        case Int(errAEEventNotPermitted), Int(errAEEventWouldRequireUserConsent):
            return "请在「系统设置 → 隐私与安全性 → 自动化」中允许星盘控制终端，然后重新点击命令。"
        case Int(errAETimeout):
            return "终端响应超时。请先检查新窗口，避免重复执行。"
        default:
            return "无法发送命令到终端（错误 \(code)）。"
        }
    }

    static func run(_ shortcut: CommandShortcut, completion: @escaping (String?) -> Void) {
        func submit(to terminal: NSRunningApplication) {
            // Waiting for macOS Automation consent must not block the panel or CLI.
            queue.async {
                let event = commandEvent(shortcut.command, pid: terminal.processIdentifier)
                do {
                    let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 120)
                    let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
                    DispatchQueue.main.async {
                        if code == 0 { terminal.activate(options: []) }
                        completion(code == 0 ? nil : failureMessage(Int(code)))
                    }
                } catch {
                    DispatchQueue.main.async { completion(failureMessage((error as NSError).code)) }
                }
            }
        }

        if let terminal = NSRunningApplication.runningApplications(withBundleIdentifier: terminalID).first {
            submit(to: terminal)
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminalID) else {
            completion("找不到系统终端。")
            return
        }
        // Launch without the default empty window. Only "do script" should open one.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.appleEvent = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite), eventID: AEEventID(kASLaunchEvent),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: terminalID),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                if let app { submit(to: app) }
                else { completion("无法打开终端：\(error?.localizedDescription ?? "启动失败")") }
            }
        }
    }
}
