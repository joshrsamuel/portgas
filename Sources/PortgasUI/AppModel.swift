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
    /// The last scan failed (lsof missing or not answering). The list shown is the last good one.
    private(set) var scanFailed = false
    private(set) var launchAtLogin = LaunchAtLogin.isEnabled
    /// Launch at Login is waiting for the user to allow it in System Settings.
    private(set) var launchNeedsApproval = LaunchAtLogin.needsApproval
    /// Check GitHub every few hours for a newer version.
    private(set) var checksForUpdates: Bool
    /// A newer release than this one, shown in Settings.
    private(set) var availableUpdate: Release?
    /// Keyed by `stopKey`: port and project, so the state follows a server that a wrapper respawns,
    /// and two servers on one port never share it.
    private(set) var stopStates: [String: StopState] = [:]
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
    /// Bumped when the arrow keys move the highlight, so the list scrolls to it (the pointer doesn't scroll).
    private(set) var keyboardMoves = 0
    /// When rows last came or went, so a click that lands on a row that just slid under the pointer is ignored.
    private var rowsMovedAt: CFTimeInterval = 0
    /// Set by the status controller: closes the panel, as a menu closes after you pick something.
    var dismissPanel: (() -> Void)?

    var prefs: Preferences {
        didSet { if prefs != oldValue { store.save(prefs) } }
    }

    private let store: PreferencesStore
    private let updates: UpdateStore
    private var updateCheck: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var loop: Task<Void, Never>?
    private var panelOpen = false
    /// The display is asleep, the screen is locked or another user is active: nobody can see the list.
    private var paused = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    init(store: PreferencesStore = PreferencesStore(), updates: UpdateStore = UpdateStore()) {
        self.store = store
        self.prefs = store.load()
        self.updates = updates
        self.checksForUpdates = updates.enabled
        // Forgotten once it's installed.
        self.availableUpdate = updates.enabled
            ? updates.available.flatMap { UpdateCheck.isVersion($0.version, newerThan: Self.version) ? $0 : nil }
            : nil
        observePause()
        restartLoop()
    }

    #if DEBUG
    /// Fixed sample data for Xcode Previews: never scans, never touches the user's preferences.
    init(preview items: [PortItem], prefs: Preferences = Preferences(), tab: Tab = .ports,
         showHidden: Bool = false, highlightedID: PortItem.ID? = nil, copiedID: PortItem.ID? = nil,
         renamingID: PortItem.ID? = nil, stopStates: [String: StopState] = [:], launchAtLogin: Bool = true,
         availableUpdate: Release? = nil) {
        let previews = UserDefaults(suiteName: "app.portgas.previews")!
        self.store = PreferencesStore(defaults: previews)
        self.updates = UpdateStore(defaults: previews)
        self.checksForUpdates = true
        self.availableUpdate = availableUpdate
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

    /// One hidden row per app or project (per project and port for "Hide This Port"), so rapportd's three
    /// ports are one row.
    struct HiddenGroup: Identifiable {
        let id: String
        let reason: HiddenReason
        var items: [PortItem]
        var first: PortItem { items[0] }
        /// Everything but a single hidden port is hidden as a whole project or app.
        func name(_ prefs: Preferences) -> String {
            reason == .port ? prefs.displayName(for: first) : prefs.projectName(for: first)
        }
        var ports: [UInt16] { Array(Set(items.map(\.port))).sorted() }
    }

    var hiddenGroups: [HiddenGroup] {
        var groups: [String: HiddenGroup] = [:]
        var order: [String] = []
        for item in items {
            guard case .hidden(let reason) = prefs.visibility(for: item) else { continue }
            // A hide saved before hides knew their project covers every server on the port: one row for them.
            let key = reason != .port ? "\(reason):\(item.identity)"
                : prefs.hiddenPortKeys.contains(Preferences.portKey(item)) ? Preferences.portKey(item) : "port:\(item.port)"
            if groups[key] == nil {
                groups[key] = HiddenGroup(id: key, reason: reason, items: [])
                order.append(key)
            }
            groups[key]?.items.append(item)
        }
        return order.compactMap { groups[$0] }
            .sorted { $0.name(prefs).localizedStandardCompare($1.name(prefs)) == .orderedAscending }
    }

    var hiddenCount: Int { items.count - visibleItems.count }

    /// Distinct visible ports. Hidden ports don't count.
    var visiblePortCount: Int { Set(visibleItems.map(\.port)).count }

    func name(_ item: PortItem) -> String { prefs.displayName(for: item) }

    func iconColor(_ item: PortItem) -> IconColor { prefs.iconColor(for: item) }

    static func stopKey(_ item: PortItem) -> String { "\(item.port) \(item.identity)" }

    func stopState(_ item: PortItem) -> StopState? { stopStates[Self.stopKey(item)] }

    // MARK: Refresh

    /// Every 3 seconds while the panel is open, every 15 while it's closed (only the menu bar count
    /// shows then), and not at all while nobody can see the screen.
    private func restartLoop() {
        loop?.cancel()
        loop = nil
        guard !paused else { return }
        loop = Task {
            while !Task.isCancelled {
                await refresh()
                let open = panelOpen
                try? await Task.sleep(for: .seconds(open ? 3 : 15), tolerance: .seconds(open ? 0.5 : 5))
            }
        }
    }

    private func observePause() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let events: [(NotificationCenter, Notification.Name, Bool)] = [
            (workspace, NSWorkspace.screensDidSleepNotification, true),
            (workspace, NSWorkspace.screensDidWakeNotification, false),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, true),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, false),
            (distributed, Notification.Name("com.apple.screenIsLocked"), true),
            (distributed, Notification.Name("com.apple.screenIsUnlocked"), false),
        ]
        for (center, name, pause) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setPaused(pause) }
            }
            observers.append((center, token))
        }
    }

    private func setPaused(_ pause: Bool) {
        guard pause != paused else { return }
        paused = pause
        restartLoop()
    }

    /// Scans now. If a scan is already running, waits for it and scans again, so a caller that just
    /// stopped something always sees the result; callers that arrive together share that second scan.
    func refresh() async {
        if let running = scanTask {
            await running.value
            if let newer = scanTask, newer != running {
                await newer.value
                return
            }
        }
        let task = Task {
            let scanned = await Task.detached(priority: .utility) { PortScanner.scan() }.value
            apply(scanned)
        }
        scanTask = task
        await task.value
        if scanTask == task { scanTask = nil }
    }

    /// Takes in a fresh scan. `nil` means the scan failed: the last list stays, marked out of date.
    func apply(_ result: [PortItem]?) {
        guard let scanned = result else {
            scanFailed = true
            hasLoaded = true
            return
        }
        scanFailed = false
        if scanned != items {
            // Rows that come and go animate; a field changing in place doesn't need to.
            let membershipChanged = scanned.map(\.id) != items.map(\.id)
            if membershipChanged && hasLoaded { rowsMovedAt = CACurrentMediaTime() }
            withMotion(membershipChanged && hasLoaded) { items = scanned }
        }
        // Only writes when something new turns up, so most refreshes don't save anything.
        var updated = prefs
        updated.assignColors(to: scanned)
        if updated != prefs { prefs = updated }
        hasLoaded = true
        if let id = highlightedID, !visibleItems.contains(where: { $0.id == id }) { highlightedID = nil }
        // A rename whose row went away (a restart gives it a new pid) would otherwise hold the keyboard.
        if let id = renamingID, !scanned.contains(where: { $0.id == id }) { renamingID = nil }
        // A confirmation or a Force Quit for a server that's gone, or whose processes have all exited
        // since, is meaningless. One still stopping settles itself.
        let keys = Set(scanned.map(Self.stopKey))
        for (key, state) in stopStates {
            switch state {
            case .confirm where !keys.contains(key):
                stopStates[key] = nil
            case .needsForce(let targets) where !keys.contains(key) || Stopper.survivors(of: targets).isEmpty:
                withMotion { stopStates[key] = nil }
            default:
                break
            }
        }
        if confirmingStopAll && visibleItems.isEmpty { withMotion { confirmingStopAll = false } }
    }

    /// True just after rows came or went: a click now may have landed on a row that slid under the pointer.
    var rowsJustMoved: Bool { CACurrentMediaTime() - rowsMovedAt < 0.4 }

    // MARK: Actions

    func open(_ item: PortItem) {
        NSWorkspace.shared.open(item.url)
        dismissPanel?()
    }

    /// Scans at once, then every 3 seconds while open.
    func panelWillOpen() {
        tab = .ports
        panelOpenCount += 1
        panelOpen = true
        refreshLaunchAtLogin()
        restartLoop()
        checkForUpdatesIfDue()
    }

    /// Closing cancels a rename or a confirmation in progress, as a menu forgets what you were doing in it.
    func panelDidClose() {
        highlightedID = nil
        renamingID = nil
        stopStates = stopStates.filter { $0.value != .confirm }
        panelOpen = false
    }

    func select(_ tab: Tab) {
        renamingID = nil
        withMotion { self.tab = tab }
    }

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
        keyboardMoves += 1
    }

    var highlightedItem: PortItem? {
        highlightedID.flatMap { id in visibleItems.first { $0.id == id } }
    }

    func beginRename(_ item: PortItem) {
        cancelStop(item)
        renamingID = item.id
    }

    func commitRename(_ item: PortItem, to name: String) {
        prefs.rename(item, to: name, among: items)
        renamingID = nil
    }

    func cancelRename() { renamingID = nil }

    /// `nil` goes back to the automatic colour.
    func setIconColor(_ color: IconColor?, for item: PortItem) {
        withMotion { prefs.setIconColor(color, for: item, among: items) }
    }

    func hidePort(_ item: PortItem) { withMotion { prefs.hidePort(item) } }

    func alwaysHide(_ item: PortItem) { withMotion { prefs.alwaysHide(item) } }

    func show(_ group: HiddenGroup) {
        withMotion { for item in group.items { prefs.show(item) } }
    }

    func toggleHidden() { withMotion { showHidden.toggle() } }

    func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLogin.set(enabled)
        refreshLaunchAtLogin()
    }

    private func refreshLaunchAtLogin() {
        launchAtLogin = LaunchAtLogin.isEnabled
        launchNeedsApproval = LaunchAtLogin.needsApproval
    }

    // MARK: Updates

    /// Turning checks on checks right away; turning them off forgets what was found.
    func setChecksForUpdates(_ enabled: Bool) {
        updates.enabled = enabled
        checksForUpdates = enabled
        if enabled {
            checkForUpdatesIfDue(force: true)
        } else {
            updateCheck?.cancel()
            updateCheck = nil
            updates.available = nil
            withMotion { availableUpdate = nil }
        }
    }

    func downloadUpdate() {
        guard let availableUpdate else { return }
        NSWorkspace.shared.open(availableUpdate.url)
        dismissPanel?()
    }

    /// Runs when the panel opens, so a Mac nobody's looking at never goes online for it.
    private func checkForUpdatesIfDue(force: Bool = false) {
        guard checksForUpdates, updateCheck == nil,
              force || UpdateCheck.isDue(lastChecked: updates.lastChecked, failed: updates.lastCheckFailed) else { return }
        updates.lastChecked = Date()
        updates.lastCheckFailed = false
        updateCheck = Task {
            defer { updateCheck = nil }
            do {
                let found = try await UpdateCheck.fetch(current: Self.version)
                guard !Task.isCancelled, checksForUpdates else { return }
                updates.available = found
                withMotion { availableUpdate = found }
            } catch {
                // A cancelled check didn't fail, and another may already have started.
                if !Task.isCancelled { updates.lastCheckFailed = true }
            }
        }
    }

    /// First click on an app, Docker or ssh asks for confirmation; everything else stops right away.
    func stop(_ item: PortItem) {
        let key = Self.stopKey(item)
        switch stopStates[key] {
        case nil where item.needsStopConfirmation:
            // The row asks in place, with Cancel beside the button, so it waits for an answer.
            withMotion { stopStates[key] = .confirm }
        case nil, .confirm?:
            withMotion { stopStates[key] = .stopping }
            Task { await performStop(item) }
        default:
            break
        }
    }

    /// Cancel on a row's confirmation.
    func cancelStop(_ item: PortItem) {
        let key = Self.stopKey(item)
        if stopStates[key] == .confirm { withMotion { stopStates[key] = nil } }
    }

    /// A click on the panel's background answers "no" to whatever is asking, Stop All or a row's Stop,
    /// as clicking away from a confirmation does everywhere else.
    func cancelConfirmations() {
        if confirmingStopAll { withMotion { confirmingStopAll = false } }
        if stopStates.values.contains(.confirm) {
            withMotion { stopStates = stopStates.filter { $0.value != .confirm } }
        }
    }

    /// Every visible server is already stopping, so Stop All has nothing left to do.
    var isStoppingAll: Bool {
        !visibleItems.isEmpty && visibleItems.allSatisfy { stopState($0) == .stopping }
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
                if confirmingStopAll && stopAllRequest == request { withMotion { confirmingStopAll = false } }
            }
            return
        }
        withMotion { confirmingStopAll = false }
        var keys: Set<String> = []
        for item in visibleItems where keys.insert(Self.stopKey(item)).inserted {
            switch stopStates[Self.stopKey(item)] {
            case nil, .confirm?:
                withMotion { stopStates[Self.stopKey(item)] = .stopping }
                Task { await performStop(item) }
            default:
                break
            }
        }
    }

    func forceQuit(_ item: PortItem) {
        let key = Self.stopKey(item)
        guard case .needsForce(let targets)? = stopStates[key] else { return }
        stopStates[key] = .stopping
        Task {
            await Task.detached { Stopper.forceQuit(targets) }.value
            let survivors = await waitForExit(targets, timeout: .seconds(1))
            withMotion { stopStates[key] = survivors.isEmpty ? nil : .needsForce(survivors) }
            await refresh()
        }
    }

    private func performStop(_ item: PortItem) async {
        let key = Self.stopKey(item)
        let others = items
        let targets = await Task.detached { () -> [StopTarget] in
            let targets = Stopper.targets(for: item, among: others)
            Stopper.terminate(targets)
            return targets
        }.value
        let survivors = await waitForExit(targets, timeout: .seconds(3))
        await refresh()
        let stillListening = items.contains { Self.stopKey($0) == key }
        withMotion { stopStates[key] = (survivors.isEmpty || !stillListening) ? nil : .needsForce(survivors) }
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
@MainActor
func withMotion(_ animated: Bool = true, _ body: () -> Void) {
    if animated && !Motion.isInstant && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        withAnimation(.smooth(duration: Motion.duration), body)
    } else {
        body()
    }
}
