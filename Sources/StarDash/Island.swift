import AppKit
import SwiftUI

struct IslandPointer: Equatable {
    var expanded = false
    var pinned = false
    private var insideSince: Date?
    private var outsideSince: Date?

    static let expandDelay: TimeInterval = 0.08
    static let collapseDelay: TimeInterval = 0.32

    enum Change: Equatable {
        case none, expand, collapse
    }

    mutating func setPinned(_ value: Bool) -> Change {
        pinned = value
        insideSince = nil
        outsideSince = nil
        guard value, !expanded else { return .none }
        expanded = true
        return .expand
    }

    mutating func update(inside: Bool, now: Date, holdOpen: Bool) -> Change {
        if pinned || holdOpen {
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
    var topInset: CGFloat
}

enum IslandLayout {
    static let chin: CGFloat = 30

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
        let collapsed: CGRect
        let topInset: CGFloat
        let anchorX: CGFloat
        if let notch {
            topInset = notch.height
            collapsed = CGRect(x: notch.minX, y: screen.maxY - notch.height - chin,
                               width: notch.width, height: notch.height + chin)
            anchorX = notch.midX
        } else {
            topInset = 0
            let width: CGFloat = 168
            let height: CGFloat = 36
            let menuBottom = visible.maxY > 0 ? visible.maxY : screen.maxY
            collapsed = CGRect(x: screen.midX - width / 2, y: menuBottom - height - 4, width: width, height: height)
            anchorX = screen.midX
        }

        let width = min(max(300, content.width), max(300, screen.width - 16))
        var height = max(160, content.height + topInset)
        height = min(height, max(160, screen.height - 12))
        var x = anchorX - width / 2
        let minX = screen.minX + 8
        let maxX = screen.maxX - width - 8
        x = min(max(minX, x), max(minX, maxX))
        let top = notch == nil ? (visible.maxY > screen.minY ? visible.maxY : screen.maxY) : screen.maxY
        let expanded = CGRect(x: x, y: top - height, width: width, height: height)

        var hitCollapsed = collapsed.insetBy(dx: -20, dy: -14)
        if let notch { hitCollapsed = hitCollapsed.union(notch.insetBy(dx: -12, dy: -8)) }
        let hitExpanded = expanded.union(collapsed).insetBy(dx: -16, dy: -18)
        return IslandFrames(collapsed: collapsed, expanded: expanded,
                            hitCollapsed: hitCollapsed, hitExpanded: hitExpanded, topInset: topInset)
    }
}

final class IslandModel: ObservableObject {
    @Published var expanded = false
    @Published var topInset: CGFloat = 0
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
        UnevenRoundedRectangle(
            topLeadingRadius: island.expanded ? 22 : 0,
            bottomLeadingRadius: island.expanded ? 22 : 16,
            bottomTrailingRadius: island.expanded ? 22 : 16,
            topTrailingRadius: island.expanded ? 22 : 0,
            style: .continuous)
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: island.topInset)
            ZStack {
                if island.expanded {
                    dashboard.transition(.opacity)
                } else {
                    pill.transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Rectangle().fill(island.expanded ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.black))
        }
        .clipShape(shape)
        .ignoresSafeArea()
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: island.expanded)
    }

    private var pill: some View {
        HStack(spacing: 6) {
            Image(nsImage: .starDashMark).renderingMode(.template).resizable().frame(width: 14, height: 14)
            Text(label).font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
            IslandUpdateDot(lifecycle: model.lifecycle)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("星盘灵动岛")
        .help("指针停在这里展开，移开收起")
    }

    private var label: String {
        if let cpu = model.snapshot.cpuPercent { return String(format: "CPU %.0f%%", cpu) }
        return "星盘"
    }
}

final class IslandController: NSObject {
    let state = IslandModel()
    private let model: AppModel
    private let makeDashboard: () -> DashboardView
    private var panel: NSPanel?
    private var host: NSHostingController<IslandChrome>?
    private var probe: NSHostingView<DashboardView>?
    private var timer: Timer?
    private var pointer = IslandPointer()
    private var trackingMenus = 0
    private var contentSize = CGSize(width: 372, height: 560)
    private var screenToken = ""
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
        panel.level = .popUpMenu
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
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.trackingMenus += 1
        }
        let end = NotificationCenter.default.addObserver(
            forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            self?.trackingMenus = max(0, (self?.trackingMenus ?? 1) - 1)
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

    func togglePinned() {
        let change = pointer.setPinned(!pointer.pinned)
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
        probe.frame = NSRect(x: 0, y: 0, width: 372, height: 10)
        probe.layoutSubtreeIfNeeded()
        let fit = probe.fittingSize
        let width = fit.width >= 300 && fit.width < 800 ? fit.width : 372
        let height = fit.height >= 120 && fit.height < 1600 ? fit.height : 560
        return CGSize(width: width, height: height)
    }

    private func currentFrames() -> IslandFrames? {
        guard let screen = IslandLayout.preferredScreen(NSScreen.screens) else { return nil }
        return IslandLayout.frames(screen: screen.frame, visible: screen.visibleFrame,
                                   notch: IslandLayout.notch(on: screen), content: contentSize)
    }

    private func tick() {
        guard let frames = currentFrames(), let panel else { return }
        let token = "\(frames.collapsed.origin.x),\(frames.collapsed.origin.y),\(frames.collapsed.width),\(frames.topInset)"
        if token != screenToken {
            screenToken = token
            apply(expanded: pointer.expanded, animated: false)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        let inside = (pointer.expanded ? frames.hitExpanded : frames.hitCollapsed).contains(mouse)
        let hold = trackingMenus > 0 || NSApp.modalWindow != nil
        switch pointer.update(inside: inside, now: Date(), holdOpen: hold) {
        case .expand: apply(expanded: true, animated: true)
        case .collapse: apply(expanded: false, animated: true)
        case .none: break
        }
    }

    private func apply(expanded: Bool, animated: Bool) {
        guard let panel else { return }
        contentSize = measure()
        guard let frames = currentFrames() else { return }
        let target = expanded ? frames.expanded : frames.collapsed
        if state.topInset != frames.topInset { state.topInset = frames.topInset }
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
