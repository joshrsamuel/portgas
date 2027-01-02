import Foundation

/// A release newer than the running version.
public struct Release: Codable, Equatable, Sendable {
    public let version: String
    /// The release's page on GitHub, where the DMG is.
    public let url: URL

    public init(version: String, url: URL) {
        self.version = version
        self.url = url
    }
}

/// Asks GitHub for the latest release. One plain request: no cookies, no identifiers, nothing about
/// the Mac or its servers, only a User-Agent naming the version.
public enum UpdateCheck {
    public static let latestURL = URL(string: "https://api.github.com/repos/joshrsamuel/portgas/releases/latest")!
    /// The least time between checks.
    public static let interval: TimeInterval = 6 * 60 * 60
    /// Sooner after a check that failed, so one made offline doesn't cost the whole interval.
    public static let retryInterval: TimeInterval = 60 * 60

    public static func isDue(lastChecked: Date?, failed: Bool = false, now: Date = Date()) -> Bool {
        guard let lastChecked else { return true }
        // A clock set back counts as due, so a wrong date can't stop checks for good.
        return now.timeIntervalSince(lastChecked) >= (failed ? retryInterval : interval) || now < lastChecked
    }

    /// The latest release, if it's newer than `current`; `nil` when it isn't. Throws when GitHub can't be
    /// reached or doesn't answer, so a failed check never hides an update found earlier.
    public static func fetch(current: String) async throws -> Release? {
        var request = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Portgas/\(current)", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return newer(than: current, in: data)
    }

    /// Reads GitHub's latest-release JSON. Drafts, prereleases and links off github.com are ignored.
    public static func newer(than current: String, in json: Data) -> Release? {
        struct Latest: Decodable {
            let tag_name: String
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
        }
        guard let latest = try? JSONDecoder().decode(Latest.self, from: json),
              latest.draft != true, latest.prerelease != true,
              latest.html_url.scheme == "https", latest.html_url.host == "github.com" else { return nil }
        let version = String(latest.tag_name.drop { $0 == "v" || $0 == "V" })
        guard isVersion(version, newerThan: current) else { return nil }
        return Release(version: version, url: latest.html_url)
    }

    /// Compares dotted numbers: 1.10 is newer than 1.9, and 1.0 equals 1.0.0. A leading "v" and
    /// anything after a "-" are ignored.
    public static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let (x, y) = (numbers(a), numbers(b))
        for i in 0..<max(x.count, y.count) {
            let (p, q) = (i < x.count ? x[i] : 0, i < y.count ? y[i] : 0)
            if p != q { return p > q }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int] {
        let core = version.drop { $0 == "v" || $0 == "V" }.split(separator: "-").first ?? ""
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }
}

/// Whether to check, when the last check was, and what it found. Kept apart from `Preferences`,
/// which holds only choices about servers.
public struct UpdateStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// On unless the user turned it off.
    public var enabled: Bool {
        get { defaults.object(forKey: "updates.enabled") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "updates.enabled") }
    }

    public var lastChecked: Date? {
        get { defaults.object(forKey: "updates.lastChecked") as? Date }
        nonmutating set { defaults.set(newValue, forKey: "updates.lastChecked") }
    }

    /// Whether the last check got no answer.
    public var lastCheckFailed: Bool {
        get { defaults.bool(forKey: "updates.lastCheckFailed") }
        nonmutating set { defaults.set(newValue, forKey: "updates.lastCheckFailed") }
    }

    /// Remembered, so an update found yesterday still shows after a relaunch.
    public var available: Release? {
        get { defaults.data(forKey: "updates.available").flatMap { try? JSONDecoder().decode(Release.self, from: $0) } }
        nonmutating set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "updates.available") }
    }
}
