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

    @Test func steamIsAnAppWithoutTheAppExtension() {
        let bundle = "/Users/me/Library/Application Support/Steam/Steam.AppBundle/Steam"
        let steam = makeItem(port: 27036, name: "steam_osx", exe: "\(bundle)/Contents/MacOS/steam_osx",
                             cwd: "\(bundle)/Contents/MacOS")
        #expect(steam.category == .app)
        #expect(steam.defaultName == "Steam")
        #expect(steam.needsStopConfirmation)
        #expect(Preferences().visibility(for: steam) == .hidden(.app))
        // Its helpers count as Steam, not as apps of their own.
        #expect(Classifier.appBundlePath(
            forExecutable: "\(bundle)/Contents/Frameworks/Steam Helper.app/Contents/MacOS/Steam Helper") == bundle)
    }

    @Test func aProgramBesideAContentsFolderIsNotAnApp() {
        #expect(Classifier.appBundlePath(forExecutable: "/Users/me/code/site/Contents/server") == nil)
        #expect(Classifier.appBundlePath(forExecutable: "/Users/me/code/site/Contents/MacOS") == nil)
        #expect(Classifier.appBundlePath(
            forExecutable: "/Library/Frameworks/X.framework/Versions/A/XPCServices/Y.xpc/Contents/MacOS/Y") == nil)
        #expect(Classifier.appBundlePath(
            forExecutable: "/System/Library/ExtensionKit/Extensions/Y.appex/Contents/MacOS/Y") == nil)
        #expect(Classifier.appBundlePath(
            forExecutable: "/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/bin/java") == nil)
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
        #expect(item.defaultName == "shop › web")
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

