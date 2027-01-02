import AppKit
import SwiftUI

struct IslandPointer: Equatable {
    var expanded = false
    var pinned = false
    private var insideSince: Date?
    private var outsideSince: Date?
    private var approachUntil: Date?
    private var waitForExit = false

    static let expandDelay: TimeInterval = 0.08
    static let collapseDelay: TimeInterval = 0.32

    enum Change: Equatable {
        case none, expand, collapse
    }

    mutating func reveal(now: Date) -> Change {
        guard !expanded else { return .none }
        // A click can start a long way from the island. Once the pointer enters,
        // use the same leave delay as a hover.
        insideSince = nil
        outsideSince = nil
        waitForExit = false
        approachUntil = now.addingTimeInterval(1.2)
        expanded = true
        return .expand
    }

    mutating func dismiss() -> Change {
        _ = setPinned(false)
        waitForExit = true
        guard expanded else { return .none }
        expanded = false
        return .collapse
    }

    mutating func setPinned(_ value: Bool) -> Change {
        approachUntil = nil
        waitForExit = false
        pinned = value
        insideSince = nil
        outsideSince = nil
        guard value, !expanded else { return .none }
        expanded = true
        return .expand
    }

    mutating func update(inside: Bool, now: Date, holdOpen: Bool, editingCommand: Bool = false) -> Change {
        // Editing takes precedence over hover, menus and pinning without losing the pin.
        if editingCommand {
            approachUntil = nil
            waitForExit = false
            insideSince = nil
            outsideSince = nil
            guard expanded else { return .none }
            expanded = false
            return .collapse
        }
        if waitForExit {
            if !inside { waitForExit = false }
            return .none
        }
        if inside { approachUntil = nil }
        // A menu in a floating window must not summon the island over its own anchor.
        if holdOpen && !pinned {
            insideSince = nil
            outsideSince = nil
            return .none
        }
        if pinned {
            insideSince = nil
            outsideSince = nil
            guard !expanded else { return .none }
            expanded = true
            return .expand
        }
        if inside {
            outsideSince = nil
            guard !expanded else { return .none }
            if insideSince == nil { insideSince = now; return .none }
            guard now.timeIntervalSince(insideSince!) >= Self.expandDelay else { return .none }
            expanded = true
            insideSince = nil
            return .expand
        }
        insideSince = nil
        guard expanded else { outsideSince = nil; return .none }
        if let approachUntil, now < approachUntil { return .none }
        approachUntil = nil
        if outsideSince == nil { outsideSince = now; return .none }
        guard now.timeIntervalSince(outsideSince!) >= Self.collapseDelay else { return .none }
        expanded = false
        outsideSince = nil
        return .collapse
    }
}

struct IslandFrames: Equatable {
    var collapsed: CGRect
    var expanded: CGRect
    var hitCollapsed: CGRect
    var hitExpanded: CGRect
}

enum IslandLayout {
    static let chin: CGFloat = 44

    static func notch(on screen: NSScreen) -> CGRect? {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        let width = right.minX - left.maxX
        let height = max(left.height, right.height)
        guard width > 24, height > 8 else { return nil }
        return CGRect(x: left.maxX, y: screen.frame.maxY - height, width: width, height: height)
    }

    static func preferredScreen(_ screens: [NSScreen]) -> NSScreen? {
        screens.first { notch(on: $0) != nil } ?? NSScreen.main ?? screens.first
    }

    static func frames(screen: CGRect, visible: CGRect, notch: CGRect?, content: CGSize) -> IslandFrames {
        // Keep the entire panel below the camera housing so neither size covers menu items.
        let top = notch?.minY ?? (visible.maxY - 4)
        let anchorX = notch?.midX ?? screen.midX
        let collapsedWidth = max(144, notch?.width ?? 192)
        let collapsed = CGRect(x: anchorX - collapsedWidth / 2, y: top - chin,
                               width: collapsedWidth, height: chin)

        let width = min(max(300, content.width), max(300, screen.width - 16))
        var height = max(160, content.height)
        height = min(height, max(160, top - visible.minY - 8))
        var x = anchorX - width / 2
        let minX = screen.minX + 8
        let maxX = screen.maxX - width - 8
        x = min(max(minX, x), max(minX, maxX))
        let expanded = CGRect(x: x, y: top - height, width: width, height: height)

        var hitCollapsed = collapsed.insetBy(dx: -20, dy: -14)
        if let notch { hitCollapsed = hitCollapsed.union(notch.insetBy(dx: -12, dy: -8)) }
        let hitExpanded = expanded.insetBy(dx: -16, dy: -18).union(hitCollapsed)
        return IslandFrames(collapsed: collapsed, expanded: expanded,
                            hitCollapsed: hitCollapsed, hitExpanded: hitExpanded)
    }
}

