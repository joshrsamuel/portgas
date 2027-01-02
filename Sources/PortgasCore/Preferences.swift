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
    /// Key (see Keys below) → nickname.
    public var nicknames: [String: String] = [:]
    public var hiddenPorts: Set<UInt16> = []
    public var hiddenIdentities: Set<String> = []
    /// Identities the user chose to show even though they're hidden by default.
    public var shownIdentities: Set<String> = []
    /// Key → the icon colour the user picked.
    public var iconColors: [String: IconColor] = [:]
    /// Project → the colour it was given automatically, the first time it was on screen.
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

    // MARK: Keys

    // A name or colour is looked up from the most specific key to the least: this port in this folder,
    // then the folder, then the whole repo. So a monorepo's servers match until one is changed.

    private static func portKey(_ item: PortItem) -> String { "port:\(item.port) \(item.folderIdentity)" }

    /// Whether another port is being served from the same folder, so the folder alone can't tell them apart.
    /// An app is one thing, however many ports it has.
    public static func sharesFolder(_ item: PortItem, among items: [PortItem]) -> Bool {
        item.app == nil && items.contains {
            $0.app == nil && $0.port != item.port && $0.folderIdentity == item.folderIdentity
        }
    }

    /// Saves a choice for one server, under its port only when the folder is shared (or was when it was last
    /// saved): a choice under the folder alone follows the server to a new port. `nil` goes back to `fallback`,
    /// without touching what another server in the folder uses.
    private static func save<Value>(_ value: Value?, for item: PortItem, sharesFolder: Bool,
                                    fallback: Value, in choices: inout [String: Value]) {
        let port = portKey(item)
        if sharesFolder || choices[port] != nil {
            choices[port] = value ?? (choices[item.folderIdentity] == nil ? nil : fallback)
        } else {
            choices[item.folderIdentity] = value
        }
    }

    // MARK: Colours

    /// Only servers have a colour: an app shows its own icon.
    public static func takesColor(_ item: PortItem) -> Bool { item.app == nil }

    public func iconColor(for item: PortItem) -> IconColor {
        pickedColor(for: item) ?? automaticColor(for: item)
    }

    /// The colour the user picked for this server, or nil if it has its project's.
    public func pickedColor(for item: PortItem) -> IconColor? {
        iconColors[Self.portKey(item)] ?? iconColors[item.folderIdentity]
    }

    /// What "Automatic" gives this item: a server in a subfolder matches the rest of its repo.
    public func automaticColor(for item: PortItem) -> IconColor {
        (item.subfolderIdentity == nil ? nil : iconColors[item.identity])
            ?? automaticColors[item.identity] ?? .hashed(item.identity)
    }

    /// `nil` goes back to the automatic colour.
    public mutating func setIconColor(_ color: IconColor?, for item: PortItem, sharesFolder: Bool = false) {
        Self.save(color, for: item, sharesFolder: sharesFolder, fallback: automaticColor(for: item), in: &iconColors)
    }

    /// Gives each visible project seen for the first time a colour no other visible server has, while
    /// there are colours to spare. Projects that already have one keep it.
    public mutating func assignColors(to items: [PortItem]) {
        let onScreen = items.filter { Self.takesColor($0) && visibility(for: $0) == .visible }
        var used = Set(onScreen.compactMap {
            pickedColor(for: $0) ?? iconColors[$0.identity] ?? automaticColors[$0.identity]
        })
        for item in onScreen where iconColors[item.identity] == nil && automaticColors[item.identity] == nil {
            let color = IconColor.automatic(for: item.identity, avoiding: used)
            automaticColors[item.identity] = color
            used.insert(color)
        }
    }

    // MARK: Names

    public func displayName(for item: PortItem) -> String {
        nicknames[Self.portKey(item)] ?? nicknames[item.folderIdentity] ?? defaultName(for: item)
    }

    /// The name without a nickname of its own. A renamed repo still names the servers in its subfolders: `Acme › web`.
    public func defaultName(for item: PortItem) -> String {
        guard let subfolder = item.subfolderName, let project = nicknames[item.identity] else { return item.defaultName }
        return "\(project) › \(subfolder)"
    }

    /// The whole repo's name, whichever of its folders the server runs in.
    public func projectName(for item: PortItem) -> String {
        guard item.subfolderIdentity != nil, let git = item.git else { return displayName(for: item) }
        return nicknames[item.identity] ?? (git.root as NSString).lastPathComponent
    }

    public func hasNickname(_ item: PortItem) -> Bool {
        displayName(for: item) != defaultName(for: item)
    }

    /// An empty name restores the default.
    public mutating func rename(_ item: PortItem, to name: String, sharesFolder: Bool = false) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = defaultName(for: item)
        Self.save(trimmed.isEmpty || trimmed == fallback ? nil : trimmed, for: item, sharesFolder: sharesFolder,
                  fallback: fallback, in: &nicknames)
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
