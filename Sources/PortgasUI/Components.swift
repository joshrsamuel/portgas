import AppKit
import PortgasCore
import SwiftUI

/// The panel's measurements, in one place so every row lines up.
/// Corners are concentric: each inner radius is the outer radius minus the gap between them.
enum Metrics {
    static let width: CGFloat = 340
    static let iconSize: CGFloat = 26
    static let smallIconSize: CGFloat = 22
    /// A hovered row's controls at its right edge: Options and Stop, with the gap between them.
    static let rowControls: CGFloat = 72
    /// Row highlight to row content. Headers and separators use it too, so text shares one left edge.
    static let rowPadding: CGFloat = 10

    static var panelRadius: CGFloat {
        if #available(macOS 26.0, *) { return 22 }
        return 14
    }

    /// Panel edge to row highlight.
    static var inset: CGFloat {
        if #available(macOS 26.0, *) { return 8 }
        return 6
    }

    static var radius: CGFloat { panelRadius - inset }
}

/// `@State`, declared without the macro: the macro's compiler plugin ships with Xcode, not Command Line Tools.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private let storage: State<Value>

    init(wrappedValue: Value) { storage = State(initialValue: wrappedValue) }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}

// MARK: - Highlight

/// The rounded fill behind a hovered, selected or pressed row.
struct RowHighlight: View {
    var active: Bool
    var pressed: Bool = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
            .fill(Color.primary.opacity(opacity))
    }

    private var opacity: Double {
        let boost = contrast == .increased ? 2.0 : 1.0
        if pressed { return 0.16 * boost }
        return active ? 0.09 * boost : 0
    }
}

/// A full-width menu row: highlight on hover, deeper on press, no delay.
struct RowButtonStyle: ButtonStyle {
    var highlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RowHighlight(active: highlighted, pressed: configuration.isPressed))
    }
}

/// A menu-item row (Hidden, Launch at Login, Quit) that handles its own hover.
struct MenuRow<Label: View>: View {
    var height: CGFloat = 28
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { label() }
                .padding(.horizontal, Metrics.rowPadding)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle(highlighted: hovering))
        .onHover { hovering = $0 }
    }
}

// MARK: - Icons

/// An app's own icon, or for a server with no app, a lit disc with a symbol (see `ServerIcon`).
struct ItemIcon: View {
    let item: PortItem
    /// The server disc's colour; apps keep their own icon.
    let color: IconColor
    var size: CGFloat = Metrics.iconSize
    /// Gray instead of accent: hidden, or on its way out.
    var muted = false

    var body: some View {
        Group {
            if let app = item.app {
                AppIcons.icon(for: app.path)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
                    .saturation(muted ? 0 : 1)
            } else {
                ServerIcon(color: color, symbol: ItemIcon.symbol(for: item), size: size)
                    .saturation(muted ? 0 : 1)
            }
        }
        .opacity(muted ? 0.75 : 1)
        // Smaller icons still sit in the shared icon column, so every name starts at the same x.
        .frame(width: Metrics.iconSize)
        .accessibilityHidden(true)
    }

    static let databases: Set<String> = [
        "postgres", "mysqld", "mariadbd", "redis-server", "valkey-server", "mongod", "memcached",
        "clickhouse", "clickhouse-server", "influxd", "cockroach", "etcd", "couchdb", "rethinkdb",
    ]

    static func symbol(for item: PortItem) -> String {
        if databases.contains(item.processName.lowercased()) { return "cylinder.split.1x2.fill" }
        switch item.category {
        case .devApp: return "shippingbox.fill"
        case .system: return "gearshape.fill"
        case .app: return "app.fill"
        case .server: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

/// App icons, flattened once to a small bitmap: cheap to draw every refresh, and it sidesteps
/// layered icons that redraw from scratch (and misdraw off-screen) each time.
@MainActor
enum AppIcons {
    private static var cache: [String: Image] = [:]
    private static let pixels: CGFloat = 64

    static func icon(for path: String) -> Image {
        if let image = cache[path] { return image }
        let source = NSWorkspace.shared.icon(forFile: path)
        let image = flatten(source).map { Image(decorative: $0, scale: 2) } ?? Image(nsImage: source)
        cache[path] = image
        return image
    }

    private static func flatten(_ source: NSImage) -> CGImage? {
        let size = Int(pixels)
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        source.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}

/// The menu bar fruit, as a SwiftUI shape to fill (for the empty state).
struct FruitSilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        Path(FruitShape.glyph(in: rect))
    }
}

// MARK: - Controls

/// Port Menu-style capsule button: quiet until hovered, a quick squeeze when pressed.
/// `prominent` is the solid red second click of a two-click Stop, in the same capsule as every other button.
struct CapsuleButton: View {
    let title: String
    var destructive = false
    var prominent = false
    /// The fill of a prominent button. Red suits stopping; the Download button uses the accent colour.
    var tint: Color = .red
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: prominent ? .medium : .regular))
                .padding(.horizontal, 10)
                .frame(height: 22)
                .contentShape(Capsule())
        }
        .buttonStyle(CapsuleStyle(destructive: destructive, prominent: prominent, tint: tint, hovering: hovering))
        .onHover { hovering = $0 }
    }
}

