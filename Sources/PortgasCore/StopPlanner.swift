import Foundation

/// A process in the tree, with what's needed to decide whether to stop it.
public struct ProcessNode: Hashable, Sendable {
    public let pid: Int32
    public let ppid: Int32
    public let uid: uid_t
    public let name: String
    public let executablePath: String?
    public let arguments: [String]
    public let start: ProcessStart

    public init(pid: Int32, ppid: Int32, uid: uid_t, name: String, executablePath: String?,
                arguments: [String], start: ProcessStart = ProcessStart(seconds: 0, microseconds: 0)) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.name = name
        self.executablePath = executablePath
        self.arguments = arguments
        self.start = start
    }
}

/// A process to signal, pinned to its start time so a reused pid is never hit.
public struct StopTarget: Hashable, Sendable {
    public let pid: Int32
    public let start: ProcessStart

    public init(pid: Int32, start: ProcessStart) {
        self.pid = pid
        self.start = start
    }
}

public enum ProcessRole: Equatable, Sendable {
    /// npm, pnpm, yarn, nodemon and friends: they run the server and may respawn it.
    case wrapper
    /// A shell running a script or a `-c` command: passed through on the way up, never the top of what gets stopped.
    case shell
    /// Terminals, editors, multiplexers, launchd and interactive shells: never stopped.
    case protected
    case other
}

/// Decides which processes to stop so a dev server's port is freed and stays free.
public enum StopPlanner {
    static let wrappers: Set<String> = [
        "npm", "npx", "pnpm", "pnpx", "yarn", "yarnpkg", "bun", "bunx", "deno",
        "nodemon", "node-dev", "ts-node-dev", "tsx", "next", "nuxi", "nest",
        "watchexec", "cargo-watch", "air", "uv", "poetry", "pipenv", "bundle",
    ]
    static let shells: Set<String> = ["sh", "bash", "zsh", "fish", "dash", "ksh", "tcsh", "csh", "nu"]
    static let protectedNames: Set<String> = ["launchd", "login", "tmux", "screen", "sshd", "mosh-server", "zellij"]
    static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3", "ruby"]

    /// Processes to stop, root first. Shells, terminals and editors above the server are never included.
    /// `otherServers` are the pids listening on other ports: a wrapper running any of them besides this
    /// server (`pnpm -r dev`, `concurrently`) is left running, so stopping one app never stops its siblings.
    public static func plan(listener pid: Int32, processes: [ProcessNode], otherServers: Set<Int32> = []) -> [ProcessNode] {
        let byPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        guard let listener = byPID[pid] else { return [] }
        var children: [Int32: [ProcessNode]] = [:]
        for node in processes { children[node.ppid, default: []].append(node) }

        func servers(under node: ProcessNode) -> Set<Int32> {
            var found: Set<Int32> = []
            var queue = [node]
            var visited: Set<Int32> = []
            while let next = queue.popLast() {
                guard visited.insert(next.pid).inserted else { continue }
                if otherServers.contains(next.pid) { found.insert(next.pid) }
                queue.append(contentsOf: children[next.pid] ?? [])
            }
            return found
        }

        // Climb through wrappers (and the `sh -c` between them) to the topmost wrapper.
        var root = listener
        var current = listener
        var rootServers = otherServers.isEmpty ? [] : servers(under: listener)
        for _ in 0..<16 {
            guard current.ppid > 1, let parent = byPID[current.ppid], parent.uid == listener.uid else { break }
            let role = role(of: parent, listener: listener)
            if role == .wrapper {
                let parentServers = otherServers.isEmpty ? [] : servers(under: parent)
                guard parentServers.isSubset(of: rootServers) else { break }
                root = parent
                rootServers = parentServers
            } else if role != .shell {
                break
            }
            current = parent
        }

        // Stop the root and everything under it, except anything protected.
        var result: [ProcessNode] = []
        var queue = [root]
        var visited: Set<Int32> = []
        while !queue.isEmpty {
            let node = queue.removeFirst()
            guard node.pid > 1, visited.insert(node.pid).inserted else { continue }
            if node.pid != listener.pid, role(of: node, listener: listener) == .protected { continue }
            result.append(node)
            queue.append(contentsOf: (children[node.pid] ?? []).sorted { $0.pid < $1.pid })
        }
        return result
    }

    public static func role(of node: ProcessNode, listener: ProcessNode? = nil) -> ProcessRole {
        if node.pid <= 1 { return .protected }
        if Classifier.appBundlePath(forExecutable: node.executablePath) != nil { return .protected }
        let names = commandNames(of: node)
        if !names.isDisjoint(with: protectedNames) { return .protected }
        if !names.isDisjoint(with: wrappers) { return .wrapper }
        // Watch modes restart the server: `node --watch`, `bun --hot`, `deno run --watch`.
        if !names.isDisjoint(with: interpreters),
           node.arguments.dropFirst().contains(where: { $0 == "--watch" || $0 == "--hot" || $0.hasPrefix("--watch=") }) {
            return .wrapper
        }
        // A reloader that re-runs its own command line (Flask, Werkzeug and similar).
        if let listener, node.pid != listener.pid, !node.arguments.isEmpty, node.arguments == listener.arguments {
            return .wrapper
        }
        if !names.isDisjoint(with: shells) { return isInteractiveShell(node) ? .protected : .shell }
        return .other
    }

    /// A shell someone is typing in: no script and no `-c` command, only flags (`-zsh`, `zsh -l`, `bash -i`).
    /// Arguments that can't be read count as interactive, so an unknown shell is never stopped.
    static func isInteractiveShell(_ node: ProcessNode) -> Bool {
        node.arguments.dropFirst().allSatisfy { $0.hasPrefix("-") && !isCommandFlag($0) }
    }

    /// `-c`, or a cluster of short flags that includes it (`-lc`, `-ec`).
    private static func isCommandFlag(_ argument: String) -> Bool {
        !argument.hasPrefix("--") && argument.dropFirst().contains("c")
    }

    /// The names a process goes by: its own name, argv[0] (which npm overwrites with "npm run dev"),
    /// and the script an interpreter runs (`node …/npm-cli.js` → `npm`).
    static func commandNames(of node: ProcessNode) -> Set<String> {
        var names: Set<String> = [normalize(node.name)]
        if let path = node.executablePath { names.insert(normalize(path)) }
        if let first = node.arguments.first {
            names.insert(normalize(first))
            if let word = first.split(separator: " ").first { names.insert(normalize(String(word))) }
        }
        if node.arguments.count > 1, !names.isDisjoint(with: interpreters) {
            names.insert(normalize(node.arguments[1]))
        }
        names.remove("")
        return names
    }

    /// `/usr/local/lib/node_modules/npm/bin/npm-cli.js` → `npm`; `-zsh` → `zsh`; `yarn-4.1.0.cjs` → `yarn`.
    static func normalize(_ value: String) -> String {
        var name = (value as NSString).lastPathComponent.lowercased()
        if name.hasPrefix("-") { name.removeFirst() }
        for ext in [".js", ".cjs", ".mjs", ".ts"] where name.hasSuffix(ext) {
            name.removeLast(ext.count)
        }
        if name.hasSuffix("-cli") { name.removeLast(4) }
        // Versioned releases: `yarn-4.1.0` → `yarn`.
        if let dash = name.lastIndex(of: "-"),
           let first = name[name.index(after: dash)...].first, first.isNumber,
           name[name.index(after: dash)...].allSatisfy({ $0.isNumber || $0 == "." }) {
            name = String(name[..<dash])
        }
        return name
    }
}
