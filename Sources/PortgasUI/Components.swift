import AppKit
import PortgasCore
import SwiftUI

/// The panel's measurements, in one place so every row lines up.
/// Corners are concentric: each inner radius is the outer radius minus the gap between them.
enum Metrics {
    static let width: CGFloat = 340
    static let iconSize: CGFloat = 26
    static let smallIconSize: CGFloat = 22
    /// Ports sit in a fixed column so they line up like a table.
    static let portColumn: CGFloat = 54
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

/// An app's own icon, or a round badge with a symbol for servers, like Bluetooth's device list.
struct ItemIcon: View {
    let item: PortItem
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
                Circle()
                    .fill(muted ? Color.gray.gradient : ItemIcon.color(for: item.identity).gradient)
                    .frame(width: size, height: size)
                    .overlay {
                        Image(systemName: ItemIcon.symbol(for: item))
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .opacity(muted ? 0.75 : 1)
        // Smaller icons still sit in the shared icon column, so every name starts at the same x.
        .frame(width: Metrics.iconSize)
        .accessibilityHidden(true)
    }

    /// Each project keeps its own color, wherever it runs. Hashed with FNV-1a, which (unlike
    /// Swift's `hashValue`) gives the same answer every launch.
    static func color(for identity: String) -> Color {
        // No red or pink: on a server, those read as errors.
        let palette: [Color] = [.blue, .indigo, .purple, .teal, .cyan, .mint, .green, .orange]
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in identity.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return palette[Int(hash % UInt64(palette.count))]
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

/// The menu bar fruit, as a SwiftUI shape to stroke (for the empty state).
struct FruitOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(FruitShape.body(in: rect))
        path.addPath(Path(FruitShape.stem(in: rect)))
        return path
    }
}

// MARK: - Controls

/// Port Menu-style capsule button: quiet until hovered, a quick squeeze when pressed.
struct CapsuleButton: View {
    let title: String
    var destructive = false
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 22)
                .contentShape(Capsule())
        }
        .buttonStyle(CapsuleStyle(destructive: destructive, hovering: hovering))
        .onHover { hovering = $0 }
    }
}

struct CapsuleStyle: ButtonStyle {
    var destructive = false
    var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(destructive && hovering ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .background(Capsule().fill(fill(pressed: configuration.isPressed)))
            .overlay {
                if contrast == .increased { Capsule().strokeBorder(Color.primary.opacity(0.35), lineWidth: 1) }
            }
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private func fill(pressed: Bool) -> Color {
        let tint = destructive && hovering ? Color.red : Color.primary
        if pressed { return tint.opacity(0.2) }
        return tint.opacity(hovering ? 0.13 : 0.07)
    }
}

/// The port as a small capsule chip, in tabular digits so a column of them lines up.
struct PortChip: View {
    let port: UInt16

    var body: some View {
        Text(verbatim: ":\(port)")
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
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
                Button { model.select(tab) } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .primary : .secondary)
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
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

extension View {
    /// Liquid Glass capsules on macOS 26 and later; standard bordered buttons before.
    @ViewBuilder func pillStyle(destructive: Bool) -> some View {
        let styled = controlSize(.small).buttonBorderShape(.capsule).tint(destructive ? .red : nil)
        if #available(macOS 26.0, *) {
            if destructive { styled.buttonStyle(.glassProminent) } else { styled.buttonStyle(.glass) }
        } else {
            if destructive { styled.buttonStyle(.borderedProminent) } else { styled.buttonStyle(.bordered) }
        }
    }

    /// An inset separator, like a menu's.
    func separatorBelow() -> some View {
        VStack(spacing: 0) {
            self
            Divider()
                .padding(.horizontal, Metrics.rowPadding)
                .padding(.vertical, 5)
        }
    }
}
