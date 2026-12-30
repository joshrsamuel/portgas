import ServiceManagement

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns the new state. If macOS wants the user's approval, opens Login Items settings.
    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        }
        return isEnabled
    }
}
