import Foundation

/// Turns process facts into a named, categorized `PortItem`.
public enum Classifier {
    /// Apps whose job is to serve local ports. Matched on the bundle's file name or ID, lowercased.
    static let devAppNames: Set<String> = [
        "docker", "orbstack", "rancher desktop", "podman desktop", "postgres", "dbngin",
        "herd", "mamp", "mamp pro", "local", "colima",
    ]
    static let devAppBundleIDs: Set<String> = [
        "com.docker.docker", "dev.kdrag0n.macvirt", "com.postgresapp.postgres2", "io.rancherdesktop.app",
    ]
    static let systemPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]

    public typealias BundleLookup = (_ bundlePath: String) -> AppBundle
    public typealias GitLookup = (_ directory: String) -> GitInfo?

    public static func item(
        for facts: ProcessFacts,
        home: String,
        bundle: BundleLookup = Classifier.readBundle,
        git: GitLookup? = nil
    ) -> PortItem {
        let ownApp = appBundlePath(forExecutable: facts.executablePath).map(bundle)
        let cwd = meaningfulDirectory(facts.workingDirectory, home: home)
        let gitLookup = git ?? { Git.info(for: $0, home: home) }
        // Apps aren't projects: their working folder says nothing about them.
        let gitInfo = (ownApp == nil) ? cwd.flatMap(gitLookup) : nil
        // A helper an app runs from outside its bundle (Raycast's Node) belongs to that app,
        // unless it's working in a git project (an editor running your server).
        let app = ownApp ?? (gitInfo == nil ? facts.launchedByApp.map(bundle) : nil)
        let category = category(executablePath: facts.executablePath, app: app)
        let processName = facts.executablePath.map { ($0 as NSString).lastPathComponent } ?? facts.processName
        // A repo is one project, whichever of its folders a server runs in (a monorepo's apps/web and apps/api).
        let project = gitInfo?.root ?? cwd
        let subfolder = gitInfo.flatMap { subfolder(cwd, of: $0.root) }

        return PortItem(
            port: facts.port,
            pid: facts.pid,
            start: facts.start,
            processName: processName,
            executablePath: facts.executablePath,
            workingDirectory: facts.workingDirectory,
            git: gitInfo,
            app: app,
            category: category,
            identity: identity(app: app, directory: project, executablePath: facts.executablePath, processName: processName),
            subfolderIdentity: subfolder.map { "dir:\($0)" },
            defaultName: defaultName(git: gitInfo, subfolder: subfolder, app: app, directory: cwd, processName: processName)
        )
    }

    /// `directory` if it's inside `root`, nil if it is the root. Standardized the way `Git.info` standardizes
    /// the root, which can drop a leading `/private`; otherwise a repo in `/tmp` would look like its own subfolder.
    static func subfolder(_ directory: String?, of root: String) -> String? {
        guard let directory, directory != root else { return nil }
        let path = URL(fileURLWithPath: directory).standardizedFileURL.path
        return path.hasPrefix(root + "/") ? path : nil
    }

    /// Git repo folder (and the subfolder, as `shop › web`), else app name, else working folder, else process name.
    public static func defaultName(git: GitInfo?, subfolder: String? = nil, app: AppBundle?, directory: String?,
                                   processName: String) -> String {
        if let git {
            let repo = (git.root as NSString).lastPathComponent
            return subfolder.map { "\(repo) › \(($0 as NSString).lastPathComponent)" } ?? repo
        }
        if let app { return app.name }
        if let directory { return (directory as NSString).lastPathComponent }
        return processName
    }

    /// Projects are keyed by their folder (the git repo, else the working folder), apps by bundle,
    /// everything else by executable.
    public static func identity(app: AppBundle?, directory: String?, executablePath: String?, processName: String) -> String {
        if let app { return "app:\(app.path)" }
        if let directory { return "dir:\(directory)" }
        return "exe:\(executablePath ?? processName)"
    }

    public static func category(executablePath: String?, app: AppBundle?) -> Category {
        let path = executablePath ?? ""
        if systemPrefixes.contains(where: path.hasPrefix) { return .system }
        guard let app else { return .server }
        let fileName = ((app.path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
        if devAppNames.contains(fileName) || devAppNames.contains(app.name.lowercased()) { return .devApp }
        if let id = app.bundleID?.lowercased(), devAppBundleIDs.contains(id) { return .devApp }
        return .app
    }

    /// `/Applications/Spotify.app/Contents/Frameworks/Spotify Helper.app/...` → `/Applications/Spotify.app`.
    /// Command-line tools that merely live in a bundle aren't apps: Python.framework's `Python.app`,
    /// and the toolchain inside `Xcode.app/Contents/Developer`.
    /// A few apps run from a bundle without the extension (`Steam.AppBundle/Steam/Contents/MacOS/steam_osx`),
    /// so a folder with no extension that's laid out like an app counts as one too. Anything with another
    /// extension (`.appex`, `.xpc`, a plug-in) is laid out the same way but isn't an app.
    public static func appBundlePath(forExecutable path: String?) -> String? {
        guard let path else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        for (index, component) in parts.enumerated() {
            if component.hasSuffix(".framework") { return nil }
            let isLaidOutLikeAnApp = parts.count > index + 3 && !component.contains(".") && parts[index + 1] == "Contents"
                && (parts[index + 2] == "MacOS" || parts[index + 2] == "Frameworks")
            guard component.hasSuffix(".app") || isLaidOutLikeAnApp else { continue }
            if parts.count > index + 2, parts[index + 1] == "Contents", parts[index + 2] == "Developer" { return nil }
            return "/" + parts[...index].joined(separator: "/")
        }
        return nil
    }

    /// Walks up from the parent (nearest first). Returns the bundle path of the first app reached,
    /// or nil if a shell, terminal session or launchd comes first: then a person started it.
    public static func launchingApp(ancestors: [ProcessNode]) -> String? {
        for ancestor in ancestors.prefix(8) {
            if ancestor.pid <= 1 { return nil }
            if let bundle = appBundlePath(forExecutable: ancestor.executablePath) { return bundle }
            let names = StopPlanner.commandNames(of: ancestor)
            if !names.isDisjoint(with: StopPlanner.shells) || !names.isDisjoint(with: StopPlanner.protectedNames) {
                return nil
            }
        }
        return nil
    }

    /// A working folder worth naming something after: not `/`, not home.
    public static func meaningfulDirectory(_ directory: String?, home: String) -> String? {
        guard let directory, !directory.isEmpty else { return nil }
        let normalized = directory.count > 1 && directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        if normalized == "/" || normalized == home { return nil }
        return normalized
    }

    public static func readBundle(_ path: String) -> AppBundle {
        let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any]
        let fallback = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let name = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String) ?? fallback
        return AppBundle(path: path, name: name.isEmpty ? fallback : name, bundleID: info?["CFBundleIdentifier"] as? String)
    }
}