final class IslandModel: ObservableObject {
    @Published var expanded = false
    @Published var hasNotch = false
    @Published var pinned = false
}

private struct IslandUpdateDot: View {
    @ObservedObject var lifecycle: AppLifecycle

    var body: some View {
        if let version = lifecycle.availableVersion {
            Circle().fill(.red).frame(width: 6, height: 6)
                .help("星盘 \(version) 可用，展开后可更新")
        }
    }
}

struct IslandChrome: View {
    @ObservedObject var island: IslandModel
    @ObservedObject var model: AppModel
    var dashboard: DashboardView
    private var shape: UnevenRoundedRectangle {
        let top: CGFloat = island.expanded ? 20 : (island.hasNotch ? 0 : 22)
        let bottom: CGFloat = island.expanded || !island.hasNotch ? 22 : 15
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                      bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if island.expanded {
                ScrollView(.vertical) { dashboard }
                    .transition(.opacity)
            } else {
                IslandReadings(model: model)
                    .overlay(alignment: .topTrailing) {
                        IslandUpdateDot(lifecycle: model.lifecycle).padding(.trailing, 3).padding(.top, 2)
                    }
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DashColor.paper)
        .clipShape(shape)
        .overlay(shape.strokeBorder(DashColor.edge, lineWidth: 0.75).allowsHitTesting(false))
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.18), value: island.expanded)
    }
}

final class IslandController: NSObject {
    let state = IslandModel()
    private let model: AppModel
    private let makeDashboard: () -> DashboardView
    private var panel: NSPanel?
    private weak var commandEditor: NSWindow?
    private var host: NSHostingController<IslandChrome>?
    private var probe: NSHostingView<DashboardView>?
    private var timer: Timer?
    private var pointer = IslandPointer()
    private let trackingMenus = NSHashTable<NSMenu>.weakObjects()
    private var contentSize = CGSize(width: DashboardView.width, height: 560)
    private var lastFrames: IslandFrames?
    private var observers: [NSObjectProtocol] = []

    init(model: AppModel, makeDashboard: @escaping () -> DashboardView) {
        self.model = model
        self.makeDashboard = makeDashboard
    }

    var status: [String: Bool] { ["expanded": pointer.expanded, "pinned": pointer.pinned] }

