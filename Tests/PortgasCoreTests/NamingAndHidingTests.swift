import Foundation
import Testing
@testable import PortgasCore

let home = "/Users/me"

/// Builds an item the way the scanner does, with fake bundle and git lookups.
func makeItem(
    port: UInt16,
    pid: Int32 = 100,
    name: String = "node",
    exe: String? = "/opt/homebrew/bin/node",
    cwd: String? = "/",
    gitRoots: [String: GitInfo] = [:],
    bundleNames: [String: String] = [:],
    launchedBy: String? = nil
) -> PortItem {
    Classifier.item(
        for: ProcessFacts(pid: pid, port: port, processName: name, executablePath: exe, workingDirectory: cwd,
                          launchedByApp: launchedBy),
        home: home,
        bundle: { path in
            let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            return AppBundle(path: path, name: bundleNames[path] ?? file, bundleID: nil)
        },
        git: { gitRoots[$0] }
    )
}

@Suite("classification and default names")
struct ClassifierTests {
    @Test func spotifyAndRaycastAreHiddenApps() {
        let spotify = makeItem(port: 57621, name: "Spotify",
                               exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        let raycast = makeItem(port: 7265, name: "node",
                               exe: "/Applications/Raycast.app/Contents/Resources/RaycastNodeExtensions_Node/node")
        #expect(spotify.category == .app)
        #expect(raycast.category == .app)
        #expect(raycast.defaultName == "Raycast")
        #expect(Preferences().visibility(for: spotify) == .hidden(.app))
        #expect(Preferences().visibility(for: raycast) == .hidden(.app))
    }

    @Test func raycastsNodeOutsideItsBundleStillCountsAsRaycast() {
        let raycast = makeItem(port: 7265, name: "Raycast Backend",
                               exe: "/Users/me/Library/Application Support/com.raycast.macos/node/runtime/bin/node",
                               cwd: "/", launchedBy: "/Applications/Raycast.app")
        #expect(raycast.category == .app)
        #expect(raycast.defaultName == "Raycast")
        #expect(raycast.identity == "app:/Applications/Raycast.app")
        #expect(Preferences().visibility(for: raycast) == .hidden(.app))
    }

    @Test func aServerAnEditorRunsInAProjectStaysAServer() {
        let item = makeItem(port: 3000, cwd: "/Users/me/code/shop",
                            gitRoots: ["/Users/me/code/shop": GitInfo(root: "/Users/me/code/shop", branch: "main")],
                            launchedBy: "/Applications/Visual Studio Code.app")
        #expect(item.category == .server)
        #expect(item.defaultName == "shop")
    }

    @Test func launchingAppStopsAtShellsAndLaunchd() {
        func node(_ pid: Int32, _ name: String, _ exe: String) -> ProcessNode {
            ProcessNode(pid: pid, ppid: 0, uid: 501, name: name, executablePath: exe, arguments: [])
        }
        let raycast = node(5, "Raycast", "/Applications/Raycast.app/Contents/MacOS/Raycast")
        let zsh = node(6, "zsh", "/bin/zsh")
        let launchd = node(1, "launchd", "/sbin/launchd")
        let terminal = node(7, "Terminal", "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal")
        #expect(Classifier.launchingApp(ancestors: [raycast, launchd]) == "/Applications/Raycast.app")
        #expect(Classifier.launchingApp(ancestors: [zsh, node(8, "login", "/usr/bin/login"), terminal]) == nil)
        #expect(Classifier.launchingApp(ancestors: [launchd]) == nil)
        #expect(Classifier.launchingApp(ancestors: []) == nil)
    }

    @Test func helpersBelongToTheirOutermostApp() {
        let path = "/Users/me/Library/Application Support/discord/app-1/Discord.app/Contents/Frameworks/Discord Helper (Renderer).app/Contents/MacOS/Discord Helper (Renderer)"
        #expect(Classifier.appBundlePath(forExecutable: path) == "/Users/me/Library/Application Support/discord/app-1/Discord.app")
        #expect(Classifier.appBundlePath(forExecutable: "/opt/homebrew/bin/node") == nil)
        #expect(Classifier.appBundlePath(forExecutable: nil) == nil)
        let chrome = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        #expect(Classifier.appBundlePath(forExecutable: chrome) == "/Applications/Google Chrome.app")
    }

    @Test func interpretersInsideBundlesAreNotApps() {
        let pythonOrg = makeItem(port: 8000, name: "Python",
                                 exe: "/Library/Frameworks/Python.framework/Versions/3.13/Resources/Python.app/Contents/MacOS/Python",
                                 cwd: "/Users/me/scratch/site")
        let xcodePython = makeItem(port: 8001, name: "Python",
                                   exe: "/Applications/Xcode.app/Contents/Developer/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python",
                                   cwd: "/Users/me/scratch/site")
        for item in [pythonOrg, xcodePython] {
            #expect(item.app == nil)
            #expect(item.category == .server)
            #expect(item.defaultName == "site")
        }
    }

    @Test func macOSServicesAreHidden() {
        let airplay = makeItem(port: 7000, name: "ControlCenter",
                               exe: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter")
        let rapportd = makeItem(port: 49797, name: "rapportd", exe: "/usr/libexec/rapportd")
        #expect(airplay.category == .system)
        #expect(rapportd.category == .system)
        #expect(Preferences().visibility(for: rapportd) == .hidden(.system))
    }

    @Test func dockerAndHomebrewServicesAreShown() {
        let docker = makeItem(port: 8080, name: "com.docker.backend",
                              exe: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
        let postgres = makeItem(port: 5432, name: "postgres",
                                exe: "/opt/homebrew/Cellar/postgresql@16/16.4/bin/postgres",
                                cwd: "/opt/homebrew/var/postgresql@16")
        let redis = makeItem(port: 6379, name: "redis-server", exe: "/opt/homebrew/opt/redis/bin/redis-server", cwd: "/")
        #expect(docker.category == .devApp)
        #expect(docker.defaultName == "Docker")
        #expect(postgres.category == .server)
        #expect(postgres.defaultName == "postgresql@16")
        #expect(redis.defaultName == "redis-server")
        for item in [docker, postgres, redis] {
            #expect(Preferences().visibility(for: item) == .visible)
        }
    }

    @Test func noPortRangeFiltering() {
        let low = makeItem(port: 80, cwd: "/Users/me/code/site")
        let high = makeItem(port: 65000, cwd: "/Users/me/code/site")
        #expect(Preferences().visibility(for: low) == .visible)
        #expect(Preferences().visibility(for: high) == .visible)
    }

    @Test func defaultNamePrefersGitRepoFolder() {
        let item = makeItem(port: 3000, cwd: "/Users/me/code/shop/apps/web",
                            gitRoots: ["/Users/me/code/shop/apps/web": GitInfo(root: "/Users/me/code/shop", branch: "main")])
        #expect(item.defaultName == "shop")
        #expect(item.branch == "main")
    }

    @Test func defaultNameFallsBackToAppThenFolderThenProcess() {
        let app = makeItem(port: 1, exe: "/Applications/Figma.app/Contents/MacOS/Figma", cwd: "/Users/me/code/x",
                           gitRoots: ["/Users/me/code/x": GitInfo(root: "/Users/me/code/x", branch: "main")])
        #expect(app.defaultName == "Figma")
        #expect(app.git == nil) // an app's working folder says nothing about it

        #expect(makeItem(port: 2, cwd: "/Users/me/scratch/demo").defaultName == "demo")
        #expect(makeItem(port: 3, cwd: home).defaultName == "node")
        #expect(makeItem(port: 4, cwd: "/").defaultName == "node")
        #expect(makeItem(port: 5, exe: nil, cwd: nil).defaultName == "node")
    }

    @Test func identityFollowsFolderAppOrExecutable() {
        #expect(makeItem(port: 3000, cwd: "/Users/me/code/shop").identity == "dir:/Users/me/code/shop")
        #expect(makeItem(port: 3000, cwd: "/Users/me/code/shop/").identity == "dir:/Users/me/code/shop")
        #expect(makeItem(port: 1, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify").identity == "app:/Applications/Spotify.app")
        #expect(makeItem(port: 1, exe: "/usr/local/bin/cloudflared", cwd: home).identity == "exe:/usr/local/bin/cloudflared")
    }

    @Test func urlUsesLocalhost() {
        #expect(makeItem(port: 5173).url.absoluteString == "http://localhost:5173")
    }
}

@Suite("hiding")
struct HidingTests {
    @Test func hideThisPortHidesOnlyThatPort() {
        var prefs = Preferences()
        let a = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        let b = makeItem(port: 3001, cwd: "/Users/me/code/shop")
        prefs.hidePort(a)
        #expect(prefs.visibility(for: a) == .hidden(.port))
        #expect(prefs.visibility(for: b) == .visible)
    }

    @Test func alwaysHideSurvivesPortChanges() {
        var prefs = Preferences()
        prefs.alwaysHide(makeItem(port: 3000, cwd: "/Users/me/code/shop"))
        let moved = makeItem(port: 4123, pid: 999, cwd: "/Users/me/code/shop")
        #expect(prefs.visibility(for: moved) == .hidden(.always))
    }

    @Test func alwaysHideAnAppSurvivesPortChanges() {
        var prefs = Preferences()
        let docker = makeItem(port: 8080, exe: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
        prefs.alwaysHide(docker)
        let moved = makeItem(port: 9090, pid: 5, exe: "/Applications/Docker.app/Contents/MacOS/com.docker.backend")
        #expect(prefs.visibility(for: moved) == .hidden(.always))
    }

    @Test func showUndoesEveryKindOfHiding() {
        var prefs = Preferences()
        let server = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        prefs.hidePort(server)
        prefs.alwaysHide(server)
        prefs.show(server)
        #expect(prefs.visibility(for: server) == .visible)
        #expect(prefs.shownIdentities.isEmpty) // visible by default, no override needed

        let spotify = makeItem(port: 57621, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        prefs.show(spotify)
        #expect(prefs.visibility(for: spotify) == .visible)
        let spotifyMoved = makeItem(port: 1234, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        #expect(prefs.visibility(for: spotifyMoved) == .visible)
    }

    @Test func userHidesWinOverUserShows() {
        var prefs = Preferences()
        let spotify = makeItem(port: 57621, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        prefs.show(spotify)
        prefs.hidePort(spotify)
        #expect(prefs.visibility(for: spotify) == .hidden(.port))
        prefs.alwaysHide(spotify)
        prefs.hiddenPorts.removeAll()
        #expect(prefs.visibility(for: spotify) == .hidden(.always))
    }
}

@Suite("naming")
struct NamingTests {
    @Test func renameAndClear() {
        var prefs = Preferences()
        let item = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        #expect(prefs.displayName(for: item) == "shop")
        prefs.rename(item, to: "  Storefront  ")
        #expect(prefs.displayName(for: item) == "Storefront")
        prefs.rename(item, to: "   ")
        #expect(prefs.displayName(for: item) == "shop")
        #expect(!prefs.hasNickname(item))
    }

    @Test func renamingToTheDefaultStoresNothing() {
        var prefs = Preferences()
        let item = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        prefs.rename(item, to: "shop")
        #expect(prefs.nicknames.isEmpty)
    }

    @Test func nicknameFollowsTheServerToANewPort() {
        var prefs = Preferences()
        prefs.rename(makeItem(port: 3000, cwd: "/Users/me/code/shop"), to: "Storefront")
        let moved = makeItem(port: 3002, pid: 4242, cwd: "/Users/me/code/shop")
        #expect(prefs.displayName(for: moved) == "Storefront")
    }

    @Test func portsSharingAFolderShareAName() {
        var prefs = Preferences()
        prefs.rename(makeItem(port: 3000, cwd: "/Users/me/code/shop"), to: "Storefront")
        #expect(prefs.displayName(for: makeItem(port: 24678, pid: 7, cwd: "/Users/me/code/shop")) == "Storefront")
        #expect(prefs.displayName(for: makeItem(port: 3000, cwd: "/Users/me/code/blog")) == "blog")
    }

    @Test func choicesSurviveARestart() throws {
        let suite = "portgas-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var prefs = Preferences()
        let item = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        prefs.rename(item, to: "Storefront")
        prefs.hidePort(makeItem(port: 9229))
        prefs.alwaysHide(makeItem(port: 1, cwd: "/Users/me/code/noisy"))
        PreferencesStore(defaults: defaults).save(prefs)

        let reloaded = PreferencesStore(defaults: defaults).load()
        #expect(reloaded == prefs)
        #expect(reloaded.displayName(for: makeItem(port: 3999, cwd: "/Users/me/code/shop")) == "Storefront")
    }

    @Test func corruptStoredDataFallsBackToDefaults() throws {
        let suite = "portgas-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not json".utf8), forKey: "preferences.v1")
        #expect(PreferencesStore(defaults: defaults).load() == Preferences())
    }
}
