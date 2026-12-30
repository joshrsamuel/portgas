import AppKit
import Observation
import PortgasCore
import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Tab: String, CaseIterable, Identifiable {
        case ports = "Ports"
        case settings = "Settings"
        var id: String { rawValue }
    }

    enum StopState: Equatable {
        /// An app or Docker: waiting for the second click.
        case confirm
        case stopping
        /// Still alive after SIGTERM. Holds exactly what Force Quit may signal.
        case needsForce([StopTarget])
    }

    private(set) var items: [PortItem] = []
    private(set) var hasLoaded = false
    private(set) var launchAtLogin = LaunchAtLogin.isEnabled
    /// Keyed by port so the state follows a server that a wrapper respawns.
    private(set) var stopStates: [UInt16: StopState] = [:]
    /// The header's Stop All is waiting for its second click.
    private(set) var confirmingStopAll = false
    /// Which Stop All confirmation is current, so an old timeout never cancels a newer one.
    private var stopAllRequest = 0
    var renamingID: PortItem.ID?
    var showHidden = false
    /// One highlight shared by the pointer and the arrow keys, like a menu.
    var highlightedID: PortItem.ID?
    /// Briefly set after Copy URL, so the row can confirm it.
    private(set) var copiedID: PortItem.ID?
    var tab: Tab = .ports
    /// Bumped every time the panel opens, so the view can take keyboard focus again.
    private(set) var panelOpenCount = 0
    /// Set by the status controller: closes the panel, as a menu closes after you pick something.
    var dismissPanel: (() -> Void)?

    var prefs: Preferences {
        didSet { if prefs != oldValue { store.save(prefs) } }
    }

    private let store: PreferencesStore
    private var isRefreshing = false

    init(store: PreferencesStore = PreferencesStore()) {
        self.store = store
        self.prefs = store.load()
        Task { await self.refreshLoop() }
    }

    #if DEBUG
    /// Fixed sample data for Xcode Previews: never scans, never touches the user's preferences.
    init(preview items: [PortItem], prefs: Preferences = Preferences(), tab: Tab = .ports,
         showHidden: Bool = false, highlightedID: PortItem.ID? = nil, copiedID: PortItem.ID? = nil,
         renamingID: PortItem.ID? = nil, stopStates: [UInt16: StopState] = [:], launchAtLogin: Bool = true) {
        self.store = PreferencesStore(defaults: UserDefaults(suiteName: "app.portgas.previews")!)
        self.prefs = prefs
        self.items = items
        self.hasLoaded = true
        self.tab = tab
        self.showHidden = showHidden
        self.highlightedID = highlightedID
        self.copiedID = copiedID
        self.renamingID = renamingID
        self.stopStates = stopStates
        self.launchAtLogin = launchAtLogin
    }
    #endif

    // MARK: Derived

    var visibleItems: [PortItem] {
        items.filter { prefs.visibility(for: $0) == .visible }
    }

    /// One hidden row per app or project (per port for "Hide this port"), so rapportd's three ports are one row.
    struct HiddenGroup: Identifiable {
        let id: String
        let reason: HiddenReason
        var items: [PortItem]
        var first: PortItem { items[0] }
        var ports: [UInt16] { Array(Set(items.map(\.port))).sorted() }
    }

    var hiddenGroups: [HiddenGroup] {
        var groups: [String: HiddenGroup] = [:]
        var order: [String] = []
        for item in items {
            guard case .hidden(let reason) = prefs.visibility(for: item) else { continue }
            let key = reason == .port ? "port:\(item.port)" : "\(reason):\(item.identity)"
            if groups[key] == nil {
                groups[key] = HiddenGroup(id: key, reason: reason, items: [])
                order.append(key)
            }
            groups[key]?.items.append(item)
        }
        return order.compactMap { groups[$0] }
            .sorted { name($0.first).localizedStandardCompare(name($1.first)) == .orderedAscending }
    }

    var hiddenCount: Int { items.count - visibleItems.count }

    /// Distinct visible ports. Hidden ports don't count.
    var visiblePortCount: Int { Set(visibleItems.map(\.port)).count }

    func name(_ item: PortItem) -> String { prefs.displayName(for: item) }

    func stopState(_ item: PortItem) -> StopState? { stopStates[item.port] }

    // MARK: Refresh

    private func refreshLoop() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let scanned = await Task.detached(priority: .utility) { PortScanner.scan() }.value
        apply(scanned)
    }

    /// Takes in a fresh scan.
    func apply(_ scanned: [PortItem]) {
        if scanned != items {
            // Rows that come and go animate; a field changing in place doesn't need to.
            let membershipChanged = scanned.map(\.id) != items.map(\.id)
            withMotion(membershipChanged && hasLoaded) { items = scanned }
        }
        hasLoaded = true
        if let id = highlightedID, !visibleItems.contains(where: { $0.id == id }) { highlightedID = nil }
        // A pending confirmation for a port that's gone is meaningless.
        let ports = Set(scanned.map(\.port))
        for (port, state) in stopStates where state == .confirm && !ports.contains(port) {
            stopStates[port] = nil
        }
        if confirmingStopAll && visibleItems.isEmpty { withMotion { confirmingStopAll = false } }
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    // MARK: Actions

    func open(_ item: PortItem) {
        NSWorkspace.shared.open(item.url)
        dismissPanel?()
    }

    func panelWillOpen() {
        tab = .ports
        panelOpenCount += 1
    }

    /// A rename in progress is left as it is, so reopening the panel picks it up where it was.
    func panelDidClose() {
        highlightedID = nil
    }

    func select(_ tab: Tab) { withMotion { self.tab = tab } }

    func copyURL(_ item: PortItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
        withMotion { copiedID = item.id }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if copiedID == item.id { withMotion { copiedID = nil } }
        }
    }

    /// Arrow keys move through visible rows. Returns false at the ends, so nothing else changes.
    func moveHighlight(by step: Int) {
        let ids = visibleItems.map(\.id)
        guard !ids.isEmpty else { return }
        let current = highlightedID.flatMap { ids.firstIndex(of: $0) }
        let next = current.map { min(max($0 + step, 0), ids.count - 1) } ?? (step > 0 ? 0 : ids.count - 1)
        highlightedID = ids[next]
    }

    var highlightedItem: PortItem? {
        highlightedID.flatMap { id in visibleItems.first { $0.id == id } }
    }

    func beginRename(_ item: PortItem) {
        highlightedID = nil
        renamingID = item.id
    }

    func commitRename(_ item: PortItem, to name: String) {
        prefs.rename(item, to: name)
        renamingID = nil
    }

    func cancelRename() { renamingID = nil }

    func hidePort(_ item: PortItem) { withMotion { prefs.hidePort(item) } }

    func alwaysHide(_ item: PortItem) { withMotion { prefs.alwaysHide(item) } }

    func show(_ group: HiddenGroup) {
        withMotion { for item in group.items { prefs.show(item) } }
    }

    func toggleHidden() { withMotion { showHidden.toggle() } }

    func setLaunchAtLogin(_ enabled: Bool) { launchAtLogin = LaunchAtLogin.set(enabled) }

    /// First click on an app or Docker asks for confirmation; everything else stops right away.
    func stop(_ item: PortItem) {
        let port = item.port
        switch stopStates[port] {
        case nil where item.category.needsStopConfirmation:
            withMotion { stopStates[port] = .confirm }
            Task {
                try? await Task.sleep(for: .seconds(4))
                if stopStates[port] == .confirm { withMotion(quick: true) { stopStates[port] = nil } }
            }
        case nil, .confirm?:
            withMotion { stopStates[port] = .stopping }
            Task { await performStop(item) }
        default:
            break
        }
    }

    /// Every visible server is already stopping, so Stop All has nothing left to do.
    var isStoppingAll: Bool {
        !visibleItems.isEmpty && visibleItems.allSatisfy { stopStates[$0.port] == .stopping }
    }

    /// The first click asks, the second stops every visible server at once, apps and Docker included,
    /// since that click was the confirmation. Hidden ones are never touched.
    func stopAll() {
        guard confirmingStopAll else {
            stopAllRequest += 1
            let request = stopAllRequest
            withMotion { confirmingStopAll = true }
            Task {
                try? await Task.sleep(for: .seconds(4))
                if confirmingStopAll && stopAllRequest == request { withMotion(quick: true) { confirmingStopAll = false } }
            }
            return
        }
        withMotion { confirmingStopAll = false }
        var ports: Set<UInt16> = []
        for item in visibleItems where ports.insert(item.port).inserted {
            switch stopStates[item.port] {
            case nil, .confirm?:
                withMotion { stopStates[item.port] = .stopping }
                Task { await performStop(item) }
            default:
                break
            }
        }
    }

    func forceQuit(_ item: PortItem) {
        guard case .needsForce(let targets)? = stopStates[item.port] else { return }
        stopStates[item.port] = .stopping
        Task {
            await Task.detached { Stopper.forceQuit(targets) }.value
            let survivors = await waitForExit(targets, timeout: .seconds(1))
            withMotion { stopStates[item.port] = survivors.isEmpty ? nil : .needsForce(survivors) }
            await refresh()
        }
    }

    private func performStop(_ item: PortItem) async {
        let targets = await Task.detached { () -> [StopTarget] in
            let targets = Stopper.targets(for: item)
            Stopper.terminate(targets)
            return targets
        }.value
        let survivors = await waitForExit(targets, timeout: .seconds(3))
        await refresh()
        let portStillOpen = items.contains { $0.port == item.port }
        withMotion { stopStates[item.port] = (survivors.isEmpty || !portStillOpen) ? nil : .needsForce(survivors) }
    }

    /// Polls until every target has exited or the timeout passes. Returns the ones still running.
    private func waitForExit(_ targets: [StopTarget], timeout: Duration) async -> [StopTarget] {
        let deadline = ContinuousClock.now + timeout
        while true {
            let survivors = await Task.detached { Stopper.survivors(of: targets) }.value
            if survivors.isEmpty || ContinuousClock.now >= deadline { return survivors }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

/// The panel's one motion curve: critically damped, no bounce (nothing here is flung).
/// The panel window follows the same spring when it resizes, so the two never drift apart.
enum Motion {
    static let duration: Double = 0.28

    /// A strong ease-out, for the short fades and slides: it lands almost at once, then settles.
    static func easeOut(_ duration: Double) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }

    /// Keyboard actions repeat, so nothing they change animates: not the panel, not the window behind it.
    /// The window resizes a moment after the content does, so the instant state outlives the key press briefly.
    @MainActor private static var instantUntil: CFTimeInterval = 0
    @MainActor static var isInstant: Bool { CACurrentMediaTime() < instantUntil }

    /// Runs a keyboard action with every animation off. Returns whether the key was handled;
    /// an ignored key leaves the next animation alone.
    @MainActor static func instantly(_ body: () -> Bool) -> Bool {
        let previous = instantUntil
        instantUntil = CACurrentMediaTime() + 0.2
        var transaction = Transaction()
        transaction.disablesAnimations = true
        let handled = withTransaction(transaction, body)
        if !handled { instantUntil = previous }
        return handled
    }
}

/// With Reduce Motion on, or during a keyboard action, changes still happen, just without movement.
/// `quick` is for the app answering on its own (a confirmation timing out): short, not the full spring.
@MainActor
func withMotion(_ animated: Bool = true, quick: Bool = false, _ body: () -> Void) {
    if animated && !Motion.isInstant && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        withAnimation(quick ? Motion.easeOut(0.15) : .smooth(duration: Motion.duration), body)
    } else {
        body()
    }
}
