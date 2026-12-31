import Foundation
import Testing
@testable import PortgasCore

@Suite("lsof parsing")
struct LsofParserTests {
    @Test func parsesProcessesAndPorts() {
        let output = """
        p990
        crapportd
        f10
        n*:62241
        f11
        n*:62241
        p76471
        cnode
        f23
        n127.0.0.1:3000
        f24
        n[::1]:3000
        p512
        cpostgres
        f7
        n[::1]:5432
        f8
        n127.0.0.1:5432

        """
        let listeners = LsofParser.parse(output)
        #expect(listeners == [
            Listener(pid: 76471, port: 3000, command: "node"),
            Listener(pid: 512, port: 5432, command: "postgres"),
            Listener(pid: 990, port: 62241, command: "rapportd"),
        ])
    }

    @Test func keepsDifferentProcessesOnTheSamePort() {
        let output = "p1\ncone\nn*:8080\np2\nctwo\nn*:8080\n"
        #expect(LsofParser.parse(output).map(\.pid) == [1, 2])
    }

    @Test func ignoresConnectionsAndJunk() {
        let output = "p9\ncx\nn127.0.0.1:51000->127.0.0.1:443\nn*:*\nnnonsense\nn*:0\nzzz\n"
        #expect(LsofParser.parse(output).isEmpty)
    }

    @Test func ignoresNamesBeforeAnyProcess() {
        #expect(LsofParser.parse("n*:3000\n").isEmpty)
    }

    @Test func emptyOutputMeansNoPorts() {
        #expect(LsofParser.parse("").isEmpty)
    }

    @Test(arguments: [
        ("*:3000", UInt16(3000)),
        ("127.0.0.1:8080", 8080),
        ("[::1]:5173", 5173),
        ("[fe80::1%lo0]:631", 631),
        ("*:65535", 65535),
    ])
    func portFromName(name: String, port: UInt16) {
        #expect(LsofParser.port(fromName: name) == port)
    }

    @Test func argumentsSelectOnlyTheUsersListeningTCPSockets() {
        let args = LsofParser.arguments(uid: 501)
        #expect(args.contains("-a"))
        #expect(args.contains("-sTCP:LISTEN"))
        #expect(args.contains("501"))
    }

    @Test func forkedWorkersCollapseIntoTheirMaster() {
        // gunicorn -w 2 on :8000 (master 100, workers 101 and 102), plus a server the master started on :3000,
        // and two unrelated processes sharing :5000 (one on IPv4, one on IPv6).
        let listeners = [
            Listener(pid: 100, port: 8000, command: "python3"),
            Listener(pid: 101, port: 8000, command: "python3"),
            Listener(pid: 102, port: 8000, command: "python3"),
            Listener(pid: 200, port: 3000, command: "node"),
            Listener(pid: 300, port: 5000, command: "a"),
            Listener(pid: 301, port: 5000, command: "b"),
        ]
        let parents: [Int32: Int32] = [100: 50, 101: 100, 102: 100, 200: 100, 300: 50, 301: 50, 50: 1]
        let kept = PortScanner.collapsingForks(listeners) { parents[$0] }
        #expect(kept.map(\.pid) == [100, 200, 300, 301])
    }
}

@Suite("process arguments")
struct ProcessArgumentsTests {
    private func buffer(argc: Int32, exec: String, args: [String], env: [String] = ["HOME=/Users/me"]) -> [UInt8] {
        var bytes = withUnsafeBytes(of: argc) { Array($0) }
        bytes += Array(exec.utf8) + [0, 0, 0, 0]
        for arg in args + env { bytes += Array(arg.utf8) + [0] }
        return bytes
    }

    @Test func readsArgumentsAndSkipsEnvironment() {
        let data = buffer(argc: 3, exec: "/usr/local/bin/node", args: ["node", "/usr/local/lib/node_modules/npm/bin/npm-cli.js", "run"])
        #expect(ProcessArguments.parse(data) == ["node", "/usr/local/lib/node_modules/npm/bin/npm-cli.js", "run"])
    }

    @Test func handlesRewrittenProcessTitles() {
        let data = buffer(argc: 1, exec: "/opt/homebrew/bin/node", args: ["npm run dev"])
        #expect(ProcessArguments.parse(data) == ["npm run dev"])
    }

    @Test func toleratesTruncatedAndEmptyBuffers() {
        #expect(ProcessArguments.parse([]).isEmpty)
        #expect(ProcessArguments.parse([1, 0]).isEmpty)
        let truncated = Array(buffer(argc: 5, exec: "/bin/x", args: ["x", "y"], env: []))
        #expect(ProcessArguments.parse(truncated) == ["x", "y"])
    }
}

@Suite("git")
struct GitTests {
    @Test(arguments: [
        ("ref: refs/heads/main\n", "main" as String?),
        ("ref: refs/heads/feature/login-page", "feature/login-page"),
        ("3f2a9c1d8e7b6a5f4e3d2c1b0a9f8e7d6c5b4a39\n", "3f2a9c1"),
        ("", nil),
        ("garbage", nil),
    ])
    func branchFromHEAD(contents: String, branch: String?) {
        #expect(Git.branch(fromHEAD: contents) == branch)
    }

    @Test func findsTheRepoRootFromASubfolder() throws {
        let root = try TempDir()
        try root.write("app/.git/HEAD", "ref: refs/heads/dev\n")
        try root.mkdir("app/packages/web")
        let info = Git.info(for: root.path("app/packages/web"), home: "/nonexistent-home")
        #expect(info == GitInfo(root: root.path("app"), branch: "dev"))
    }

    @Test func followsWorktreeGitFiles() throws {
        let root = try TempDir()
        try root.write("main/.git/worktrees/wt/HEAD", "ref: refs/heads/hotfix\n")
        try root.write("wt/.git", "gitdir: ../main/.git/worktrees/wt\n")
        let info = Git.info(for: root.path("wt"), home: "/nonexistent-home")
        #expect(info?.branch == "hotfix")
        #expect(info?.root == root.path("wt"))
    }

    @Test func neverTreatsHomeAsAProject() throws {
        let root = try TempDir()
        try root.write("home/.git/HEAD", "ref: refs/heads/main\n")
        try root.mkdir("home/code/plain-folder")
        #expect(Git.info(for: root.path("home/code/plain-folder"), home: root.path("home")) == nil)
    }
}

/// A throwaway folder, removed when the test ends.
final class TempDir {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("portgas-tests-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    func path(_ relative: String) -> String { url.appendingPathComponent(relative).path }

    func mkdir(_ relative: String) throws {
        try FileManager.default.createDirectory(atPath: path(relative), withIntermediateDirectories: true)
    }

    func write(_ relative: String, _ contents: String) throws {
        let file = url.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file, atomically: true, encoding: .utf8)
    }
}
