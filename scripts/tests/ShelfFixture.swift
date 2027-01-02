import AppKit

// Disposable test target. Its only action writes a receipt to the test directory.
final class Fixture: NSObject, NSApplicationDelegate {
    var item: NSStatusItem!
    let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(220, forKey: "NSStatusItem Preferred Position ShelfExample")
        let main = NSMenu()
        let root = NSMenuItem()
        root.submenu = NSMenu()
        root.submenu?.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(root)
        NSApp.mainMenu = main
        item = NSStatusBar.system.statusItem(withLength: 12)
        item.autosaveName = "ShelfExample"
        item.behavior = [.removalAllowed]
        item.button?.toolTip = "StarDash test"
        item.button?.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: "StarDash test")
        let menu = NSMenu()
        menu.autoenablesItems = false
        let action = menu.addItem(withTitle: "记录测试点击", action: #selector(record), keyEquivalent: "")
        action.target = self
        action.state = .on
        menu.addItem(.separator())
        let parent = menu.addItem(withTitle: "子菜单", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.addItem(withTitle: "子项", action: #selector(record), keyEquivalent: "").target = self
        parent.submenu = sub
        menu.addItem(withTitle: "不可用", action: nil, keyEquivalent: "").isEnabled = false
        item.menu = menu
        try? String(getpid()).write(
            to: folder.appendingPathComponent("fixture.pid"), atomically: true, encoding: .utf8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { NSApp.terminate(nil) }
    }
    @objc func record() {
        try? "OK".write(to: folder.appendingPathComponent("receipt"), atomically: true, encoding: .utf8)
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let fixture = Fixture()
app.delegate = fixture
app.run()
