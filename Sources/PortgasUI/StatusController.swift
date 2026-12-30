import AppKit
import Observation
import SwiftUI

/// Owns the menu bar item and the panel: opens on mouse-down like a menu, closes on a click
/// anywhere else, Escape, a Space change, or after opening a server.
@MainActor
public final class StatusController: NSObject {
    let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: PanelWindow
    private var outsideClickMonitor: Any?

    /// The live app: scans ports and reads the user's saved preferences.
    public convenience override init() { self.init(model: AppModel()) }

    init(model: AppModel) {
        self.model = model
        panel = PanelWindow(rootView: MenuContent(model: model))
        super.init()

        if let button = item.button {
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.imagePosition = .imageLeading
        }
        panel.onEscape = { [weak self] in self?.close() }
        panel.onClickOutside = { [weak self] in self?.close() }
        panel.onContentResize = { [weak self] in self?.fitToContent(animated: !Motion.isInstant) }
        model.dismissPanel = { [weak self] in self?.close() }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        updateButton()
        observeCount()
    }

    var isOpen: Bool { panel.isVisible }

    // MARK: Menu bar item

    /// Re-renders the flame and count whenever the visible count changes.
    private func observeCount() {
        withObservationTracking {
            _ = model.visiblePortCount
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateButton()
                self?.observeCount()
            }
        }
    }

    private func updateButton() {
        guard let button = item.button else { return }
        let count = model.visiblePortCount
        button.image = count > 0 ? FlameIcon.lit : FlameIcon.unlit
        let size = NSFont.menuBarFont(ofSize: 0).pointSize
        button.attributedTitle = NSAttributedString(
            string: " \(count)",
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)]
        )
        button.setAccessibilityLabel(count == 1 ? "Portgas, 1 port running" : "Portgas, \(count) ports running")
    }

    // MARK: Panel

    @objc private func togglePanel() {
        isOpen ? close() : open()
    }

    func open() {
        model.panelWillOpen()
        fitToContent(animated: false)
        // Opens at once, like a menu: it's opened many times a day. Only closing fades.
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        // Keep the item looking pressed while its panel is open, like a menu.
        DispatchQueue.main.async { self.item.button?.highlight(true) }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        Task { await model.refresh() }
    }

    func close() {
        guard isOpen else { return }
        if let monitor = outsideClickMonitor { NSEvent.removeMonitor(monitor) }
        outsideClickMonitor = nil
        item.button?.highlight(false)
        model.panelDidClose()
        animate(duration: 0.1) {
            self.panel.animator().alphaValue = 0
        } completion: {
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
        }
    }

    @objc private func spaceChanged() { close() }

    /// Hangs the panel just under its menu bar item.
    private func fitToContent(animated: Bool) {
        guard let buttonWindow = item.button?.window else { return }
        panel.hang(under: buttonWindow.frame, on: buttonWindow.screen ?? NSScreen.main, animated: animated && isOpen)
    }

    private func animate(duration: TimeInterval, _ changes: () -> Void,
                         completion: (@MainActor @Sendable () -> Void)? = nil) {
        PanelWindow.animate(duration: duration, changes, completion: completion)
    }
}
