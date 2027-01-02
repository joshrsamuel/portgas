import PortgasCore
import SwiftUI

/// The panel under the menu bar flame: capsule tabs on top, then Ports (servers and what's hidden)
/// or Settings. The panel window is the material; nothing in here adds another layer of glass.
struct MenuContent: View {
    @Bindable var model: AppModel
    @FocusState private var panelFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ZStack(alignment: .top) {
                switch model.tab {
                case .ports:
                    PortsPage(model: model)
                        .transition(PageSwap(slide: -14))
                case .settings:
                    SettingsPage(model: model)
                        .transition(PageSwap(slide: 14))
                }
            }
        }
        .padding(Metrics.inset)
        .frame(width: Metrics.width)
        .focusable()
        .focusEffectDisabled()
        .focused($panelFocused)
        .onKeyPress(phases: [.down, .repeat], action: handleKey)
        .onAppear { panelFocused = true }
        .onChange(of: model.panelOpenCount) { panelFocused = true }
        // The name field takes the keyboard while renaming; take it back so the arrow keys keep working.
        .onChange(of: model.renamingID) { _, renaming in if renaming == nil { panelFocused = true } }
        // Tooltips are drawn over everything in the panel, and forgotten each time it opens.
        .tipLayer()
        .environment(\.tipEpoch, model.panelOpenCount)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            TabSwitcher(model: model)
            Spacer()
            // Nothing until the first scan is in, so it never says "Nothing running" while it's still looking.
            if model.tab == .ports && model.hasLoaded {
                HStack(spacing: 8) {
                    Text(summary)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .tip(model.scanFailed ? "lsof didn't answer. Trying again." : nil)
                    if model.visiblePortCount > 0 {
                        StopAllButton(model: model)
                            .transition(.opacity)
                    }
                }
                // It belongs to the Ports page, so it leaves and arrives with it.
                .transition(PageSwap(slide: 0))
            }
        }
        // The tab pill's outer edge sits as far from the panel corner as a row highlight does.
        .padding(.leading, 2)
        .padding(.trailing, Metrics.rowPadding)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var summary: String {
        if model.scanFailed { return "Out of date" }
        return switch model.visiblePortCount {
        case 0: "Nothing running"
        case 1: "1 running"
        case let count: "\(count) running"
        }
    }

    // MARK: Keyboard

    /// ↑↓ move, ↩ opens, ⌘C copies the URL, ⌘R renames, ⌘H hides the port, ⌘⌫ stops, ⌘1 / ⌘, switch tabs, ⌘Q quits. Escape closes.
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        Motion.instantly { respond(to: press) == .handled } ? .handled : .ignored
    }

    private func respond(to press: KeyPress) -> KeyPress.Result {
        guard model.renamingID == nil else { return .ignored }
        // Only the arrows repeat while held. A held ⌘⌫ must never answer its own "Quit Docker?".
        if press.phase == .repeat && press.key != .downArrow && press.key != .upArrow { return .handled }
        if press.modifiers.contains(.command) {
            switch press.characters {
            case "q": NSApplication.shared.terminate(nil); return .handled
            case ",", "2": model.select(.settings); return .handled
            case "1": model.select(.ports); return .handled
            default: break
            }
        }
        guard model.tab == .ports else { return .ignored }
        switch press.key {
        case .downArrow:
            model.moveHighlight(by: 1)
            return .handled
        case .upArrow:
            model.moveHighlight(by: -1)
            return .handled
        case .return:
            guard let item = model.highlightedItem else { return .ignored }
            model.open(item)
            return .handled
        default:
            break
        }
        guard press.modifiers.contains(.command), let item = model.highlightedItem else { return .ignored }
        if press.characters == "c" {
            model.copyURL(item)
            return .handled
        }
        if press.characters == "r" {
            model.beginRename(item)
            return .handled
        }
        if press.characters == "h" {
            model.hidePort(item)
            return .handled
        }
        // The Delete key types U+007F, but `.delete` is U+0008.
        if press.key == .delete || press.key == .deleteForward || press.key.character == "\u{7F}" {
            // As for a click on Stop: rows that just moved may have put a different one under the pointer.
            if !model.rowsJustMoved { model.stop(item) }
            return .handled
        }
        return .ignored
    }
}

