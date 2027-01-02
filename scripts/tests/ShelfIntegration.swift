import AppKit
import ShelfSession

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let suite = "tech.stardream.shelftest.integration"
let prefs = UserDefaults(suiteName: suite)!
prefs.removePersistentDomain(forName: suite)
let pid = pid_t(try! String(contentsOfFile: "build/shelf-check/fixture.pid", encoding: .utf8))!
// Some apps stop returning their AX extras only while hidden. Simulate that
// without changing the fixture process, so a stale PID cannot pass the test.
final class Discovery {
    private let lock = NSLock()
    private var missing = false
    func setMissing(_ value: Bool) { lock.withLock { missing = value } }
    func read(_ id: pid_t) -> [AXUIElement] {
        if id == pid && lock.withLock({ missing }) { return [] }
        return ShelfAX.items(id)
    }
}
let discovery = Discovery()
let shelf = MenuShelf(defaults: prefs, loadItems: discovery.read)
let target = "tech.stardream.shelftest.example"
let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
    "build/shelf-check")
let receipt = folder.appendingPathComponent("receipt")
guard
    NSRunningApplication(processIdentifier: pid)?.bundleURL?.standardizedFileURL.path
        == URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL.path
else { exit(2) }
guard let before = ShelfAX.visiblePIDs(), before.contains(pid), shelf.supported, shelf.selected.isEmpty else {
    print("Requires a compatible system, a visible test fixture and a clean isolated selection")
    exit(2)
}
guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == target, AXIsProcessTrusted() else {
    print("fixture not running / AX missing")
    exit(2)
}
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 340, height: 90), styleMask: .borderless, backing: .buffered,
    defer: false)
let anchor = ShelfAnchor(frame: NSRect(x: 18, y: 32, width: 28, height: 28))
window.contentView?.addSubview(anchor)
window.center()
window.orderFrontRegardless()
func check(_ condition: Bool, _ name: String) {
    print(condition ? "PASS" : "FAIL", name)
    fflush(stdout)
    if !condition {
        shelf.stop()
        exit(3)
    }
}
func wait(_ condition: () -> Bool) {
    let end = Date().addingTimeInterval(6)
    while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
}
if CommandLine.arguments[1].hasPrefix("/Applications/") {
    // A control session must preserve the same fixture when its bundle is allowed.
    let control = SDShelfSession()
    var accepted = false
    let apps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    check(control.begin(withVisibleApps: apps.sorted()) { accepted = $0 }, "start control")
    wait { accepted }
    RunLoop.main.run(until: Date().addingTimeInterval(1.5))
    let visible = ShelfAX.visiblePIDs()
    control.end()
    check(accepted && before.isSubset(of: visible ?? []), "all allowed icons remain visible")
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
}
shelf.start()
shelf.managing = true
shelf.refresh()
wait { !shelf.scanning }
check(shelf.icons.contains(where: { $0.bundle == target }), "found targeted application")
shelf.toggle(target)
wait { shelf.verifying.isEmpty }
let visible = ShelfAX.visiblePIDs()
check(shelf.hidden.contains(target) && visible?.contains(pid) == false, "fixture hidden in menu bar")
check(before.subtracting([pid]).isSubset(of: visible ?? []), "other menu items remain")
shelf.refresh()
wait { !shelf.scanning }
check(shelf.collected.count == 1 && shelf.hidden.contains(target), "item survives a new scan")
anchor.target = anchor
anchor.action = #selector(ShelfAnchor.openMenu)
anchor.shelf = shelf
anchor.icon = shelf.collected[0]
var count = 0
let token = NotificationCenter.default.addObserver(
    forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
) { note in
    guard let menu = note.object as? NSMenu, menu.items.first?.title == "记录测试点击" else { return }
    count += 1
    let t = Timer(timeInterval: 0.25, repeats: false) { _ in
        check(
            menu.items.count == 4 && menu.items[0].state == .on && menu.items[1].isSeparatorItem
                && menu.items[2].submenu?.items.first?.title == "子项" && !menu.items[3].isEnabled,
            "menu structure and states")
        // Use only windows owned by this test process, in top-left screen coordinates.
        let frame = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let point = CGPoint(x: frame.midX, y: NSScreen.screens[0].frame.maxY - frame.midY)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        let anchored = windows?.contains { row in
            guard row[kCGWindowOwnerPID as String] as? Int32 == getpid(),
                  let layer = row[kCGWindowLayer as String] as? Int, layer > 0,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return rect.width >= 75 && rect.height >= 45 && rect.insetBy(dx: -38, dy: -38).contains(point)
        }
        check(anchored == true, "menu positioned near its panel icon")
        menu.performActionForItem(at: 0)
        menu.cancelTracking()
    }
    RunLoop.main.add(t, forMode: .common)
}
for i in 1...2 {
    discovery.setMissing(i == 2)
    for _ in 0..<3 {
        shelf.refresh()
        wait { !shelf.scanning }
        check(shelf.verifying.isEmpty && shelf.hidden == [target] && shelf.collected.count == 1
                && ShelfAX.visiblePIDs()?.contains(pid) == false,
              "a running fixture stays hidden even if AX enumeration drops out")
    }
    if FileManager.default.fileExists(atPath: receipt.path) { try FileManager.default.removeItem(at: receipt) }
    if i == 1 {
        anchor.performClick(nil)
    } else {
        anchor.rightMouseDown(
            with: NSEvent.mouseEvent(
                with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    wait { FileManager.default.fileExists(atPath: receipt.path) }
    check(count == i && (try? String(contentsOf: receipt, encoding: .utf8)) == "OK", "menu action delivered \(i)")
}
discovery.setMissing(false)
shelf.setHiding(false)
wait { ShelfAX.visiblePIDs()?.contains(pid) == true }
check(
    ShelfAX.visiblePIDs()?.contains(pid) == true && shelf.hidden.isEmpty && shelf.collected.count == 1,
    "mirror mode restores item and keeps shortcut")
shelf.setHiding(true)
wait { shelf.verifying.isEmpty }
check(shelf.hidden.contains(target) && ShelfAX.visiblePIDs()?.contains(pid) == false, "hide after re-enabling")
shelf.restoreAll()
wait { ShelfAX.visiblePIDs()?.contains(pid) == true }
check(ShelfAX.visiblePIDs()?.contains(pid) == true && shelf.collected.isEmpty, "restore all")
shelf.toggle(target)
wait { shelf.verifying.isEmpty }
check(shelf.hidden.contains(target), "reselect")
shelf.stop()
wait { ShelfAX.visiblePIDs()?.contains(pid) == true }
check(ShelfAX.visiblePIDs()?.contains(pid) == true && shelf.hidden.isEmpty, "restored at exit")
let resumed = MenuShelf(defaults: prefs)
resumed.start()
wait { resumed.hidden.contains(target) }
check(resumed.collected.count == 1 && ShelfAX.visiblePIDs()?.contains(pid) == false, "resume selection")
resumed.restoreAll()
resumed.stop()
wait { ShelfAX.visiblePIDs()?.contains(pid) == true }
check(ShelfAX.visiblePIDs()?.contains(pid) == true, "restored after resume")
prefs.removePersistentDomain(forName: suite)