struct CapsuleStyle: ButtonStyle {
    var destructive = false
    var prominent = false
    var tint: Color = .red
    var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(Capsule().fill(fill(pressed: configuration.isPressed)))
            .overlay {
                if contrast == .increased { Capsule().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1) }
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var foreground: AnyShapeStyle {
        if prominent { return AnyShapeStyle(.white) }
        return destructive && hovering ? AnyShapeStyle(.red) : AnyShapeStyle(.primary)
    }

    private func fill(pressed: Bool) -> Color {
        if prominent { return tint.opacity(pressed ? 0.75 : hovering ? 1 : 0.88) }
        let quiet = destructive && hovering ? Color.red : Color.primary
        if pressed { return quiet.opacity(0.2) }
        return quiet.opacity(hovering ? 0.13 : 0.07)
    }
}

/// Stopping: a short arc running round a faint ring, in the secondary text colour, so it sits on the
/// glass over any wallpaper (the system spinner's grey spokes muddy on colour).
struct RingSpinner: View {
    var size: CGFloat = 16
    var lineWidth: CGFloat = 2
    /// How much of the ring the arc covers.
    var arc: CGFloat = 0.3
    /// Seconds per turn.
    var period: Double = 0.8

    var body: some View {
        TimelineView(.animation) { context in
            let turns = context.date.timeIntervalSinceReferenceDate / period
            let ring = Circle().inset(by: lineWidth / 2)
            ZStack {
                ring.stroke(lineWidth: lineWidth).opacity(0.15)
                ring.trim(from: 0, to: arc)
                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(turns.truncatingRemainder(dividingBy: 1) * 360))
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: size, height: size)
    }
}

/// A small round icon button, quiet until hovered, styled like `CapsuleButton`.
struct IconButton: View {
    let systemImage: String
    var iconSize: CGFloat = 10
    var destructive = false
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(CapsuleStyle(destructive: destructive, hovering: hovering))
        .onHover { hovering = $0 }
    }
}

/// The port as a small capsule right after the name, as tall as the name's line, in tabular digits.
/// After Copy URL it shows a checkmark for a moment at the same width, so the name beside it never shifts.
struct PortChip: View {
    let port: UInt16
    var copied = false

    var body: some View {
        ZStack {
            // A light blur on whichever is leaving, so the two read as one thing changing, not two overlapping.
            Text(verbatim: ":\(port)")
                .opacity(copied ? 0 : 1)
                .blur(radius: copied ? 2 : 0)
            Image(systemName: "checkmark")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.green)
                .scaleEffect(copied ? 1 : 0.9)
                .blur(radius: copied ? 0 : 2)
                .opacity(copied ? 1 : 0)
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.horizontal, 5)
        .frame(height: 16)
        .background(Capsule().fill(copied ? Color.green.opacity(0.15) : Color.primary.opacity(0.07)))
    }
}

/// Capsule tabs with a pill that slides to the selection, like a macOS segmented control.
struct TabSwitcher: View {
    @Bindable var model: AppModel
    @Namespace private var namespace
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppModel.Tab.allCases) { tab in
                let selected = model.tab == tab
                // A dot on Settings while an update is waiting there, like a badge on a menu item.
                let badged = tab == .settings && model.availableUpdate != nil
                Button { model.select(tab) } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .overlay(alignment: .topTrailing) {
                            if badged {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 5, height: 5)
                                    .offset(x: 6, y: -1)
                                    .transition(.opacity)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(scheme == .dark ? Color.white.opacity(0.16) : Color.white)
                                    .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.12), radius: 1.5, y: 0.5)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityValue(badged ? "Update available" : "")
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

/// Controls that appear on hover: they slide in a few points from the row's trailing edge (the right,
/// or the left in a right-to-left language) as they come into focus, and slip back there faster than
/// they came. Short, because a row is hovered many times a minute. With Reduce Motion on, only the fade.
struct HoverReveal: ViewModifier {
    var shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far they travel: enough to say where they come from, on a 22 pt control.
    static let distance: CGFloat = 6

    func body(content: Content) -> some View {
        let still = reduceMotion || shown
        content
            .opacity(shown ? 1 : 0)
            // A positive x is toward the trailing edge in either direction: SwiftUI mirrors offsets.
            .offset(x: still ? 0 : Self.distance)
            .blur(radius: still ? 0 : 3)
            .animation(Motion.easeOut(shown ? 0.15 : 0.1), value: shown)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }
}

/// One control turning into another in the same spot (Stop into its red confirmation, the spinner,
/// Force Quit): each grows a touch from the trailing edge, where they all sit, with a light blur so the
/// outgoing and incoming controls blend instead of showing double while they cross.
struct ControlSwap: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .scaleEffect(phase.isIdentity ? 1 : 0.95, anchor: .trailing)
            .blur(radius: phase.isIdentity ? 0 : 2)
    }
}

extension View {
    func hoverReveal(_ shown: Bool) -> some View { modifier(HoverReveal(shown: shown)) }
}
