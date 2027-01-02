import AppKit
import PortgasCore
import SwiftUI

/// One running server: icon, name with its port beside it, and the branch or folder underneath.
/// Click opens it. Hovering reveals Options (the right-click menu) and Stop at the right edge.
struct PortRow: View {
    let item: PortItem
    @Bindable var model: AppModel
    @ViewState private var draft = ""
    @ViewState private var optionsHovering = false
    @ViewState private var nameTruncated = false
    @ViewState private var subtitleTruncated = false
    @FocusState private var nameFocused: Bool

    private var name: String { model.name(item) }
    private var isRenaming: Bool { model.renamingID == item.id }
    private var isHighlighted: Bool { model.highlightedID == item.id && !isRenaming }
    private var stopState: AppModel.StopState? { model.stopState(item) }
    private var isStopping: Bool { stopState == .stopping }
    private var isConfirming: Bool { stopState == .confirm }
    /// An app is quit; anything else that asks first (Docker, ssh) is stopped.
    private var stopVerb: String { item.app != nil ? "Quit" : "Stop" }
    /// Cancel and Quit side by side, with the gap between them.
    private static let confirmControls: CGFloat = 106

    var body: some View {
        HStack(spacing: 10) {
            ItemIcon(item: item, color: model.iconColor(item), muted: isStopping)
            VStack(alignment: .leading, spacing: 1) {
                titleLine
                // The full width, so it never re-truncates on hover: the controls fade it out beneath them.
                subtitle
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .mask(TrailingFade(covered: coveredWidth > 0 ? coveredWidth + 6 : 0)
                        // In step with the controls coming in over it.
                        .animation(Motion.easeOut(isHighlighted ? 0.15 : 0.1), value: isHighlighted))
            }
            // Asking before a stop, the row's text turns into the question, with a light blur so the
            // two read as one line changing rather than two overlapping.
            .opacity(isConfirming ? 0 : 1)
            .blur(radius: isConfirming ? 2 : 0)
            .overlay(alignment: .leading) { confirmation }
            .animation(Motion.easeOut(0.2), value: isConfirming)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(isRenaming)
        }
        .padding(.horizontal, Metrics.rowPadding)
        .frame(minHeight: 44)
        .overlay(alignment: .trailing) {
            trailing.padding(.trailing, Metrics.rowPadding)
        }
        // The row's click target sits behind the content, so the controls on top stay clickable.
        // The text swaps instantly (a crossfade would ghost it); only the ring fades.
        .background {
            RenamingHighlight()
                .opacity(isRenaming ? 1 : 0)
                .animation(.smooth(duration: Motion.duration), value: isRenaming)
        }
        .background {
            Button { if !model.rowsJustMoved { model.open(item) } } label: {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle(highlighted: isHighlighted))
            .disabled(isRenaming)
            // The whole name and branch, when the row has had to cut them short.
            .tip(nameTruncated || subtitleTruncated ? fullDescription : nil)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Opens in your browser")
            .accessibilityAction(named: "Copy URL") { model.copyURL(item) }
            .accessibilityAction(named: "Rename") { model.beginRename(item) }
            .accessibilityActions { accessibilityActions }
        }
        .onHover { inside in
            if inside { model.highlightedID = item.id } else if model.highlightedID == item.id { model.highlightedID = nil }
        }
        .contextMenu { PortActions(item: item, model: model) }
    }

    // MARK: Text

