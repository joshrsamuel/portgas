import AppKit
import SwiftUI

/// The floating panel under the flame. Borderless so Portgas owns its shape: continuous rounded corners,
/// Liquid Glass on macOS 26 and later, the standard popover material before that.
final class PanelWindow: NSPanel {
    var onEscape: (() -> Void)?
    var onContentResize: (() -> Void)?
    /// A click in the transparent room around the glass: outside the panel, as far as anyone can tell.
    var onClickOutside: (() -> Void)?
    /// A click on the panel that no control took: its background, a label, the gap between rows.
    var onClickBackground: (() -> Void)?
    private let measure = ContentHeight()

    /// Taller than the panel can ever get (8 rows and 7 hidden ones, then they scroll).
    private static let canvasHeight: CGFloat = 1000

    init(rootView: some View) {
        // The SwiftUI side is a fixed, tall canvas with the content at its top, so its layout never depends
        // on the window's size and nothing is ever centred. SwiftUI reports the content's height; the window
        // springs to it, and the rounded clip hides the rest of the canvas.
        let measure = measure
        let canvas = rootView
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measure.height = $0 }
            .frame(height: PanelWindow.canvasHeight, alignment: .top)
        let hosting = NSHostingView(rootView: AnyView(canvas))
        hosting.sizingOptions = []
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        // Liquid Glass draws its own soft shadow; a window shadow on top would trace the window's square
        // outline wherever that shadow tints the corners. The older material uses the window's shadow.
        hasShadow = PanelWindow.shadowRoom.top == 0
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        isReleasedWhenClosed = false

        measure.onChange = { [weak self] in self?.onContentResize?() }
        contentView = PanelWindow.material(around: hosting)
        hosting.heightAnchor.constraint(equalToConstant: PanelWindow.canvasHeight).isActive = true
    }

    // A borderless panel can't take key status by default; the rename field and arrow keys need it.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// A row's menu keeps its shortcuts registered after it has been opened once, so ⌘C would copy that row
    /// whichever one is highlighted. Declining them here sends every shortcut on to `MenuContent` instead,
    /// which acts on the highlighted row. An open menu handles its own keys and never asks the window.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { false }

    override func cancelOperation(_ sender: Any?) { onEscape?() }

    /// The content's size, laid out first if SwiftUI hasn't yet (the first open must already be the right size).
    var contentSize: NSSize {
        contentView?.layoutSubtreeIfNeeded()
        return NSSize(width: Metrics.width, height: measure.height)
    }

    // MARK: Placement

    /// Room inside the window around the glass, for the glass's own shadow, which spreads mostly downward.
    /// Without it the shadow is cut off at the window's square edges. The top is the 6pt gap under the
    /// menu bar, where the shadow has already faded out.
    /// The shadow reaches further on macOS 27 than on 26. Too little room shows as a pale box with a hard edge.
    static var shadowRoom: NSEdgeInsets {
        if #available(macOS 26.0, *) { return NSEdgeInsets(top: 6, left: 56, bottom: 88, right: 56) }
        return NSEdgeInsets()
    }

    /// The window frame that puts the visible panel at `panel`.
    private func windowFrame(for panel: NSRect) -> NSRect {
        let room = PanelWindow.shadowRoom
        return NSRect(x: panel.minX - room.left, y: panel.minY - room.bottom,
                      width: panel.width + room.left + room.right, height: panel.height + room.top + room.bottom)
    }

    /// Where the visible panel is right now.
    private var panelFrame: NSRect {
        let room = PanelWindow.shadowRoom
        return NSRect(x: frame.minX + room.left, y: frame.minY + room.bottom,
                      width: frame.width - room.left - room.right, height: frame.height - room.top - room.bottom)
    }

    /// Hangs the panel 6 points under `anchor` (its menu bar item) the way a menu bar menu hangs: left
    /// edges aligned, or right edges when that would run off the screen, and kept on screen either way.
    /// The top edge never moves; a height change follows the content's spring frame by frame.
    func hang(under anchor: NSRect, on screen: NSScreen?, animated: Bool) {
        let size = contentSize
        var x = anchor.minX
        if let visible = screen?.visibleFrame {
            if x + size.width > visible.maxX - 8 { x = anchor.maxX - size.width }
            x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        }
        let target = NSRect(x: x, y: anchor.minY - 6 - size.height, width: size.width, height: size.height)
        guard animated, isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            stopResizing()
            if target != panelFrame { setFrame(windowFrame(for: target), display: true) }
            invalidateShadow()
            return
        }
        guard target != (resize?.target ?? panelFrame) else { return }
        // Start from wherever the edge is right now, still moving, so an interrupted resize doesn't jolt.
        let now = CACurrentMediaTime()
        let (offset, velocity) = resize?.state(at: now) ?? (panelFrame.height - target.height, 0)
        resize = HeightSpring(target: target, offset: offset, velocity: velocity, start: now)
        if displayLink == nil, let view = contentView {
            let link = view.displayLink(target: self, selector: #selector(stepResize))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    private var resize: HeightSpring?
    private var displayLink: CADisplayLink?

    @objc private func stepResize(_ link: CADisplayLink) {
        guard let resize else { return stopResizing() }
        let (offset, velocity) = resize.state(at: link.targetTimestamp)
        if abs(offset) < 0.25 && abs(velocity) < 2 {
            setFrame(windowFrame(for: resize.target), display: true)
            invalidateShadow()
            return stopResizing()
        }
        // Whole backing pixels, so text doesn't shimmer while the edge moves.
        let scale = backingScaleFactor
        let height = ((resize.target.height + offset) * scale).rounded() / scale
        setFrame(windowFrame(for: NSRect(x: resize.target.minX, y: resize.target.maxY - height,
                                         width: resize.target.width, height: height)), display: true)
    }

    private func stopResizing() {
        displayLink?.invalidate()
        displayLink = nil
        resize = nil
    }

    static func animate(duration: TimeInterval, _ changes: () -> Void,
                        completion: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            changes()
        } completionHandler: {
            MainActor.assumeIsolated { completion?() }
        }
    }

    // MARK: Material

    /// The material, holding the content pinned to its top edge, so while the window springs to a new
    /// size only the bottom edge moves, and the rounded clip hides whatever is below it.
    /// On macOS 26 the glass sits inside `shadowRoom`.
    static func material(around content: NSView) -> NSView {
        let container = PanelBackground()
        container.wantsLayer = true
        container.layer?.cornerRadius = Metrics.panelRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        // Top and sides only: the window never stretches or squeezes the content.
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Metrics.panelRadius
            glass.contentView = container
            let root = PanelRoot()
            glass.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(glass)
            let room = shadowRoom
            NSLayoutConstraint.activate([
                glass.topAnchor.constraint(equalTo: root.topAnchor, constant: room.top),
                glass.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: room.left),
                glass.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -room.right),
                glass.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -room.bottom),
            ])
            return root
        }
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        // The blur comes from the window server, which a layer's corner radius doesn't clip: only a mask
        // image does. The window's shadow follows the same shape.
        effect.maskImage = roundedMask(radius: Metrics.panelRadius)
        container.frame = effect.bounds
        container.autoresizingMask = [.width, .height]
        effect.addSubview(container)
        return effect
    }
}

