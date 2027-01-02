import AppKit
import SwiftUI

struct ShelfIcon: Identifiable {
    let bundle: String
    let pid: pid_t
    let index: Int
    let name: String
    let image: NSImage
    var id: String { "\(bundle)#\(pid)#\(index)" }
}

struct ShelfLine {
    let title: String
    let checked: Bool
    let enabled: Bool
    let children: [ShelfLine]
    let element: AXUIElement
}

enum ShelfAX {
    static let queue = DispatchQueue(label: "StarDash.shelf.menu", qos: .userInitiated)

    static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    static func items(_ pid: pid_t) -> [AXUIElement] {
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.3)
        guard let bar = value(root, kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return children(bar as! AXUIElement)
    }

    // Check actual slots independently. An app can keep publishing its AX menu while hidden.
    static func visiblePIDs() -> Set<pid_t>? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
        let root = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.25)
        guard let windows = value(root, kAXWindowsAttribute) as? [AXUIElement], !windows.isEmpty else { return nil }
        var visible = Set<pid_t>()
        func visit(_ node: AXUIElement, depth: Int) {
            guard depth < 4 else { return }
            for child in children(node) {
                var pid: pid_t = 0
                guard AXUIElementGetPid(child, &pid) == .success else { continue }
                if pid == agent.processIdentifier { visit(child, depth: depth + 1) }
                else { visible.insert(pid) }
            }
        }
        for window in windows { visit(window, depth: 0) }
        return visible.isEmpty ? nil : visible
    }

    static func menu(_ item: AXUIElement) -> [ShelfLine]? {
        let limit = ProcessInfo.processInfo.systemUptime + 1.4
        var remaining = 300
        func read(_ parent: AXUIElement, depth: Int) -> [ShelfLine]? {
            guard depth <= 5, let menu = children(parent).first(where: {
                value($0, kAXRoleAttribute) as? String == kAXMenuRole
            }) else { return nil }
            var result = [ShelfLine]()
            for entry in children(menu) {
                guard remaining > 0, ProcessInfo.processInfo.systemUptime < limit else { break }
                remaining -= 1
                let name = value(entry, kAXTitleAttribute) as? String ?? ""
                let enabled = value(entry, kAXEnabledAttribute) as? Bool ?? false
                if enabled && name.isEmpty { continue }
                let marked = !(value(entry, kAXMenuItemMarkCharAttribute) as? String ?? "").isEmpty
                let submenu = read(entry, depth: depth + 1) ?? []
                result.append(ShelfLine(title: name, checked: marked, enabled: enabled, children: submenu, element: entry))
            }
            return result.contains { !$0.title.isEmpty } ? result : nil
        }
        return read(item, depth: 0)
    }

    static func press(_ element: AXUIElement) -> AXError {
        AXUIElementSetMessagingTimeout(element, 1)
        return AXUIElementPerformAction(element, kAXPressAction as CFString)
    }
}

// A button is the actual AppKit anchor in all three dashboard hosts.
// Both mouse buttons use the same path, including keyboard and VoiceOver activation.
struct ShelfButton: NSViewRepresentable {
    let icon: ShelfIcon
    let shelf: MenuShelf
    func makeNSView(context: Context) -> ShelfAnchor {
        let button = ShelfAnchor()
        button.isBordered = false
        button.imageScaling = .scaleProportionallyUpOrDown
        button.target = button
        button.action = #selector(ShelfAnchor.openMenu)
        return button
    }
    func updateNSView(_ button: ShelfAnchor, context: Context) {
        button.shelf = shelf
        button.icon = icon
        button.image = icon.image
        button.toolTip = icon.name
        button.setAccessibilityLabel(icon.name + " 菜单")
    }
}

final class ShelfAnchor: NSButton {
    weak var shelf: MenuShelf?
    var icon: ShelfIcon?
    private var selected: AXUIElement?
    override func rightMouseDown(with event: NSEvent) { openMenu() }

    @objc func openMenu() {
        guard let shelf, let icon, !shelf.opening else { return }
        guard AXIsProcessTrusted() else { shelf.refresh(); return }
        shelf.message = nil
        shelf.opening = true
        ShelfAX.queue.async { [weak self, weak shelf] in
            let buttons = ShelfAX.items(icon.pid)
            let element = buttons.indices.contains(icon.index) ? buttons[icon.index] : nil
            let lines = element.flatMap { ShelfAX.menu($0) }
            DispatchQueue.main.async {
                guard let shelf else { return }
                defer { shelf.opening = false }
                guard let self, self.window?.isVisible == true, self.icon?.id == icon.id, shelf.selected.contains(icon.bundle),
                      NSRunningApplication(processIdentifier: icon.pid)?.bundleIdentifier == icon.bundle else { return }
                guard let element else {
                    shelf.message = "无法访问该图标，请在管理中恢复到菜单栏。"
                    shelf.refresh()
                    return
                }
                // Custom popovers belong to their app. Never repeat a press that may have succeeded.
                guard let lines else {
                    shelf.press(element, icon: icon, popover: true)
                    return
                }
                self.selected = nil
                let menu = self.buildMenu(lines)
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: self.isFlipped ? self.bounds.maxY + 4 : -4), in: self)
                if let target = self.selected, shelf.selected.contains(icon.bundle) {
                    shelf.press(target, icon: icon, popover: false)
                }
                self.selected = nil
            }
        }
    }

    @objc private func pick(_ sender: NSMenuItem) { selected = (sender.representedObject as? ShelfLine)?.element }

    func buildMenu(_ lines: [ShelfLine]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for line in lines {
            if line.title.isEmpty { menu.addItem(.separator()); continue }
            let item = NSMenuItem(title: line.title, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.isEnabled = line.enabled
            item.state = line.checked ? .on : .off
            item.representedObject = line
            if !line.children.isEmpty { item.submenu = buildMenu(line.children) }
            menu.addItem(item)
        }
        return menu
    }
}
