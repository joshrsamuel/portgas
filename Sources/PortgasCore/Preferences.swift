import Foundation

public enum HiddenReason: Hashable, Sendable {
    /// The user hid this port, for the project or app that was on it.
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
    /// Ports hidden with "Hide This Port", each for the project or app that was on it (see `portKey`), so a
    /// different project that later starts on the same port still shows.
    public var hiddenPortKeys: Set<String> = []
    /// Bare port numbers, hidden by older versions that didn't save the project. They still hide anything
    /// on that port, as they always did, until shown.
    public var hiddenPorts: Set<UInt16> = []
    public var hiddenIdentities: Set<String> = []
    /// Identities the user chose to show even though they're hidden by default.
    public var shownIdentities: Set<String> = []
    /// Key → the icon colour the user picked.
    public var iconColors: [String: IconColor] = [:]
    /// Project → the colour it was given automatically, the first time it was on screen.
    /// Kept, so a server's colour never changes because another server started or stopped.
    public var automaticColors: [String: IconColor] = [:]
    /// Port keys that keep the default name or colour even though their folder has a chosen one.
    public var defaultNameKeys: Set<String> = []
    public var defaultColorKeys: Set<String> = []

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case nicknames, hiddenPortKeys, hiddenPorts, hiddenIdentities, shownIdentities, iconColors, automaticColors
        case defaultNameKeys, defaultColorKeys
    }

    /// Every field is optional, so preferences saved by an older version (or a newer one) still load.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        nicknames = try container.decodeIfPresent([String: String].self, forKey: .nicknames) ?? [:]
        hiddenPortKeys = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenPortKeys) ?? []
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
        defaultNameKeys = try container.decodeIfPresent(Set<String>.self, forKey: .defaultNameKeys) ?? []
        defaultColorKeys = try container.decodeIfPresent(Set<String>.self, forKey: .defaultColorKeys) ?? []
    }

    // MARK: Keys

    // A name or colour is saved for a folder, or for one port when the folder is shared. A repo's servers
    // share its colour until one is changed, and a renamed repo prefixes the names of its subfolders.

    /// One port of one project or app. Hidden ports use it too, so hiding :3000 for one project leaves
    /// another project on :3000 alone.
    public static func portKey(_ item: PortItem) -> String { "port:\(item.port) \(item.folderIdentity)" }

    /// Whether another port is being served from the same folder, so the folder alone can't tell them apart.
    /// An app is one thing, however many ports it has.
    public static func sharesFolder(_ item: PortItem, among items: [PortItem]) -> Bool {
        item.app == nil && items.contains {
            $0.app == nil && $0.port != item.port && $0.folderIdentity == item.folderIdentity
        }
    }

    private func choice<Value>(for item: PortItem, in choices: [String: Value], defaults: Set<String>) -> Value? {
        let port = Self.portKey(item)
        return defaults.contains(port) ? nil : choices[port] ?? choices[item.folderIdentity]
    }

    /// Saves a choice for one server, under its port only when another port on screen shares the folder (or one
    /// did when it was last saved): a choice under the folder alone follows the server to a new port, and hidden
    /// ports in the folder keep what they showed. `nil` goes back to the default.
    private func save<Value: Equatable>(_ value: Value?, for item: PortItem, among items: [PortItem],
                             in choices: inout [String: Value], defaults: inout Set<String>) {
        let port = Self.portKey(item)
        let onScreen = items.filter { visibility(for: $0) == .visible }
        if Self.sharesFolder(item, among: onScreen) || choices[port] != nil || defaults.contains(port) {
            choices[port] = value
            if value == nil && choices[item.folderIdentity] != nil {
                defaults.insert(port)
            } else {
                defaults.remove(port)
            }
        } else {
            let previous = choices[item.folderIdentity]
            choices[item.folderIdentity] = value
            guard previous != value, item.app == nil else { return }
            for other in items where other.folderIdentity == item.folderIdentity && other.port != item.port
                && isPortHidden(other) {
                let key = Self.portKey(other)
                guard choices[key] == nil, !defaults.contains(key) else { continue }
                if let previous { choices[key] = previous } else { defaults.insert(key) }
            }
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
        choice(for: item, in: iconColors, defaults: defaultColorKeys)
    }

    /// What "Automatic" gives this item: a server in a subfolder matches the rest of its repo.
    public func automaticColor(for item: PortItem) -> IconColor {
        (item.subfolderIdentity == nil ? nil : iconColors[item.identity])
            ?? automaticColors[item.identity] ?? .hashed(item.identity)
    }

    /// `nil` goes back to the automatic colour.
    public mutating func setIconColor(_ color: IconColor?, for item: PortItem, among items: [PortItem] = []) {
        save(color, for: item, among: items, in: &iconColors, defaults: &defaultColorKeys)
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
        choice(for: item, in: nicknames, defaults: defaultNameKeys) ?? defaultName(for: item)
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
    public mutating func rename(_ item: PortItem, to name: String, among items: [PortItem] = []) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // The field saves on Return or a click away even when nothing was typed.
        guard trimmed != displayName(for: item) else { return }
        save(trimmed.isEmpty || trimmed == defaultName(for: item) ? nil : trimmed, for: item, among: items,
             in: &nicknames, defaults: &defaultNameKeys)
    }

    // MARK: Hiding

    /// The user's choices win over the defaults; a hide wins over a show.
    public func visibility(for item: PortItem) -> Visibility {
        if isPortHidden(item) { return .hidden(.port) }
        if hiddenIdentities.contains(item.identity) { return .hidden(.always) }
        if shownIdentities.contains(item.identity) { return .visible }
        switch item.category {
        case .server, .devApp: return .visible
        case .app: return .hidden(.app)
        case .system: return .hidden(.system)
        }
    }

    /// Hidden with "Hide This Port": this project or app on this port, or any server on it for a hide
    /// saved before hides knew their project.
    public func isPortHidden(_ item: PortItem) -> Bool {
        hiddenPortKeys.contains(Self.portKey(item)) || hiddenPorts.contains(item.port)
    }

    /// Hides this port for this project or app only.
    public mutating func hidePort(_ item: PortItem) {
        hiddenPortKeys.insert(Self.portKey(item))
    }

    public mutating func alwaysHide(_ item: PortItem) {
        hiddenIdentities.insert(item.identity)
        shownIdentities.remove(item.identity)
    }

    /// Undoes whatever hides the item, including the default.
    public mutating func show(_ item: PortItem) {
        hiddenPortKeys.remove(Self.portKey(item))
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