/// A resizable rounded rectangle with continuous corners, the same curve the content is clipped to.
private func roundedMask(radius: CGFloat) -> NSImage {
    // A continuous corner reaches about 1.53 times its radius along each edge.
    let cap = ceil(radius * 1.53)
    let edge = cap * 2 + 1
    let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        let shape = CALayer()
        shape.frame = rect
        shape.backgroundColor = NSColor.black.cgColor
        shape.cornerRadius = radius
        shape.cornerCurve = .continuous
        shape.render(in: context)
        return true
    }
    image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
    image.resizingMode = .stretch
    return image
}

/// The window's content: the glass, with room around it for the glass's shadow.
/// A click that lands in that room is a click outside the panel.
private final class PanelRoot: NSView {
    /// How much of the glass's own shadow shows: 1 is the system's, 0 is none.
    private static let shadowStrength: CGFloat = 0.55

    private let shadowMask = CALayer()
    private let shadowDim = CALayer()
    private let panelCutout = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // The mask's alpha scales what's under it: fully on over the panel, a fraction in the room around it.
        shadowDim.backgroundColor = NSColor.black.withAlphaComponent(Self.shadowStrength).cgColor
        panelCutout.backgroundColor = NSColor.black.cgColor
        panelCutout.cornerRadius = Metrics.panelRadius
        panelCutout.cornerCurve = .continuous
        shadowMask.addSublayer(shadowDim)
        shadowMask.addSublayer(panelCutout)
        layer?.mask = shadowMask
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        let room = PanelWindow.shadowRoom
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadowMask.frame = bounds
        shadowDim.frame = bounds
        // A point past the glass edge, so the edge itself keeps its full strength.
        panelCutout.frame = NSRect(x: room.left, y: room.bottom, width: bounds.width - room.left - room.right,
                                   height: bounds.height - room.top - room.bottom).insetBy(dx: -1, dy: -1)
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        // Only the room around the glass is outside. A click on the glass that nothing took is still on the panel.
        let point = convert(event.locationInWindow, from: nil)
        let room = PanelWindow.shadowRoom
        let glass = NSRect(x: room.left, y: room.bottom, width: bounds.width - room.left - room.right,
                           height: bounds.height - room.top - room.bottom)
        if glass.contains(point) {
            (window as? PanelWindow)?.onClickBackground?()
        } else {
            (window as? PanelWindow)?.onClickOutside?()
        }
    }
}

/// Holds the content. A click no control handled rises here through the responder chain and stops,
/// so it never reaches the room around the glass and closes the panel, the way a click on a menu's
/// background doesn't close the menu.
private final class PanelBackground: NSView {
    override func mouseDown(with event: NSEvent) {
        (window as? PanelWindow)?.onClickBackground?()
    }

    override func rightMouseDown(with event: NSEvent) {
        (window as? PanelWindow)?.onClickBackground?()
    }
}

/// The content's height as SwiftUI last laid it out, and a nudge when it changes.
@MainActor
private final class ContentHeight {
    var onChange: (() -> Void)?
    var height: CGFloat = 0 {
        didSet {
            // After this update finishes: resizing a window from inside SwiftUI's update isn't safe.
            if height != oldValue { DispatchQueue.main.async { [weak self] in self?.onChange?() } }
        }
    }
}

/// SwiftUI's `.smooth(duration:)`: a critically damped spring with ω = 2π / duration.
/// Tracks how far the panel's height is from its target, and how fast that's changing.
private struct HeightSpring {
    let target: NSRect
    let offset: CGFloat
    let velocity: CGFloat
    let start: CFTimeInterval

    func state(at time: CFTimeInterval) -> (offset: CGFloat, velocity: CGFloat) {
        let omega = 2 * .pi / Motion.duration
        let t = max(0, time - start)
        let b = velocity + omega * offset
        let decay = exp(-omega * t)
        return ((offset + b * t) * decay, (velocity - omega * b * t) * decay)
    }
}