@Suite("stop confirmation")
struct StopConfirmationTests {
    @Test func sshAsksFirstLikeAnApp() {
        #expect(makeItem(port: 8080, name: "ssh", exe: "/usr/bin/ssh").needsStopConfirmation)
        #expect(!makeItem(port: 3000).needsStopConfirmation)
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

    @Test func hideThisPortLeavesAnotherProjectOnThatPortAlone() {
        var prefs = Preferences()
        prefs.hidePort(makeItem(port: 4310, cwd: "/Users/me/code/shop"))
        let restarted = makeItem(port: 4310, pid: 321, cwd: "/Users/me/code/shop")
        let blog = makeItem(port: 4310, pid: 654, cwd: "/Users/me/code/blog")
        #expect(prefs.visibility(for: restarted) == .hidden(.port))
        #expect(prefs.visibility(for: blog) == .visible)
    }

    @Test func hideThisPortIsPerSubfolderInARepo() {
        let git = GitInfo(root: "/Users/me/code/acme", branch: "main")
        let repo = ["/Users/me/code/acme/apps/web": git, "/Users/me/code/acme/apps/api": git]
        var prefs = Preferences()
        prefs.hidePort(makeItem(port: 3000, cwd: "/Users/me/code/acme/apps/web", gitRoots: repo))
        let web = makeItem(port: 3000, pid: 6, cwd: "/Users/me/code/acme/apps/web", gitRoots: repo)
        let api = makeItem(port: 3000, pid: 7, cwd: "/Users/me/code/acme/apps/api", gitRoots: repo)
        #expect(web.subfolderName == "web")
        #expect(prefs.visibility(for: web) == .hidden(.port))
        #expect(prefs.visibility(for: api) == .visible)
    }

    @Test func hideThisPortForAnAppFollowsTheApp() {
        var prefs = Preferences()
        let spotify = makeItem(port: 57621, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        prefs.show(spotify)
        prefs.hidePort(spotify)
        let relaunched = makeItem(port: 57621, pid: 2, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        #expect(prefs.visibility(for: relaunched) == .hidden(.port))
        #expect(prefs.visibility(for: makeItem(port: 57621, pid: 3, cwd: "/Users/me/code/shop")) == .visible)
    }

    /// Older versions saved only the number, with no project to match, so those hides keep hiding the whole port.
    @Test func aPortHiddenByAnOlderVersionStillHidesEverythingOnIt() throws {
        let old = #"{"hiddenPorts":[4310]}"#
        var prefs = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        let blog = makeItem(port: 4310, cwd: "/Users/me/code/blog")
        #expect(prefs.visibility(for: blog) == .hidden(.port))
        prefs.show(blog)
        #expect(prefs.visibility(for: makeItem(port: 4310, cwd: "/Users/me/code/shop")) == .visible)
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
        prefs.hiddenPortKeys.removeAll()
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

@Suite("icon colours")
struct IconColorTests {
    @Test func automaticColourIsStable() {
        // Pinned, so a change to the palette or the hash can't quietly recolour everyone's servers.
        #expect(IconColor.hashed("dir:/Users/me/code/shop") == .blue)
        #expect(IconColor.hashed("dir:/Users/me/code/blog") == .green)
        #expect(IconColor.allCases.map(\.rawValue) ==
            ["green", "yellow", "orange", "red", "pink", "magenta", "indigo", "blue", "teal"])
    }

    @Test func pickAndReset() {
        var prefs = Preferences()
        let item = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        let automatic = prefs.automaticColor(for: item)
        #expect(prefs.iconColor(for: item) == automatic)
        let other = IconColor.allCases.first { $0 != automatic }!
        prefs.setIconColor(other, for: item)
        #expect(prefs.iconColor(for: item) == other)
        #expect(prefs.iconColors[item.identity] != nil)
        prefs.setIconColor(nil, for: item)
        #expect(prefs.iconColor(for: item) == automatic)
        #expect(prefs.iconColors[item.identity] == nil)
    }

    @Test func colourFollowsTheServerToANewPort() {
        var prefs = Preferences()
        prefs.setIconColor(.teal, for: makeItem(port: 3000, cwd: "/Users/me/code/shop"))
        #expect(prefs.iconColor(for: makeItem(port: 3002, pid: 4242, cwd: "/Users/me/code/shop")) == .teal)
    }

    @Test func colourSurvivesARestart() throws {
        let suite = "portgas-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var prefs = Preferences()
        prefs.setIconColor(.magenta, for: makeItem(port: 3000, cwd: "/Users/me/code/shop"))
        PreferencesStore(defaults: defaults).save(prefs)
        #expect(PreferencesStore(defaults: defaults).load() == prefs)
    }

    @Test func preferencesFromBeforeColoursStillLoad() throws {
        let suite = "portgas-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = #"{"nicknames":{"dir:/Users/me/code/shop":"Storefront"},"hiddenPorts":[9229],"hiddenIdentities":[],"shownIdentities":[]}"#
        defaults.set(Data(old.utf8), forKey: "preferences.v1")
        let loaded = PreferencesStore(defaults: defaults).load()
        #expect(loaded.nicknames["dir:/Users/me/code/shop"] == "Storefront")
        #expect(loaded.hiddenPorts == [9229])
        #expect(loaded.iconColors.isEmpty)
    }

    @Test func anUnknownColourIsDroppedNotFatal() throws {
        let suite = "portgas-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = #"{"nicknames":{"a":"A"},"iconColors":{"a":"chartreuse","b":"teal"}}"#
        defaults.set(Data(saved.utf8), forKey: "preferences.v1")
        let loaded = PreferencesStore(defaults: defaults).load()
        #expect(loaded.nicknames == ["a": "A"])
        #expect(loaded.iconColors == ["b": .teal])
    }
}

let shopRepo = ["/Users/me/code/shop": GitInfo(root: "/Users/me/code/shop", branch: "main")]

/// A server in a subfolder of the shop repo, as the scanner would see it.
func shopItem(port: UInt16, pid: Int32 = 100, folder: String) -> PortItem {
    makeItem(port: port, pid: pid, cwd: "/Users/me/code/shop/\(folder)",
             gitRoots: ["/Users/me/code/shop/\(folder)": shopRepo["/Users/me/code/shop"]!])
}

@Suite("projects in a repo")
struct RepoIdentityTests {
    let web = shopItem(port: 3000, folder: "apps/web")
    let api = shopItem(port: 4000, pid: 7, folder: "apps/api")
    let root = makeItem(port: 5000, pid: 8, cwd: "/Users/me/code/shop", gitRoots: shopRepo)

    @Test func subfoldersAreNamedApartInOneProject() {
        #expect(web.defaultName == "shop › web")
        #expect(api.defaultName == "shop › api")
        #expect(root.defaultName == "shop")
        #expect(web.identity == "dir:/Users/me/code/shop")
        #expect(api.identity == web.identity)
        #expect(web.subfolderIdentity == "dir:/Users/me/code/shop/apps/web")
        #expect(root.subfolderIdentity == nil)
        #expect(Preferences().projectName(for: web) == "shop")
    }

    /// `Git.info` can drop `/private` from the root while the process reports it in its working folder.
    @Test func aRepoInPrivateTmpIsNotItsOwnSubfolder() throws {
        let root = "/private/tmp/portgas-test-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root + "/.git", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: root + "/apps/web", withIntermediateDirectories: true)
        func item(_ cwd: String) -> PortItem {
            Classifier.item(for: ProcessFacts(pid: 1, port: 3000, processName: "node", executablePath: "/bin/node",
                                              workingDirectory: cwd), home: home)
        }
        #expect(item(root).subfolderIdentity == nil)
        #expect(item(root).defaultName == (root as NSString).lastPathComponent)
        #expect(item(root + "/apps/web").subfolderName == "web")
    }

    @Test func renamingOneAppLeavesTheOthers() {
        var prefs = Preferences()
        prefs.rename(web, to: "Storefront")
        #expect(prefs.displayName(for: web) == "Storefront")
        #expect(prefs.displayName(for: api) == "shop › api")
        // It follows the app to another port.
        #expect(prefs.displayName(for: shopItem(port: 3001, folder: "apps/web")) == "Storefront")
        prefs.rename(web, to: "")
        #expect(prefs.nicknames.isEmpty)
    }

    /// 1.0 saved every choice under the repo.
    @Test func choicesSavedUnderTheRepoStillApply() {
        var prefs = Preferences()
        prefs.nicknames[web.identity] = "Acme"
        prefs.iconColors[web.identity] = .teal
        #expect(prefs.displayName(for: web) == "Acme › web")
        #expect(prefs.displayName(for: root) == "Acme")
        #expect(prefs.projectName(for: web) == "Acme")
        #expect(!prefs.hasNickname(web))
        #expect(prefs.iconColor(for: web) == .teal)
        prefs.hiddenIdentities.insert(web.identity)
        #expect(prefs.visibility(for: api) == .hidden(.always))
        // Typing the name it already has doesn't save one.
        prefs.rename(web, to: "Acme › web")
        #expect(prefs.nicknames.count == 1)
    }

    @Test func aRepoSharesAColourUntilOneIsChanged() {
        var prefs = Preferences()
        prefs.assignColors(to: [web, api])
        let shared = prefs.iconColor(for: web)
        #expect(prefs.iconColor(for: api) == shared)
        let other: IconColor = shared == .pink ? .teal : .pink
        prefs.setIconColor(other, for: api)
        #expect(prefs.iconColor(for: api) == other)
        #expect(prefs.iconColor(for: web) == shared)
        #expect(prefs.automaticColor(for: api) == shared)
        prefs.setIconColor(nil, for: api)
        #expect(prefs.iconColor(for: api) == shared)
        #expect(prefs.iconColors.isEmpty)
    }
}

@Suite("servers sharing a folder")
struct SharedFolderTests {
    // One process on two ports; two processes behave the same.
    let site = makeItem(port: 3000, cwd: "/Users/me/code/shop", gitRoots: shopRepo)
    let editor = makeItem(port: 3001, cwd: "/Users/me/code/shop", gitRoots: shopRepo)

    @Test func onlyAnotherPortInTheSameFolderCounts() {
        let web = shopItem(port: 4000, folder: "apps/web")
        #expect(Preferences.sharesFolder(site, among: [site, editor]))
        #expect(!Preferences.sharesFolder(site, among: [site, web]))
        // IPv4 and IPv6 listeners on one port are one server.
        #expect(!Preferences.sharesFolder(site, among: [site, makeItem(port: 3000, pid: 9, cwd: "/Users/me/code/shop", gitRoots: shopRepo)]))
        let docker = [8080, 8081].map { makeItem(port: $0, exe: "/Applications/Docker.app/Contents/MacOS/com.docker.backend") }
        #expect(!Preferences.sharesFolder(docker[0], among: docker))
    }

    @Test func eachKeepsItsOwnName() {
        var prefs = Preferences()
        prefs.rename(site, to: "Portfolio", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "shop")
        prefs.rename(editor, to: "DialKit", among: [site, editor])
        #expect(prefs.displayName(for: site) == "Portfolio")
        #expect(prefs.displayName(for: editor) == "DialKit")
        // Changed while the other one is stopped, it's still only this one's.
        prefs.rename(editor, to: "Editor")
        #expect(prefs.displayName(for: editor) == "Editor")
        #expect(prefs.displayName(for: site) == "Portfolio")
        prefs.rename(editor, to: "", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "shop")
        #expect(prefs.displayName(for: site) == "Portfolio")
    }

    @Test func resettingOneLeavesANameGivenToTheFolder() {
        var prefs = Preferences()
        prefs.rename(site, to: "Portfolio") // named before the editor started
        #expect(prefs.displayName(for: editor) == "Portfolio")
        prefs.rename(editor, to: "", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "shop")
        #expect(!prefs.hasNickname(editor))
        #expect(prefs.displayName(for: site) == "Portfolio")
    }

    @Test func aHiddenPortKeepsTheNameItHad() {
        var prefs = Preferences()
        prefs.rename(site, to: "Storefront")
        prefs.hidePort(editor)
        prefs.rename(site, to: "Shop front", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "Storefront")
        prefs.rename(site, to: "", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "Storefront")
    }

    @Test func aHiddenPortKeepsItsOwnName() {
        var prefs = Preferences()
        prefs.rename(editor, to: "Debugger", among: [site, editor])
        prefs.hidePort(editor)
        prefs.rename(site, to: "Storefront", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "Debugger")
    }

    @Test func aPortResetToTheDefaultCanBeRenamedAlone() {
        var prefs = Preferences()
        prefs.rename(site, to: "Portfolio")
        prefs.rename(editor, to: "", among: [site, editor])
        prefs.rename(editor, to: "Editor")
        #expect(prefs.displayName(for: editor) == "Editor")
    }

    @Test func committingAnUnchangedNameSavesNothing() {
        var prefs = Preferences()
        prefs.rename(site, to: "Portfolio")
        let before = prefs
        prefs.rename(editor, to: "Portfolio", among: [site, editor])
        #expect(prefs == before)
    }

    @Test func aHiddenPortOfAnAppKeepsTheAppsName() {
        var prefs = Preferences()
        let docker = [8080, 8081].map { makeItem(port: $0, exe: "/Applications/Docker.app/Contents/MacOS/com.docker.backend") }
        prefs.hidePort(docker[1])
        prefs.rename(docker[0], to: "Containers", among: docker)
        #expect(prefs.displayName(for: docker[1]) == "Containers")
    }

    @Test func eachKeepsItsOwnColour() {
        var prefs = Preferences()
        prefs.assignColors(to: [site, editor])
        let automatic = prefs.iconColor(for: site)
        let other: IconColor = automatic == .pink ? .teal : .pink
        prefs.setIconColor(other, for: editor, among: [site, editor])
        #expect(prefs.iconColor(for: editor) == other)
        #expect(prefs.iconColor(for: site) == automatic)
        prefs.setIconColor(nil, for: editor, among: [site, editor])
        #expect(prefs.iconColor(for: editor) == automatic)
    }

    @Test func automaticAndResetFollowTheRepoAfterwards() {
        var prefs = Preferences()
        let web = shopItem(port: 4000, folder: "apps/web")
        let second = shopItem(port: 4001, folder: "apps/web")
        prefs.rename(web, to: "Front")
        prefs.setIconColor(.pink, for: web)
        prefs.rename(second, to: "", among: [web, second])
        prefs.setIconColor(nil, for: second, among: [web, second])
        #expect(prefs.pickedColor(for: second) == nil)
        #expect(!prefs.hasNickname(second))
        prefs.nicknames[second.identity] = "Acme"
        #expect(prefs.displayName(for: second) == "Acme › web")
        #expect(prefs.displayName(for: web) == "Front")
    }

    @Test func aNameAndColourFollowAServerWhoseOtherPortIsHidden() {
        var prefs = Preferences()
        prefs.hidePort(editor)
        prefs.rename(site, to: "Storefront", among: [site, editor])
        prefs.setIconColor(.pink, for: site, among: [site, editor])
        let moved = makeItem(port: 3002, cwd: "/Users/me/code/shop", gitRoots: shopRepo)
        #expect(prefs.displayName(for: moved) == "Storefront")
        #expect(prefs.iconColor(for: moved) == .pink)
        // Unhidden, the other port still has the default.
        prefs.show(editor)
        #expect(prefs.displayName(for: editor) == "shop")
        #expect(prefs.pickedColor(for: editor) == nil)
        prefs.rename(editor, to: "Debugger", among: [site, editor])
        #expect(prefs.displayName(for: editor) == "Debugger")
        #expect(prefs.displayName(for: site) == "Storefront")
    }
}

@Suite("automatic colours")
struct AutomaticColorTests {
    @Test func aFreeHashedColourIsKept() {
        #expect(IconColor.automatic(for: "dir:/Users/me/code/shop", avoiding: []) == .blue)
        #expect(IconColor.automatic(for: "dir:/Users/me/code/shop", avoiding: [.red]) == .blue)
    }

    @Test func aTakenColourMovesFarAwayOnTheWheel() {
        // Blue is taken, so not its neighbours indigo or teal: the colours furthest from it.
        let picked = IconColor.automatic(for: "dir:/Users/me/code/shop", avoiding: [.blue])
        #expect([.orange, .red].contains(picked))
    }

    @Test func onceEveryColourIsTakenTheHashedOneIsUsed() {
        #expect(IconColor.automatic(for: "dir:/Users/me/code/shop", avoiding: Set(IconColor.allCases)) == .blue)
    }

    @Test func serversOnScreenNeverShareAColourWhileThereAreSpares() {
        var prefs = Preferences()
        let items = (0..<9).map { makeItem(port: UInt16(3000 + $0), pid: Int32($0), cwd: "/Users/me/code/p\($0)") }
        prefs.assignColors(to: items)
        #expect(Set(items.map { prefs.iconColor(for: $0) }).count == 9)
    }

    @Test func aColourNeverChangesBecauseAnotherServerStarted() {
        var prefs = Preferences()
        let shop = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        prefs.assignColors(to: [shop])
        let before = prefs.iconColor(for: shop)
        let other = makeItem(port: 4000, pid: 9, cwd: "/Users/me/code/blog")
        prefs.assignColors(to: [other, shop])
        #expect(prefs.iconColor(for: shop) == before)
        #expect(prefs.iconColor(for: other) != before)
    }

    @Test func automaticGoesBackToTheAssignedColour() {
        var prefs = Preferences()
        let shop = makeItem(port: 3000, cwd: "/Users/me/code/shop")
        prefs.assignColors(to: [shop])
        let assigned = prefs.iconColor(for: shop)
        prefs.setIconColor(.pink, for: shop)
        prefs.setIconColor(nil, for: shop)
        #expect(prefs.iconColor(for: shop) == assigned)
    }

    @Test func appsAndHiddenServersAreNotAssigned() {
        var prefs = Preferences()
        let app = makeItem(port: 1, exe: "/Applications/Spotify.app/Contents/MacOS/Spotify")
        let hidden = makeItem(port: 9229, cwd: "/Users/me/code/shop")
        prefs.hidePort(hidden)
        prefs.assignColors(to: [app, hidden])
        #expect(prefs.automaticColors.isEmpty)
    }

    @Test func assignedColoursSurviveARestart() throws {
        let suite = "portgas-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var prefs = Preferences()
        prefs.defaultNameKeys = ["port:3000 dir:/Users/me/code/shop"]
        prefs.defaultColorKeys = prefs.defaultNameKeys
        prefs.assignColors(to: [makeItem(port: 3000, cwd: "/Users/me/code/shop"),
                                makeItem(port: 4000, pid: 9, cwd: "/Users/me/code/blog")])
        PreferencesStore(defaults: defaults).save(prefs)
        #expect(PreferencesStore(defaults: defaults).load() == prefs)
    }
}
