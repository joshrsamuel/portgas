import AppKit
import SwiftUI

// Tooltips the panel draws itself. Portgas's panel never makes the app active (it's a non-activating
// panel), and AppKit only shows `.help` tooltips reliably for the active app, so those came and went.
// A control marks itself with `.tip("…")`; once the pointer has rested on it, it reports its frame up to
// `MenuContent`, which draws one bubble above everything, so a row's scroll view can't clip it.

extension View {
    /// A short tooltip, shown after the pointer rests on the view and hidden on click or when it leaves.
    /// `nil` shows none.
    func tip(_ text: String?) -> some View {
        modifier(Tip(text: text))
    }

    /// Draws whichever tooltip is showing inside this view's bounds. Applied once, at the panel's root.
    func tipLayer() -> some View {
        modifier(TipLayer())
    }
}

/// The panel's open count when a tip was shown. A tip from an earlier opening never reappears,
/// even though the pointer left the closed panel without the view hearing about it.
struct TipEpochKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var tipEpoch: Int {
        get { self[TipEpochKey.self] }
        set { self[TipEpochKey.self] = newValue }
    }
}

struct TipRequest: Equatable {
    let id: Int
    let text: String
    let anchor: Anchor<CGRect>
}

struct TipKey: PreferenceKey {
    static var defaultValue: TipRequest? { nil }
    static func reduce(value: inout TipRequest?, nextValue: () -> TipRequest?) {
        value = nextValue() ?? value
    }
}

@MainActor
private enum TipIDs {
    static var last = 0
    /// When a tip was last on screen. Moving straight on to the next control shows its tip at once.
    static var lastVisible: CFTimeInterval = -.infinity
    static var isWarm: Bool { CACurrentMediaTime() - lastVisible < 0.5 }
    static func next() -> Int {
        last += 1
        return last
    }
}

private struct Tip: ViewModifier {
    let text: String?
    @Environment(\.tipEpoch) private var epoch
    @ViewState private var shown: Shown?
    @ViewState private var pending: Task<Void, Never>?

    struct Shown {
        let id: Int
        let epoch: Int
    }

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                pending?.cancel()
                guard inside else {
                    if shown != nil { TipIDs.lastVisible = CACurrentMediaTime() }
                    shown = nil
                    return
                }
                let epoch = epoch
                // Straight from one tip to the next: no wait and no fade, like AppKit's.
                if TipIDs.isWarm {
                    shown = Shown(id: TipIDs.next(), epoch: epoch)
                    return
                }
                pending = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                    withAnimation(Motion.easeOut(0.15)) { shown = Shown(id: TipIDs.next(), epoch: epoch) }
                }
            }
            .onDisappear {
                pending?.cancel()
                shown = nil
            }
            .anchorPreference(key: TipKey.self, value: .bounds) { anchor in
                guard let text, let shown, shown.epoch == epoch else { return nil }
                return TipRequest(id: shown.id, text: text, anchor: anchor)
            }
    }
}

private struct TipLayer: ViewModifier {
    /// A click hides the tip it landed on, as AppKit's do, until the pointer rests on something again.
    @ViewState private var dismissed: Int?
    @ViewState private var current: Int?
    @ViewState private var monitor: ClickMonitor?

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(TipKey.self) { request in
                current = request?.id
            }
            .overlayPreferenceValue(TipKey.self) { request in
                GeometryReader { proxy in
                    if let request, request.id != dismissed {
                        TipBubble(text: request.text, target: proxy[request.anchor], bounds: proxy.size)
                            .transition(TipEntrance())
                    }
                }
                .allowsHitTesting(false)
            }
            .onAppear {
                guard monitor == nil else { return }
                monitor = ClickMonitor { dismissed = current }
            }
    }
}

/// Watches clicks in Portgas's own windows. Removed when the panel's content goes away.
@MainActor
private final class ClickMonitor {
    private var token: Any?

    init(_ onClick: @escaping @MainActor () -> Void) {
        token = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            MainActor.assumeIsolated { onClick() }
            return event
        }
    }

    isolated deinit {
        if let token { NSEvent.removeMonitor(token) }
    }
}

/// Fades in while the bubble grows a touch out of the control it points to. The bubble knows where
/// that is, so the transition only says how far along it is.
private struct TipEntrance: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .environment(\.tipSettled, phase.isIdentity)
    }
}

private struct TipSettledKey: EnvironmentKey {
    static var defaultValue: Bool { true }
}

private extension EnvironmentValues {
    var tipSettled: Bool {
        get { self[TipSettledKey.self] }
        set { self[TipSettledKey.self] = newValue }
    }
}

/// A small bubble under the control, or above it when there's no room below, kept inside the panel.
private struct TipBubble: View {
    let text: String
    let target: CGRect
    let bounds: CGSize
    @ViewState private var size: CGSize = .zero
    @Environment(\.colorScheme) private var scheme
    @Environment(\.tipSettled) private var settled

    private let gap: CGFloat = 5
    private let margin: CGFloat = 4

    var body: some View {
        let fitsBelow = target.maxY + gap + size.height <= bounds.height - margin
        let y = fitsBelow ? target.maxY + gap : target.minY - gap - size.height
        let x = min(max(target.midX - size.width / 2, margin), bounds.width - size.width - margin)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(shape.fill(Color(nsColor: scheme == .dark ? .underPageBackgroundColor : .windowBackgroundColor)))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            // Grows from the point nearest the control: its middle, on the edge facing it.
            .scaleEffect(settled ? 1 : 0.97,
                         anchor: UnitPoint(x: size.width > 0 ? (target.midX - x) / size.width : 0.5, y: fitsBelow ? 0 : 1))
            // Hidden until it has been measured, so it never flashes in the wrong place.
            .opacity(size == .zero ? 0 : 1)
            .offset(x: x, y: y)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityHidden(true)
    }
}