    /// The name with its port right after it. The line always stops short of the hovered row's controls,
    /// so the port is never covered and a long name truncates the same way whether or not the row is hovered.
    private var titleLine: some View {
        HStack(spacing: 6) {
            if isRenaming { renameField } else { title }
            PortChip(port: item.port, copied: model.copiedID == item.id)
                .fixedSize()
                .accessibilityLabel("Copied")
                .accessibilityHidden(model.copiedID != item.id)
        }
        .padding(.trailing, Metrics.rowControls + 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        Text(name)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(isStopping ? .secondary : .primary)
            .background(TruncationProbe(text: name, truncated: $nameTruncated))
            .accessibilityHidden(true)
    }

    /// Edits in place: the name itself becomes editable, same font, same spot, no box.
    /// The row's rounded shape (see `RenamingHighlight`) is what says it's being edited.
    private var renameField: some View {
        TextField(model.prefs.defaultName(for: item), text: $draft)
            .textFieldStyle(.plain)
            .focusEffectDisabled()
            .focused($nameFocused)
            .onSubmit { model.commitRename(item, to: draft) }
            .onExitCommand { model.cancelRename() }
            .onAppear {
                // The current name, selected, so typing replaces it. Clearing it restores the default.
                draft = name
                nameFocused = true
            }
            // Clicking away saves, like renaming in Finder.
            .onChange(of: nameFocused) { _, focused in
                if !focused, isRenaming { model.commitRename(item, to: draft) }
            }
    }

    /// "Quit Discord?" in the row itself, while Cancel and Quit wait at its edge.
    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(stopVerb) \(name)?")
                .truncationMode(.middle)
            Text(item.app != nil ? "Unsaved work may be lost." : "It isn't a dev server.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .padding(.trailing, Self.confirmControls + 6)
        .opacity(isConfirming ? 1 : 0)
        .blur(radius: isConfirming ? 0 : 2)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var subtitle: some View {
        Group {
            if let branch = item.branch {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.branch").imageScale(.small)
                    Text(branch).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Against the line's whole width, less the icon and the controls that cover its end
                // while the row is hovered, which is when a tip can show.
                .background(TruncationProbe(text: branch, covered: Metrics.rowControls + 6 + 15, truncated: $subtitleTruncated))
            } else if let folder = item.workingDirectory, item.app == nil,
                      // A project folder says where the code lives; a service's data folder
                      // (/opt/homebrew/var/postgresql@16) only repeats the name, so it shows the process.
                      folder.hasPrefix(NSHomeDirectory() + "/"),
                      Classifier.meaningfulDirectory(folder, home: NSHomeDirectory()) != nil {
                Text((folder as NSString).abbreviatingWithTildeInPath).truncationMode(.head)
            } else if item.processName != name {
                Text(item.processName)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    // MARK: Trailing

    @ViewBuilder private var trailing: some View {
        Group {
            switch stopState {
            case .confirm?:
                HStack(spacing: 4) {
                    CapsuleButton(title: "Cancel") { model.cancelStop(item) }
                        .accessibilityLabel("Keep \(name) running")
                    CapsuleButton(title: stopVerb, prominent: true) { if !model.rowsJustMoved { model.stop(item) } }
                        .accessibilityLabel("\(stopVerb) \(name)")
                }
                .transition(ControlSwap())
            case .stopping?:
                RingSpinner()
                    .tip("Stopping")
                    .accessibilityLabel("Stopping")
                    .transition(ControlSwap())
            case .needsForce?:
                CapsuleButton(title: "Force Quit", prominent: true) { if !model.rowsJustMoved { model.forceQuit(item) } }
                    .tip("Still running")
                    .accessibilityLabel("Force quit \(name)")
                    .transition(ControlSwap())
            case nil:
                // Always built, only faded, so hovering in and out never rebuilds the buttons.
                // Stop sits at the edge, so its confirmation appears right where it was clicked.
                HStack(spacing: 4) {
                    optionsMenu
                    // Its label says it all, so no tooltip.
                    CapsuleButton(title: "Stop", destructive: true) { if !model.rowsJustMoved { model.stop(item) } }
                        .accessibilityLabel("Stop \(name)")
                }
                .hoverReveal(isHighlighted)
                .transition(ControlSwap())
            }
        }
    }

    /// How much of the subtitle's trailing edge the floating controls cover.
    private var coveredWidth: CGFloat {
        switch stopState {
        case .confirm?: Self.confirmControls
        case .stopping?: 20
        case .needsForce?: 76
        case nil: isHighlighted ? Metrics.rowControls : 0
        }
    }

    /// The right-click menu, behind ••• in a round button.
    private var optionsMenu: some View {
        Menu {
            PortActions(item: item, model: model)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .medium))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(optionsHovering ? 0.13 : 0.07)))
                .animation(.easeOut(duration: 0.12), value: optionsHovering)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.primary)
        .onHover { optionsHovering = $0 }
        .tip("Options")
        .accessibilityLabel("Options for \(name)")
    }

    // MARK: Descriptions

    private var accessibilityLabel: String {
        var parts = [name, "port \(item.port)"]
        if let branch = item.branch { parts.append("branch \(branch)") }
        return parts.joined(separator: ", ")
    }

    private var fullDescription: String {
        [name, item.branch].compactMap { $0 }.joined(separator: "  ·  ")
    }

    /// Everything the ••• menu offers, for VoiceOver, which can't reach the menu while the row isn't hovered.
    @ViewBuilder private var accessibilityActions: some View {
        if model.prefs.hasNickname(item) {
            Button("Reset Name") { model.commitRename(item, to: "") }
        }
        if Preferences.takesColor(item) {
            Button("Icon Color: Automatic") { model.setIconColor(nil, for: item) }
            ForEach(IconColor.allCases, id: \.self) { color in
                Button("Icon Color: \(color.label)") { model.setIconColor(color, for: item) }
            }
        }
        Button("Hide This Port") { model.hidePort(item) }
        Button(item.app != nil ? "Always Hide This App" : "Always Hide This Project") { model.alwaysHide(item) }
        if case .needsForce? = stopState {
            Button("Force Quit") { model.forceQuit(item) }
        } else {
            Button("Stop") { model.stop(item) }
        }
    }
}

/// Reports whether `text` is cut short where it's laid out: its natural width against the width it got,
/// less whatever the row's controls cover.
private struct TruncationProbe: View {
    let text: String
    var covered: CGFloat = 0
    @Binding var truncated: Bool
    @ViewState private var natural: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            Text(text)
                .fixedSize()
                .hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { natural = $0 }
                .onChange(of: natural, initial: true) { report(available: proxy.size.width) }
                .onChange(of: proxy.size.width) { report(available: proxy.size.width) }
        }
        .accessibilityHidden(true)
    }

    private func report(available: CGFloat) {
        let cut = natural > available - covered + 0.5
        if cut != truncated { truncated = cut }
    }
}

