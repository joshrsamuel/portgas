import Foundation
import Testing
@testable import PortgasCore

@Suite("update check")
struct UpdateCheckTests {
    private func latest(tag: String, url: String = "https://github.com/joshrsamuel/portgas/releases/tag/v1.1.0",
                        draft: Bool = false, prerelease: Bool = false) -> Data {
        Data("""
        {"tag_name": "\(tag)", "html_url": "\(url)", "draft": \(draft), "prerelease": \(prerelease), "assets": []}
        """.utf8)
    }

    @Test(arguments: [
        ("1.1.0", "1.0.0", true),
        ("1.10.0", "1.9.2", true),
        ("2", "1.9.9", true),
        ("v1.0.1", "1.0.0", true),
        ("1.0", "1.0.0", false),
        ("1.0.0", "1.0.0", false),
        ("1.0.0", "1.1.0", false),
        ("1.1.0-beta", "1.1.0", false),
    ])
    func comparesVersions(a: String, b: String, newer: Bool) {
        #expect(UpdateCheck.isVersion(a, newerThan: b) == newer)
    }

    @Test func findsANewerRelease() {
        let release = UpdateCheck.newer(than: "1.0.0", in: latest(tag: "v1.1.0"))
        #expect(release == Release(version: "1.1.0",
                                   url: URL(string: "https://github.com/joshrsamuel/portgas/releases/tag/v1.1.0")!))
    }

    @Test func ignoresTheSameOrAnOlderRelease() {
        #expect(UpdateCheck.newer(than: "1.1.0", in: latest(tag: "v1.1.0")) == nil)
        #expect(UpdateCheck.newer(than: "1.2.0", in: latest(tag: "v1.1.0")) == nil)
    }

    @Test func ignoresDraftsPrereleasesAndOtherSites() {
        #expect(UpdateCheck.newer(than: "1.0.0", in: latest(tag: "v1.1.0", draft: true)) == nil)
        #expect(UpdateCheck.newer(than: "1.0.0", in: latest(tag: "v1.1.0", prerelease: true)) == nil)
        #expect(UpdateCheck.newer(than: "1.0.0", in: latest(tag: "v1.1.0", url: "https://example.com/portgas.dmg")) == nil)
        #expect(UpdateCheck.newer(than: "1.0.0", in: latest(tag: "v1.1.0", url: "http://github.com/x")) == nil)
        #expect(UpdateCheck.newer(than: "1.0.0", in: Data("not json".utf8)) == nil)
    }

    @Test func waitsSixHoursBetweenChecksAndOneAfterAFailure() {
        let now = Date()
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        #expect(UpdateCheck.isDue(lastChecked: nil, now: now))
        #expect(!UpdateCheck.isDue(lastChecked: ago(5), now: now))
        #expect(UpdateCheck.isDue(lastChecked: ago(6), now: now))
        #expect(!UpdateCheck.isDue(lastChecked: ago(0.5), failed: true, now: now))
        #expect(UpdateCheck.isDue(lastChecked: ago(1), failed: true, now: now))
        // The clock was set back: check rather than wait until the old date comes round again.
        #expect(UpdateCheck.isDue(lastChecked: now.addingTimeInterval(3600), now: now))
    }

    @Test func remembersWhatItFound() {
        let defaults = UserDefaults(suiteName: "app.portgas.tests.updates")!
        defaults.removePersistentDomain(forName: "app.portgas.tests.updates")
        let store = UpdateStore(defaults: defaults)
        #expect(store.enabled)
        #expect(store.available == nil)
        let release = Release(version: "1.1.0", url: URL(string: "https://github.com/joshrsamuel/portgas/releases/tag/v1.1.0")!)
        store.available = release
        store.enabled = false
        #expect(UpdateStore(defaults: defaults).available == release)
        #expect(!UpdateStore(defaults: defaults).enabled)
        store.available = nil
        #expect(UpdateStore(defaults: defaults).available == nil)
    }
}
