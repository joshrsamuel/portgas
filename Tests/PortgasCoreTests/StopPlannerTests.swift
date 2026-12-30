import Foundation
import Testing
@testable import PortgasCore

private let me: uid_t = 501

private func node(_ pid: Int32, _ ppid: Int32, _ name: String, exe: String? = nil, args: [String]? = nil, uid: uid_t = me) -> ProcessNode {
    ProcessNode(pid: pid, ppid: ppid, uid: uid, name: name, executablePath: exe ?? "/usr/bin/\(name)", arguments: args ?? [name])
}

private let terminal = node(10, 1, "Terminal", exe: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal")
private let login = node(11, 10, "login", exe: "/usr/bin/login", uid: 0)
private let zsh = node(12, 11, "zsh", exe: "/bin/zsh", args: ["-zsh"])

@Suite("stop planning")
struct StopPlannerTests {
    @Test func npmRunDevStopsTheWrapperAndChildrenButNotTheShell() {
        let npm = node(20, 12, "node", exe: "/opt/homebrew/bin/node", args: ["npm run dev"])
        let sh = node(21, 20, "sh", exe: "/bin/sh", args: ["sh", "-c", "vite"])
        let vite = node(22, 21, "node", exe: "/opt/homebrew/bin/node", args: ["node", "/Users/me/shop/node_modules/.bin/vite"])
        let esbuild = node(23, 22, "esbuild", exe: "/Users/me/shop/node_modules/@esbuild/darwin-arm64/bin/esbuild")
        let plan = StopPlanner.plan(listener: 22, processes: [terminal, login, zsh, npm, sh, vite, esbuild])
        #expect(plan.map(\.pid) == [20, 21, 22, 23])
    }

    @Test func recognizesNpmByItsScriptPath() {
        let npm = node(20, 12, "node", exe: "/usr/local/bin/node",
                       args: ["node", "/usr/local/lib/node_modules/npm/bin/npm-cli.js", "run", "dev"])
        let server = node(21, 20, "node", args: ["node", "server.js"])
        #expect(StopPlanner.plan(listener: 21, processes: [terminal, login, zsh, npm, server]).map(\.pid) == [20, 21])
    }

    @Test func nodemonIsStoppedSoItCannotRespawn() {
        let pnpm = node(20, 12, "node", args: ["node", "/Users/me/Library/pnpm/pnpm.cjs", "dev"])
        let nodemon = node(21, 20, "node", args: ["node", "/Users/me/api/node_modules/.bin/nodemon", "src/index.js"])
        let sh = node(22, 21, "sh", exe: "/bin/sh", args: ["sh", "-c", "node src/index.js"])
        let server = node(23, 22, "node", args: ["node", "src/index.js"])
        let plan = StopPlanner.plan(listener: 23, processes: [terminal, login, zsh, pnpm, nodemon, sh, server])
        #expect(plan.map(\.pid) == [20, 21, 22, 23])
    }

    @Test func nodeWatchModeIsStoppedToo() {
        let watcher = node(25, 12, "node", args: ["node", "--watch", "server.js"])
        let server = node(26, 25, "node", args: ["node", "server.js"])
        #expect(StopPlanner.plan(listener: 26, processes: [terminal, login, zsh, watcher, server]).map(\.pid) == [25, 26])
    }

    @Test func aServerStartedDirectlyStopsOnlyItself() {
        let server = node(30, 12, "python3", args: ["python3", "-m", "http.server"])
        #expect(StopPlanner.plan(listener: 30, processes: [terminal, login, zsh, server]).map(\.pid) == [30])
    }

    @Test func neverClimbsIntoEditorsOrAgents() {
        let editor = node(40, 1, "Code Helper", exe: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper")
        let agent = node(41, 40, "node", exe: "/opt/homebrew/bin/node", args: ["claude"])
        let shell = node(42, 41, "zsh", exe: "/bin/zsh")
        let npm = node(43, 42, "node", args: ["npm run dev"])
        let server = node(44, 43, "node", args: ["node", "next-server"])
        let plan = StopPlanner.plan(listener: 44, processes: [editor, agent, shell, npm, server])
        #expect(plan.map(\.pid) == [43, 44])
    }

    @Test func aShellAboveTheServerIsNeverTheTop() {
        // zsh → sh → server: no wrapper, so only the server.
        let sh = node(50, 12, "sh", exe: "/bin/sh", args: ["sh", "./start.sh"])
        let server = node(51, 50, "ruby", args: ["ruby", "app.rb"])
        #expect(StopPlanner.plan(listener: 51, processes: [terminal, login, zsh, sh, server]).map(\.pid) == [51])
    }

    @Test func reloadersThatRerunTheSameCommandAreStopped() {
        let parent = node(60, 12, "python3", args: ["python3", "app.py"])
        let child = node(61, 60, "python3", args: ["python3", "app.py"])
        #expect(StopPlanner.plan(listener: 61, processes: [terminal, login, zsh, parent, child]).map(\.pid) == [60, 61])
    }

    @Test func otherUsersProcessesAndLaunchdAreNeverIncluded() {
        let rootWrapper = node(70, 1, "npm", uid: 0)
        let server = node(71, 70, "node", args: ["node", "server.js"])
        #expect(StopPlanner.plan(listener: 71, processes: [rootWrapper, server]).map(\.pid) == [71])
        let launched = node(72, 1, "postgres", args: ["postgres", "-D", "/opt/homebrew/var/postgresql@16"])
        let worker = node(73, 72, "postgres", args: ["postgres: checkpointer"])
        #expect(StopPlanner.plan(listener: 72, processes: [launched, worker]).map(\.pid) == [72, 73])
    }

    @Test func appsLaunchedByTheServerAreSpared() {
        let npm = node(80, 12, "node", args: ["npm run dev"])
        let server = node(81, 80, "node", args: ["node", "server.js"])
        let browser = node(82, 81, "Google Chrome", exe: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        #expect(StopPlanner.plan(listener: 81, processes: [terminal, login, zsh, npm, server, browser]).map(\.pid) == [80, 81])
    }

    @Test func unknownListenerPlansNothing() {
        #expect(StopPlanner.plan(listener: 999, processes: [terminal, zsh]).isEmpty)
    }

    @Test(arguments: [
        ("/usr/local/lib/node_modules/npm/bin/npm-cli.js", "npm"),
        ("/Users/me/.yarn/releases/yarn-4.1.0.cjs", "yarn"),
        ("ts-node-dev", "ts-node-dev"),
        ("python3.12", "python3.12"),
        ("/opt/homebrew/lib/node_modules/pnpm/bin/pnpm.cjs", "pnpm"),
        ("-zsh", "zsh"),
        ("nodemon", "nodemon"),
    ])
    func normalizesCommandNames(input: String, expected: String) {
        #expect(StopPlanner.normalize(input) == expected)
    }

    @Test func roles() {
        #expect(StopPlanner.role(of: zsh) == .shell)
        #expect(StopPlanner.role(of: terminal) == .protected)
        #expect(StopPlanner.role(of: node(5, 1, "tmux")) == .protected)
        #expect(StopPlanner.role(of: node(6, 1, "node", args: ["npm run dev"])) == .wrapper)
        #expect(StopPlanner.role(of: node(7, 1, "node", args: ["node", "server.js"])) == .other)
    }
}
