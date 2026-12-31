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
    /// Identity → the icon colour the user picked.
    public var iconColors: [String: IconColor] = [:]
    /// Identity → the colour it was given automatically, the first time it was on screen.
    /// Kept, so a server's colour never changes because another server started or stopped.
    public var automaticColors: [String: IconColor] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case nicknames, hiddenPorts, hiddenIdentities, shownIdentities, iconColors, automaticColors
    }

    /// Every field is optional, so preferences saved by an older version (or a newer one) still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        nicknames = try container.decodeIfPresent([String: String].self, forKey: .nicknames) ?? [:]
        hiddenPorts = try container.decodeIfPresent(Set<UInt16>.self, forKey: .hiddenPorts) ?? []
        hiddenIdentities = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenIdentities) ?? []
        shownIdentities = try container.decodeIfPresent(Set<String>.self, forKey: .shownIdentities) ?? []
        // A colour this version doesn't know is dropped, rather than failing the whole load.
        func colors(_ key: CodingKeys) throws -> [String: IconColor] {
            let names = try container.decodeIfPresent([String: String].self, forKey: key) ?? [:]
            return names.compactMapValues(IconColor.init(rawValue:))
        }
        iconColors = try colors(.iconColors)
        automaticColors = try colors(.automaticColors)
    }

    // MARK: Migration

    /// Older versions keyed a server in a repo's subfolder by that subfolder; now the whole repo is
    /// one project. Moves those choices to the repo's key. If two subfolders disagree, the first seen wins.
    public mutating func migrate(_ items: [PortItem]) {
        for item in items {
            guard let old = item.legacyIdentity, old != item.identity else { continue }
            let new = item.identity
            if let name = nicknames.removeValue(forKey: old), nicknames[new] == nil { nicknames[new] = name }
            if let color = iconColors.removeValue(forKey: old), iconColors[new] == nil { iconColors[new] = color }
            if let color = automaticColors.removeValue(forKey: old), automaticColors[new] == nil {
                automaticColors[new] = color
            }
            if hiddenIdentities.remove(old) != nil { hiddenIdentities.insert(new) }
            if shownIdentities.remove(old) != nil, !hiddenIdentities.contains(new) { shownIdentities.insert(new) }
        }
    }

    // MARK: Colours

    /// Only servers have a colour: an app shows its own icon.
    public static func takesColor(_ item: PortItem) -> Bool { item.app == nil }

    public func iconColor(for item: PortItem) -> IconColor {
        iconColors[item.identity] ?? automaticColor(for: item)
    }

    /// What "Automatic" gives this item.
    public func automaticColor(for item: PortItem) -> IconColor {
        automaticColors[item.identity] ?? .hashed(item.identity)
    }

    /// `nil` goes back to the automatic colour.
    public mutating func setIconColor(_ color: IconColor?, for item: PortItem) {
        iconColors[item.identity] = color
    }

    /// Gives each visible server seen for the first time a colour no other visible server has, while
    /// there are colours to spare. Servers that already have one keep it.
    public mutating func assignColors(to items: [PortItem]) {
        let onScreen = items.filter { Self.takesColor($0) && visibility(for: $0) == .visible }
        var used = Set(onScreen.compactMap { iconColors[$0.identity] ?? automaticColors[$0.identity] })
        for item in onScreen where iconColors[item.identity] == nil && automaticColors[item.identity] == nil {
            let color = IconColor.automatic(for: item.identity, avoiding: used)
            automaticColors[item.identity] = color
            used.insert(color)
        }
    }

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