/// A row being renamed: the same concentric rounded shape as the hover highlight, tinted with the
/// accent colour and ringed, so editing reads as the row itself rather than a box dropped on top.
private struct RenamingHighlight: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
        shape
            .fill(Color.accentColor.opacity(contrast == .increased ? 0.16 : 0.09))
            .overlay(shape.strokeBorder(Color.accentColor.opacity(contrast == .increased ? 0.9 : 0.6), lineWidth: 1.5))
    }
}

/// Opaque, then a short fade, then clear for the covered width: the text fades out under the row's controls.
private struct TrailingFade: View {
    var covered: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: covered > 0 ? 16 : 0)
            Color.clear.frame(width: covered)
        }
    }
}

/// The right-click and ••• menu: everything a row can do.
struct PortActions: View {
    let item: PortItem
    let model: AppModel

    var body: some View {
        Button("Open in Browser") { model.open(item) }
        Button("Copy URL") { model.copyURL(item) }
            .keyboardShortcut("c")
        Divider()
        Button("Rename…") { model.beginRename(item) }
            .keyboardShortcut("r")
        if model.prefs.hasNickname(item) {
            Button("Reset Name") { model.commitRename(item, to: "") }
        }
        if Preferences.takesColor(item) { IconColorMenu(item: item, model: model) }
        Divider()
        Button("Hide This Port") { model.hidePort(item) }
            .keyboardShortcut("h")
        Button(item.app != nil ? "Always Hide This App" : "Always Hide This Project") { model.alwaysHide(item) }
        Divider()
        Button(item.needsStopConfirmation ? "Stop…" : "Stop") { model.stop(item) }
            .keyboardShortcut(.delete)
    }
}

/// The icon's colour, as a submenu: Automatic (the colour it was given, named, so it reads as the
/// way back) or one of the palette. Only for servers: an app shows its own icon, with no colour to change.
private struct IconColorMenu: View {
    let item: PortItem
    let model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let automatic = model.prefs.automaticColor(for: item)
        Picker("Icon Color", selection: Binding(
            get: { model.prefs.pickedColor(for: item) },
            set: { model.setIconColor($0, for: item) }
        )) {
            Label { Text("Automatic (\(automatic.label))") } icon: { swatch(automatic) }
                .tag(IconColor?.none)
            Divider()
            ForEach(IconColor.allCases, id: \.self) { color in
                Label { Text(color.label) } icon: { swatch(color) }
                    .tag(IconColor?.some(color))
            }
        }
    }

    private func swatch(_ color: IconColor) -> Image {
        ColorSwatch.image(color, dark: scheme == .dark, increasedContrast: contrast == .increased)
    }
}

/// The disc in miniature for a menu item: the same tile, with a dot of the symbol's ink, for the
/// current appearance. Drawn as a non-template image, since menus draw template images (and SF
/// Symbols) in the text colour, which would lose the colour itself.
@MainActor
enum ColorSwatch {
    private struct Key: Hashable {
        let color: IconColor
        let dark: Bool
        let increasedContrast: Bool
    }

    private static var cache: [Key: Image] = [:]

    static func image(_ color: IconColor, dark: Bool, increasedContrast: Bool) -> Image {
        let key = Key(color: color, dark: dark, increasedContrast: increasedContrast)
        if let image = cache[key] { return image }
        let disc = color.disc(dark: dark, increasedContrast: increasedContrast)
        let swatch = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let bounds = rect.insetBy(dx: 1, dy: 1)
            let circle = NSBezierPath(ovalIn: bounds)
            // Top to bottom, as on the icon: AppKit's 90° runs bottom to top.
            NSGradient(colors: disc.tile.reversed().map(\.nsColor))?.draw(in: circle, angle: 90)
            let dot = bounds.insetBy(dx: bounds.width * 0.3, dy: bounds.height * 0.3)
            disc.ink[1].nsColor.setFill()
            NSBezierPath(ovalIn: dot).fill()
            NSColor.black.withAlphaComponent(dark ? 0.5 : 0.12).setStroke()
            circle.lineWidth = 0.5
            circle.stroke()
            return true
        }
        swatch.isTemplate = false
        let image = Image(nsImage: swatch)
        cache[key] = image
        return image
    }
}
