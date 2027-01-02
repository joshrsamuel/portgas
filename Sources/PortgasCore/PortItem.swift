import Foundation

/// What kind of thing owns a port. Decides default visibility and how Stop behaves.
public enum Category: String, Codable, Sendable {
    /// A command-line server: dev servers, Homebrew services. Visible by default.
    case server
    /// A developer app that serves ports on purpose (Docker, OrbStack, Postgres.app). Visible by default.
    case devApp
    /// Any other app (Spotify, Raycast, editors). Hidden by default.
    case app
    /// A macOS service (AirPlay receiver, rapportd). Hidden by default.
    case system

    public var isVisibleByDefault: Bool { self == .server || self == .devApp }
    /// Apps and Docker need a second click to stop, and only the owning process is stopped.
    public var needsStopConfirmation: Bool { self != .server }
}

/// The `.app` bundle a process belongs to (the outermost one, so helpers count as their app).
public struct AppBundle: Hashable, Sendable {
    public let path: String
    public let name: String
    public let bundleID: String?

    public init(path: String, name: String, bundleID: String?) {
        self.path = path
        self.name = name
        self.bundleID = bundleID
    }
}

/// Raw facts about the process behind a listener.
public struct ProcessFacts: Sendable {
    public var pid: Int32
    public var port: UInt16
    public var processName: String
    public var executablePath: String?
    public var workingDirectory: String?
    public var start: ProcessStart?
    /// The app that started this process directly, with no shell in between (see `Classifier.launchingApp`).
    public var launchedByApp: String?

    public init(pid: Int32, port: UInt16, processName: String, executablePath: String?,
                workingDirectory: String?, start: ProcessStart? = nil, launchedByApp: String? = nil) {
        self.pid = pid
        self.port = port
        self.processName = processName
        self.executablePath = executablePath
        self.workingDirectory = workingDirectory
        self.start = start
        self.launchedByApp = launchedByApp
    }
}

/// One row in the menu.
public struct PortItem: Identifiable, Hashable, Sendable {
    public var id: String { "\(port)-\(pid)" }
    public let port: UInt16
    public let pid: Int32
    public let start: ProcessStart?
    public let processName: String
    public let executablePath: String?
    public let workingDirectory: String?
    public let git: GitInfo?
    public let app: AppBundle?
    public let category: Category
    /// Stable key for the project (the whole repo) or app. Survives port changes.
    public let identity: String
    /// The key of the folder a server runs in, when that's a subfolder of its repo (a monorepo's `apps/web`).
    public let subfolderIdentity: String?
    public let defaultName: String

    public var branch: String? { git?.branch }
    /// Where the server runs: its subfolder's key, else the project's.
    public var folderIdentity: String { subfolderIdentity ?? identity }
    /// `web`, for a server in a repo's `apps/web`.
    public var subfolderName: String? { subfolderIdentity.map { ($0 as NSString).lastPathComponent } }
    /// Apps and Docker, and ssh, whose tunnel may carry other sessions: Stop asks first and signals only this process.
    public var needsStopConfirmation: Bool { category.needsStopConfirmation || processName == "ssh" }
    public var url: URL { URL(string: "http://localhost:\(port)")! }
}