// MARK: - Ports

struct PortsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        let items = model.visibleItems
        VStack(spacing: 0) {
            if model.hasLoaded && items.isEmpty {
                EmptyState(failed: model.scanFailed)
            } else {
                Scrolling(count: items.count, rowHeight: 44, maxRows: 8,
                          scrollTarget: model.highlightedID, scrollTrigger: model.keyboardMoves) {
                    ForEach(items) { item in
                        PortRow(item: item, model: model)
                            .transition(RowFold())
                    }
                }
            }
            if model.hiddenCount > 0 {
                Divider()
                    .padding(.horizontal, Metrics.rowPadding)
                    .padding(.vertical, 5)
                HiddenSection(model: model)
            }
        }
    }
}

// MARK: - Settings

struct SettingsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingToggle(title: "Launch at Login",
                          subtitle: model.launchNeedsApproval
                              ? "Allow Portgas in System Settings › Login Items."
                              : "Start Portgas when you log in to your Mac.",
                          isOn: model.launchAtLogin,
                          value: model.launchNeedsApproval && !model.launchAtLogin ? "Waiting for approval in System Settings" : nil) {
                model.setLaunchAtLogin(!model.launchAtLogin)
            }
            SettingToggle(title: "Check for Updates",
                          subtitle: "Asks GitHub for a new version a few times a day.",
                          isOn: model.checksForUpdates) {
                model.setChecksForUpdates(!model.checksForUpdates)
            }

            Divider()
                .padding(.horizontal, Metrics.rowPadding)
                .padding(.vertical, 5)

            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Portgas").font(.system(size: 13, weight: .semibold))
                    Text(model.availableUpdate.map { "Version \($0.version) is available" } ?? "Version \(AppModel.version)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
                Spacer()
                if model.availableUpdate != nil {
                    CapsuleButton(title: "Download", prominent: true, tint: .accentColor) { model.downloadUpdate() }
                        .tip("Open the release on GitHub")
                        .transition(.opacity)
                }
                CapsuleButton(title: "Quit") { NSApplication.shared.terminate(nil) }
                    .tip("Quit Portgas  ⌘Q")
            }
            .padding(.horizontal, Metrics.rowPadding)
            .frame(minHeight: 44)
        }
    }
}

/// A setting with a short explanation under it and a switch. The whole row is the control.
private struct SettingToggle: View {
    let title: String
    let subtitle: String
    let isOn: Bool
    /// What VoiceOver says instead of On or Off.
    var value: String?
    let action: () -> Void

