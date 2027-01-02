import AppKit
import Combine
import ShelfSession

struct ShelfPlan: Equatable {
    let hidden: Set<String>
    let allowed: Set<String>

    static func eligible(_ id: String) -> Bool {
        let key = id.lowercased()
        return key.contains(".") && !key.hasPrefix("com.apple.") &&
            key != "tech.stardream.stardash" && key != Bundle.main.bundleIdentifier?.lowercased()
    }

    init(running: Set<String>, selected: Set<String>, available: Set<String>) {
        hidden = running.intersection(selected).intersection(available).filter(Self.eligible)
        let own = Bundle.main.bundleIdentifier ?? "tech.stardream.StarDash"
        allowed = running.union([own, "tech.stardream.StarDash"]).subtracting(hidden)
    }
}

final class MenuShelf: ObservableObject {
    @Published private(set) var trusted = false
    @Published private(set) var scanning = false
    @Published private(set) var icons = [ShelfIcon]()
    @Published private(set) var selected: Set<String>
    @Published private(set) var hidden = Set<String>()
    @Published private(set) var verifying = Set<String>()
    @Published private(set) var hideOriginals: Bool
    @Published var message: String?
    private(set) var interaction: ShelfInteraction?
    var opening: Bool { interaction != nil }

    func beginInteraction(_ action: ShelfInteraction) {
        interaction = action
        // A slow or unresponsive AX provider must not hold the island indefinitely.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self, weak action] in
            guard let self, let action, self.interaction === action, action.menu == nil else { return }
            self.message = "应用响应超时，请重试。"
            self.finishInteraction(action)
        }
    }

    func finishInteraction(_ action: ShelfInteraction) {
        guard interaction === action else { return }
        interaction = nil
        if refreshPending { refresh() }
    }
    var managing = false
    let supported = SDShelfSession.supported()
    let loadItems: (pid_t) -> [AXUIElement]
    private let defaults: UserDefaults
    private let worker = DispatchQueue(label: "StarDash.shelf.scan", qos: .utility)
    private var timer: Timer?
    private var stopped = false
    private var session: SDShelfSession?
    private var pending: SDShelfSession?
    private var seen = Set<String>()
    private var plan: ShelfPlan?
    private var activePIDs = Set<pid_t>()
    private var generation = 0
    private var refreshPending = false

    init(defaults: UserDefaults, loadItems: @escaping (pid_t) -> [AXUIElement] = ShelfAX.items) {
        self.loadItems = loadItems
        self.defaults = defaults
        let initial = Set((defaults.stringArray(forKey: "shelfSelection") ?? []).filter(ShelfPlan.eligible))
        selected = initial
        hideOriginals = supported && (defaults.object(forKey: "shelfHideOriginals") as? Bool ?? initial.isEmpty)
    }

    var collected: [ShelfIcon] { icons.filter { selected.contains($0.bundle) } }

    func start() {
        if !selected.isEmpty { refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            guard let self, self.managing || !self.selected.isEmpty else { return }
            self.refresh()
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(appChanged), name: name, object: nil)
        }
    }

    @objc private func appChanged() {
        guard managing || !selected.isEmpty else { return }
        // A new app may publish its menu extras after the launch notification.
        if session != nil { refresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }
    }

    func stop() {
        stopped = true
        interaction?.menu?.cancelTracking()
        interaction = nil
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        releaseSession()
    }

    func refresh() {
        guard !stopped else { return }
        guard !opening, !scanning, verifying.isEmpty else { refreshPending = true; return }
        refreshPending = false
        let trust = AXIsProcessTrusted()
        if trusted != trust { trusted = trust }
        guard trust else {
            releaseSession()
            if !icons.isEmpty { icons = [] }
            return
        }
        let running = NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier, ShelfPlan.eligible(id), !app.isTerminated else { return false }
            return self.managing || self.selected.contains(id)
        }
        let ids = running.map(\.processIdentifier)
        let stamp = generation
        scanning = true
        let loadItems = self.loadItems
        worker.async { [weak self] in
            let lock = NSLock()
            var items = [pid_t: [AXUIElement]]()
            DispatchQueue.concurrentPerform(iterations: ids.count) { i in
                let entries = loadItems(ids[i])
                lock.withLock { items[ids[i]] = entries }
            }
            let result = items
            DispatchQueue.main.async {
                guard let self, !self.stopped else { return }
                self.scanning = false
                if self.generation == stamp && !self.opening {
                    self.update(running, items: result)
                }
                if self.refreshPending { self.refresh() }
            }
        }
    }

    private func update(_ running: [NSRunningApplication], items: [pid_t: [AXUIElement]]) {
        var current = [ShelfIcon]()
        for app in running where !app.isTerminated {
            guard let id = app.bundleIdentifier else { continue }
            let pid = app.processIdentifier
            let entries = items[pid] ?? []
            if entries.isEmpty {
                // Hiding can remove AXExtrasMenuBar itself. Releasing the restriction
                // to rediscover it would cause a hide/show loop on every scan.
                if selected.contains(id) && hidden.contains(id) {
                    current += icons.filter { $0.matches(app) }
                }
                continue
            }
            for (index, entry) in entries.enumerated() {
                let name = (app.localizedName ?? id) + (entries.count > 1 ? " · \(index + 1)" : "")
                current.append(ShelfIcon(bundle: id, pid: pid, index: index, name: name,
                                         image: app.icon ?? .starDashMark, app: app, entry: entry))
            }
        }
        current.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !icons.elementsEqual(current, by: { $0.id == $1.id && CFEqual($0.entry, $1.entry) }) {
            icons = current
        }
        applySelection()
    }

    func toggle(_ id: String) {
        guard !stopped, ShelfPlan.eligible(id), verifying.isEmpty else { return }
        if selected.contains(id) { selected.remove(id) }
        else if trusted && icons.contains(where: { $0.bundle == id }) { selected.insert(id) }
        else { return }
        save()
    }

    func setHiding(_ enabled: Bool) {
        hideOriginals = supported && enabled
        save()
    }

    func restoreAll() {
        selected = []
        save()
    }

    private func save() {
        generation += 1
        message = nil
        defaults.set(selected.sorted(), forKey: "shelfSelection")
        defaults.set(hideOriginals, forKey: "shelfHideOriginals")
        applySelection()
        if scanning { refreshPending = true }
    }

    private func releaseSession() {
        pending?.end()
        pending = nil
        session?.end()
        session = nil
        plan = nil
        activePIDs = []
        seen.removeAll()
        if !verifying.isEmpty { verifying = [] }
        if !hidden.isEmpty { hidden = [] }
    }

    private func applySelection() {
        guard !stopped, trusted, hideOriginals, !selected.isEmpty, AXIsProcessTrusted() else {
            releaseSession()
            return
        }
        // Preserve other apps across transient NSWorkspace lists and relaunches.
        seen.formUnion(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let next = ShelfPlan(running: seen, selected: selected, available: Set(icons.map(\.bundle)))
        guard !next.hidden.isEmpty else { releaseSession(); return }
        let targets = Set(icons.filter { next.hidden.contains($0.bundle) }.map(\.pid))
        guard next != plan || targets != activePIDs else {
            // The server can discard its assertion independently (e.g. after wake).
            if let session, verifying.isEmpty {
                worker.async { [weak self, weak session] in
                    let visible = ShelfAX.visiblePIDs()
                    DispatchQueue.main.async {
                        guard let self, let session, self.session === session else { return }
                        guard self.pending == nil, self.verifying.isEmpty else { return }
                        if visible?.isDisjoint(with: targets) != true { self.failOpen() }
                    }
                }
            }
            return
        }
        activePIDs = targets
        let request = SDShelfSession()
        // Keep the previous request active until the replacement is accepted.
        // Dropping it first restores every icon and makes the whole bar flash.
        pending = request
        plan = next
        verifying = next.hidden
        // Never leave a request active if the server does not confirm activation.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self, weak request] in
            guard let self, let request, (self.pending === request || self.session === request), !self.verifying.isEmpty else { return }
            self.failOpen()
        }
        worker.async { [weak self, weak request] in
            let before = ShelfAX.visiblePIDs()
            DispatchQueue.main.async {
                guard let self, let request, self.pending === request else { return }
                guard let before, AXIsProcessTrusted() else { self.failOpen(); return }
                let started = request.begin(withVisibleApps: next.allowed.sorted()) { [weak self, weak request] ok in
                    guard let self, let request, self.pending === request else { return }
                    guard ok else { self.failOpen(); return }
                    self.session?.end()
                    self.session = request
                    self.pending = nil
                    self.verify(request, previous: before.subtracting(targets), targets: targets)
                }
                if !started { self.failOpen() }
            }
        }
    }

    private func verify(_ request: SDShelfSession, previous: Set<pid_t>, targets: Set<pid_t>) {
        // The activation reply can arrive well before the menu bar animation finishes.
        worker.asyncAfter(deadline: .now() + 0.45) { [weak self, weak request] in
            let visible = ShelfAX.visiblePIDs()
            DispatchQueue.main.async {
                guard let self, let request, self.session === request else { return }
                guard AXIsProcessTrusted() else { self.failOpen(); return }
                if let visible, previous.subtracting(visible).contains(where: {
                    NSRunningApplication(processIdentifier: $0)?.isTerminated == false
                }) {
                    self.failOpen()
                    return
                }
                guard let visible, targets.isDisjoint(with: visible) else {
                    // The request deadline above bounds retries, including an unresponsive agent.
                    self.verify(request, previous: previous, targets: targets)
                    return
                }
                self.hidden = self.verifying
                self.verifying = []
                if self.refreshPending { self.refresh() }
            }
        }
    }

    private func failOpen() {
        releaseSession()
        message = "未能确认收纳，已恢复菜单栏。可重新开启「收起原图标」重试。"
        hideOriginals = false
        defaults.set(false, forKey: "shelfHideOriginals")
    }

    func press(_ target: AXUIElement, icon: ShelfIcon, popover: Bool) {
        ShelfAX.queue.async { [weak self] in
            var owner: pid_t = 0
            guard AXUIElementGetPid(target, &owner) == .success, owner == icon.pid,
                  icon.matches(NSRunningApplication(processIdentifier: owner)) else { return }
            let result = ShelfAX.press(target)
            guard result != .success, result != .cannotComplete else { return }
            DispatchQueue.main.async {
                self?.message = popover ? "应用未提供标准菜单，可在管理中恢复图标。" : "菜单已变化，请重新打开。"
            }
        }
    }
}
