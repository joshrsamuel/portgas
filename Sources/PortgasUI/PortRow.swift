import PortgasCore
import SwiftUI

/// One running server: icon, name, branch or folder, and the port in a column on the right.
/// Click opens it. Hovering reveals Stop and a menu with everything else.
struct PortRow: View {
    let item: PortItem
    @Bindable var model: AppModel
    @ViewState private var draft = ""
    @FocusState private var nameFocused: Bool

    private var name: String { model.name(item) }
    private var isRenaming: Bool { model.renamingID == item.id }
    private var isHighlighted: Bool { model.highlightedID == item.id && !isRenaming }
    private var stopState: AppModel.StopState? { model.stopState(item) }
    private var isStopping: Bool { stopState == .stopping }

    var body: some View {
        HStack(spacing: 10) {
            ItemIcon(item: item, muted: isStopping)
            VStack(alignment: .leading, spacing: 1) {
                if isRenaming { renameField } else { title }
                subtitle
            }
            // Always the full width, so the name truncates the same way whether or not the row is hovered;
            // whatever floats on the right fades the text out beneath it instead of re-truncating it.
            .frame(maxWidth: .infinity, alignment: .leading)
            // Reaches 6pt past the edges, so the rename caret and selection at the very edge aren't clipped.
            .mask(TrailingFade(covered: coveredWidth > 0 ? coveredWidth + 6 : 0).padding(-6))
            .allowsHitTesting(isRenaming)
            port
        }
        .padding(.horizontal, Metrics.rowPadding)
        .frame(minHeight: 44)
        .overlay(alignment: .trailing) {
            trailing.padding(.trailing, Metrics.rowPadding + Metrics.portColumn + 6)
        }
        // The row's click target sits behind the content, so the controls on top stay clickable.
        // The text swaps instantly (a crossfade would ghost it); only the ring fades.
        .background {
            RenamingHighlight()
                .opacity(isRenaming ? 1 : 0)
                .animation(.smooth(duration: Motion.duration), value: isRenaming)
        }
        .background {
            Button { model.open(item) } label: {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle(highlighted: isHighlighted))
            .disabled(isRenaming)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Opens in your browser")
            .accessibilityAction(named: "Copy URL") { model.copyURL(item) }
            .accessibilityAction(named: "Rename") { model.beginRename(item) }
            .accessibilityAction(named: "Hide This Port") { model.hidePort(item) }
            .accessibilityAction(named: "Stop") { model.stop(item) }
        }
        .onHover { inside in
            if inside { model.highlightedID = item.id } else if model.highlightedID == item.id { model.highlightedID = nil }
        }
        .contextMenu { PortActions(item: item, model: model) }
        .help(tooltip)
    }

    // MARK: Text

    private var title: some View {
        Text(name)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(isStopping ? .secondary : .primary)
            .accessibilityHidden(true)
    }

    /// Edits in place: the name itself becomes editable, same font, same spot, no box.
    /// The row's rounded shape (see `RenamingHighlight`) is what says it's being edited.
    private var renameField: some View {
        TextField(item.defaultName, text: $draft)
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

    @ViewBuilder private var subtitle: some View {
        Group {
            if let branch = item.branch {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.branch").imageScale(.small)
                    Text(branch).truncationMode(.middle)
                }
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
                // iOS's delete pattern: the control turns into a red confirmation in place.
                Button("Stop") { model.stop(item) }
                    .pillStyle(destructive: true)
                    .help("Click again to stop \(name)")
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            case .stopping?:
                ProgressView()
                    .controlSize(.small)
                    .help("Stopping \(name)…")
                    .transition(.opacity)
            case .needsForce?:
                Button("Force Quit") { model.forceQuit(item) }
                    .pillStyle(destructive: true)
                    .help("\(name) is still running. Force it to quit.")
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            case nil:
                // Always built, only faded: if the ••• menu is open when the pointer leaves the row,
                // removing the view would close the menu under the user.
                HStack(spacing: 4) {
                    CapsuleButton(title: "Stop", destructive: true) { model.stop(item) }
                        .help(item.category.needsStopConfirmation ? "Stop \(name) (asks first)" : "Stop \(name)")
                    moreMenu
                }
                .opacity(isHighlighted ? 1 : 0)
                .allowsHitTesting(isHighlighted)
                .accessibilityHidden(!isHighlighted)
            }
        }
    }

    /// How much of the text's trailing edge the floating controls cover.
    private var coveredWidth: CGFloat {
        switch stopState {
        case .confirm?: 48
        case .stopping?: 20
        case .needsForce?: 76
        case nil: isHighlighted ? 72 : 0
        }
    }

    private var moreMenu: some View {
        Menu {
            PortActions(item: item, model: model)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(0.07)))
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.primary)
        .help("More")
        .accessibilityLabel("More actions for \(name)")
    }

    private var port: some View {
        ZStack(alignment: .trailing) {
            if model.copiedID == item.id {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.green)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityLabel("Copied")
            } else {
                PortChip(port: item.port)
                    .transition(.opacity)
            }
        }
        .frame(width: Metrics.portColumn, alignment: .trailing)
        .allowsHitTesting(false)
        .accessibilityHidden(model.copiedID != item.id)
    }

    // MARK: Descriptions

    private var accessibilityLabel: String {
        var parts = [name, "port \(item.port)"]
        if let branch = item.branch { parts.append("branch \(branch)") }
        return parts.joined(separator: ", ")
    }

    private var tooltip: String {
        var details = [item.processName, "PID \(item.pid)"]
        if let folder = item.workingDirectory, folder != "/" {
            details.insert((folder as NSString).abbreviatingWithTildeInPath, at: 0)
        }
        return "\(item.url.absoluteString)\n\(details.joined(separator: " · "))"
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

/// The same actions in the right-click menu and the ••• menu.
struct PortActions: View {
    let item: PortItem
    let model: AppModel

    var body: some View {
        Button("Open in Browser") { model.open(item) }
        Button("Copy URL") { model.copyURL(item) }
            .keyboardShortcut("c")
        Divider()
        Button("Rename…") { model.beginRename(item) }
        if model.prefs.hasNickname(item) {
            Button("Reset Name") { model.commitRename(item, to: "") }
        }
        Divider()
        Button("Hide This Port") { model.hidePort(item) }
        Button(item.app != nil ? "Always Hide This App" : "Always Hide This Project") { model.alwaysHide(item) }
        Divider()
        Button(item.category.needsStopConfirmation ? "Stop…" : "Stop") { model.stop(item) }
            .keyboardShortcut(.delete)
    }
}
