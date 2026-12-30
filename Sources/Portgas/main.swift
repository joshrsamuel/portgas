import AppKit
import PortgasUI

// A menu bar app with its own status item and panel (no Dock icon: LSUIElement).
// AppKit drives this instead of SwiftUI's MenuBarExtra so Portgas owns the panel's shape and material.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = StatusController()
        self.controller = controller
    }
}
