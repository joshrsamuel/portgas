import Foundation

public struct GitInfo: Hashable, Sendable {
    /// The folder that holds `.git`.
    public let root: String
    /// Branch name, a short commit hash when detached, or nil if HEAD can't be read.
    public let branch: String?

    public init(root: String, branch: String?) {
        self.root = root
        self.branch = branch
    }
}

public enum Git {
    /// Folders that are never treated as a project, even if they hold a repo
    /// (a dotfiles repo in home, or Homebrew's own checkout).
    public static func excludedRoots(home: String) -> Set<String> {
        ["/", home, "/opt/homebrew", "/usr/local"]
    }

    /// Walks up from `directory` to the nearest repo root.
    public static func info(for directory: String, home: String, fileManager: FileManager = .default) -> GitInfo? {
        let excluded = excludedRoots(home: home)
        var url = URL(fileURLWithPath: directory).standardizedFileURL
        for _ in 0..<64 {
            let path = url.path
            if excluded.contains(path) { return nil }
            let dotGit = url.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) {
                let gitDir = isDirectory.boolValue ? dotGit : resolveGitFile(dotGit, relativeTo: url)
                let head = gitDir.flatMap { try? String(contentsOf: $0.appendingPathComponent("HEAD"), encoding: .utf8) }
                return GitInfo(root: path, branch: head.flatMap(branch(fromHEAD:)))
            }
            let parent = url.deletingLastPathComponent()
            if parent.path == path { return nil }
            url = parent
        }
        return nil
    }

    /// `ref: refs/heads/main` → `main`; a detached hash → its first 7 characters.
    public static func branch(fromHEAD contents: String) -> String? {
        let text = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("ref:") {
            let ref = text.dropFirst(4).trimmingCharacters(in: .whitespaces)
            let prefix = "refs/heads/"
            return ref.hasPrefix(prefix) ? String(ref.dropFirst(prefix.count)) : ref
        }
        let isHash = text.count >= 7 && text.allSatisfy(\.isHexDigit)
        return isHash ? String(text.prefix(7)) : nil
    }

    /// Worktrees and submodules use a `.git` file: `gitdir: <path>`.
    private static func resolveGitFile(_ file: URL, relativeTo folder: URL) -> URL? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("gitdir:") else { return nil }
        let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path).standardizedFileURL
    }
}
