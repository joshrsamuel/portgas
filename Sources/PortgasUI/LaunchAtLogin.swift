import ServiceManagement

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Registered, but macOS is waiting for the user to allow it in Login Items.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    /// If macOS wants the user's approval, whether `register()` threw or not, opens Login Items settings.
    static func set(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {}
        if enabled && service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
