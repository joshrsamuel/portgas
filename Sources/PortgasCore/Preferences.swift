import Foundation

public enum HiddenReason: Hashable, Sendable {
    /// The user hid this port number.
    case port
    /// The user chose "Always hide" for this app or project.
    case always
    /// Hidden by default because it's an app.
    case app
    /// Hidden by default because it's a macOS service.
    case system

    public var label: String {
        switch self {
        case .port: "Hidden port"
        case .always: "Always hidden"
        case .app: "App"
        case .system: "macOS"
        }
    }
}

public enum Visibility: Hashable, Sendable {
    case visible
    case hidden(HiddenReason)
}

/// Everything the user has chosen. Saved between launches.
public struct Preferences: Codable, Equatable, Sendable {
    /// Identity → nickname.
    public var nicknames: [String: String] = [:]
    public var hiddenPorts: Set<UInt16> = []
    public var hiddenIdentities: Set<String> = []
    /// Identities the user chose to show even though they're hidden by default.
    public var shownIdentities: Set<String> = []

    public init() {}

    // MARK: Names

    public func displayName(for item: PortItem) -> String {
        nicknames[item.identity] ?? item.defaultName
    }

    public func hasNickname(_ item: PortItem) -> Bool {
        nicknames[item.identity] != nil
    }

    /// An empty name restores the default.
    public mutating func rename(_ item: PortItem, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == item.defaultName {
            nicknames[item.identity] = nil
        } else {
            nicknames[item.identity] = trimmed
        }
    }

    // MARK: Hiding

    /// The user's choices win over the defaults; a hide wins over a show.
    public func visibility(for item: PortItem) -> Visibility {
        if hiddenPorts.contains(item.port) { return .hidden(.port) }
        if hiddenIdentities.contains(item.identity) { return .hidden(.always) }
        if shownIdentities.contains(item.identity) { return .visible }
        switch item.category {
        case .server, .devApp: return .visible
        case .app: return .hidden(.app)
        case .system: return .hidden(.system)
        }
    }

    public mutating func hidePort(_ item: PortItem) {
        hiddenPorts.insert(item.port)
    }

    public mutating func alwaysHide(_ item: PortItem) {
        hiddenIdentities.insert(item.identity)
        shownIdentities.remove(item.identity)
    }

    /// Undoes whatever hides the item, including the default.
    public mutating func show(_ item: PortItem) {
        hiddenPorts.remove(item.port)
        hiddenIdentities.remove(item.identity)
        if !item.category.isVisibleByDefault { shownIdentities.insert(item.identity) }
    }
}

/// Saves `Preferences` as JSON in user defaults.
public struct PreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "preferences.v1") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> Preferences {
        guard let data = defaults.data(forKey: key),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return prefs
    }

    public func save(_ prefs: Preferences) {
        guard let data = try? JSONEncoder().encode(prefs) else { return }
        defaults.set(data, forKey: key)
    }
}