    func start() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 180, height: 62),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // Keep the expanded dashboard below menus, even when it is ordered front.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.title = "星盘 · 灵动岛"
        panel.setAccessibilityLabel("星盘灵动岛")
        let host = NSHostingController(rootView: chrome())
        if #available(macOS 13.3, *) { host.safeAreaRegions = [] }
        host.view.wantsLayer = true
        panel.contentViewController = host
        self.panel = panel
        self.host = host
        let begin = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] note in
            if let menu = note.object as? NSMenu { self?.trackingMenus.add(menu) }
        }
        let end = NotificationCenter.default.addObserver(
            forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] note in
            if let menu = note.object as? NSMenu { self?.trackingMenus.remove(menu) }
        }
        observers = [begin, end]
        apply(expanded: false, animated: false)
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    func setCommandEditor(_ window: NSWindow?) {
        commandEditor = window
        tick()
    }

    func reveal() {
        guard commandEditor == nil else { return }
        if pointer.reveal(now: Date()) == .expand { apply(expanded: true, animated: true) }
        panel?.orderFrontRegardless()
    }

    func togglePanel() {
        guard commandEditor == nil else { return }
        guard pointer.expanded else { reveal(); return }
        _ = pointer.dismiss()
        state.pinned = false
        apply(expanded: false, animated: true)
    }

    func togglePinned() {
        guard commandEditor == nil else { return }
        let change = pointer.setPinned(!pointer.pinned)
        state.pinned = pointer.pinned
        if change == .expand { apply(expanded: true, animated: true) }
        else if !pointer.pinned { tick() }
        panel?.orderFrontRegardless()
    }

    func contentChanged() {
        let previous = contentSize
        contentSize = measure()
        guard pointer.expanded, abs(previous.height - contentSize.height) > 2 || abs(previous.width - contentSize.width) > 2 else { return }
        apply(expanded: true, animated: true)
    }

    private func chrome() -> IslandChrome {
        IslandChrome(island: state, model: model, dashboard: makeDashboard())
    }

    private func measure() -> CGSize {
        let root = makeDashboard()
        let probe = self.probe ?? NSHostingView(rootView: root)
        probe.rootView = root
        self.probe = probe
        probe.frame = NSRect(x: 0, y: 0, width: DashboardView.width, height: 10)
        probe.layoutSubtreeIfNeeded()
        let fit = probe.fittingSize
        let width = fit.width >= 300 && fit.width < 800 ? fit.width : DashboardView.width
        let height = fit.height >= 120 && fit.height < 1600 ? fit.height : 560
        return CGSize(width: width, height: height)
    }

    private func currentFrames() -> IslandFrames? {
        guard let screen = IslandLayout.preferredScreen(NSScreen.screens) else { return nil }
        return IslandLayout.frames(screen: screen.frame, visible: screen.visibleFrame,
                                   notch: IslandLayout.notch(on: screen), content: contentSize)
    }

    private static func overMenu(_ point: NSPoint) -> Bool {
        NSApp.windows.contains { window in
            window.isVisible && window.level == .popUpMenu &&
                window.frame.insetBy(dx: -8, dy: -8).contains(point)
        }
    }

    private func tick() {
        guard let frames = currentFrames(), let panel else { return }
        if frames != lastFrames {
            apply(expanded: pointer.expanded, animated: false)
        }
        let mouse = NSEvent.mouseLocation
        let inside = (pointer.expanded ? frames.hitExpanded : frames.hitCollapsed).contains(mouse)
        let action = model.shelf.interaction
        let ownMenu = action?.window === panel
        // A shelf menu may extend past the panel, especially a submenu. Let the
        // normal leave timer run only when outside both the island and the menu.
        let hold: Bool
        if ownMenu {
            hold = inside || (action?.menu != nil && Self.overMenu(mouse))
        } else {
            hold = !trackingMenus.allObjects.isEmpty || NSApp.modalWindow != nil || action != nil
        }
        let editing = commandEditor != nil
        switch pointer.update(inside: inside, now: Date(), holdOpen: hold, editingCommand: editing) {
        case .expand: apply(expanded: true, animated: true)
        case .collapse:
            if ownMenu, let action {
                action.menu?.cancelTracking()
                model.shelf.finishInteraction(action)
            }
            apply(expanded: false, animated: !editing)
        case .none: break
        }
        // Keep live readings unless even the collapsed panel would obscure the editor.
        if let commandEditor, frames.collapsed.intersects(commandEditor.frame) {
            if panel.isVisible { panel.orderOut(nil) }
        } else if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func apply(expanded: Bool, animated: Bool) {
        guard let panel else { return }
        contentSize = measure()
        guard let frames = currentFrames() else { return }
        lastFrames = frames
        let target = expanded ? frames.expanded : frames.collapsed
        let hasNotch = IslandLayout.preferredScreen(NSScreen.screens).flatMap(IslandLayout.notch(on:)) != nil
        if state.hasNotch != hasNotch { state.hasNotch = hasNotch }
        if state.expanded != expanded { state.expanded = expanded }
        panel.hasShadow = true
        guard animated, panel.frame != target else {
            panel.setFrame(target, display: true)
            panel.invalidateShadow()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = expanded ? 0.34 : 0.26
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.2, 1)
            panel.animator().setFrame(target, display: true)
        } completionHandler: { [weak panel] in
            panel?.invalidateShadow()
        }
    }
}