    var body: some View {
        MenuRow(height: 36, action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(title, isOn: .constant(isOn))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? (isOn ? "On" : "Off"))
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - Hidden

/// "Hidden", collapsed by default, like Wi-Fi's Other Networks.
struct HiddenSection: View {
    @Bindable var model: AppModel

    var body: some View {
        let groups = model.hiddenGroups
        VStack(spacing: 0) {
            MenuRow(action: model.toggleHidden) {
                Text("Hidden")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(model.hiddenCount)")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    // Moves with its row when servers above come or go; without it the number jumps ahead.
                    .geometryGroup()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(model.showHidden ? 90 : 0))
            }
            .accessibilityLabel("\(model.hiddenCount) hidden")
            .accessibilityValue(model.showHidden ? "Expanded" : "Collapsed")
            .accessibilityHint(model.showHidden ? "Collapses the list" : "Shows what's hidden")

            if model.showHidden {
                Scrolling(count: groups.count, rowHeight: 36, maxRows: 7) {
                    ForEach(groups) { group in
                        HiddenRow(group: group, model: model)
                            .transition(RowFold())
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

struct HiddenRow: View {
    let group: AppModel.HiddenGroup
    @Bindable var model: AppModel
    @ViewState private var hovering = false

    private var name: String { group.name(model.prefs) }

    var body: some View {
        HStack(spacing: 10) {
            ItemIcon(item: group.first, color: model.iconColor(group.first), size: Metrics.smallIconSize, muted: !hovering)
                // Timed with the Show button, and with a server row's controls.
                .animation(Motion.easeOut(hovering ? 0.15 : 0.1), value: hovering)
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: "\(group.reason.label) · \(group.ports.map { ":\($0)" }.joined(separator: " "))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            CapsuleButton(title: "Show") { model.show(group) }
                .hoverReveal(hovering)
                .accessibilityLabel("Show \(name)")
        }
        .padding(.horizontal, Metrics.rowPadding)
        .frame(minHeight: 36)
        .background(RowHighlight(active: hovering))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Show") { model.show(group) }
            Divider()
            ForEach(group.ports, id: \.self) { port in
                if let item = group.items.first(where: { $0.port == port }) {
                    Button(group.ports.count > 1 ? "Open :\(port) in Browser" : "Open in Browser") { model.open(item) }
                }
            }
            if group.ports.count == 1 {
                Button("Copy URL") { model.copyURL(group.first) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Show") { model.show(group) }
    }
}

// MARK: - Pieces

/// Stops every visible server. The first click turns it into a red confirmation in place, like a row's
/// Stop for an app; it goes back on its own after a few seconds.
private struct StopAllButton: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack(alignment: .trailing) {
            if model.confirmingStopAll {
                CapsuleButton(title: "Stop All", prominent: true) { model.stopAll() }
                    .tip("Click again to stop all")
                    .accessibilityLabel("Confirm stopping all servers")
                    .transition(ControlSwap())
            } else {
                IconButton(systemImage: "stop.fill", iconSize: 8, destructive: true) { model.stopAll() }
                    .tip("Stop all")
                    .accessibilityLabel("Stop all servers")
                    .transition(ControlSwap())
            }
        }
        .disabled(model.isStoppingAll)
    }
}

private struct EmptyState: View {
    /// The scan failed, so there may well be servers running: say so instead of "none".
    var failed = false

    var body: some View {
        VStack(spacing: 6) {
            FruitSilhouette()
                .fill(.tertiary)
                .frame(width: 24, height: 24)
                .padding(.bottom, 2)
            Text(failed ? "Can't List Ports" : "No Servers Running")
                .font(.system(size: 13, weight: .semibold))
            Text(failed ? "lsof didn't answer. Trying again." : "Start a dev server and it shows up here.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .accessibilityElement(children: .combine)
    }
}

/// Always a scroll view, sized to its rows until there are more than `maxRows`, then scrollable.
/// Never switching between a stack and a scroll view means crossing the limit doesn't rebuild the rows.
/// Each time `scrollTrigger` changes, it scrolls just enough to show the row `scrollTarget`.
private struct Scrolling<Content: View>: View {
    let count: Int
    let rowHeight: CGFloat
    let maxRows: Int
    var scrollTarget: String? = nil
    var scrollTrigger = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        let scrolls = count > maxRows
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) { content() }
            }
            .scrollDisabled(!scrolls)
            .scrollIndicators(scrolls ? .automatic : .never)
            .scrollBounceBehavior(.basedOnSize)
            // Half a row past the edge when it scrolls, so it's obvious there's more.
            .frame(height: rowHeight * (scrolls ? CGFloat(maxRows) + 0.5 : CGFloat(count)))
            .onChange(of: scrollTrigger) {
                if scrolls, let scrollTarget { proxy.scrollTo(scrollTarget) }
            }
        }
    }
}

/// Switching tabs. The page leaving fades out in a tenth of a second where it is, so it's nearly gone
/// before the page arriving can be read; that one slides in from its side on the switch's own spring.
/// Only an exit that's already animated is retimed, so a switch without animation (a key press,
/// Reduce Motion) stays instant.
private struct PageSwap: Transition {
    let slide: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(x: phase == .willAppear ? slide : 0)
            .transaction(value: phase) { transaction in
                if phase == .didDisappear && transaction.animation != nil {
                    transaction.animation = Motion.easeOut(0.1)
                }
            }
    }
}

/// Rows come and go by folding from their top edge while they fade, in step with the rows below
/// sliding into their place, so nothing ever slides over a row that's still leaving.
private struct RowFold: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .mask(alignment: .top) {
                Rectangle().scaleEffect(x: 1, y: phase.isIdentity ? 1 : 0.001, anchor: .top)
            }
    }
}
