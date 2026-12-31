#if DEBUG
import AppKit
import PortgasCore
import SwiftUI

/// Sample ports for Xcode Previews, built through the real classifier so names and kinds match the app.
enum PreviewData {
    static let home = NSHomeDirectory()

    static func item(_ port: UInt16, pid: Int32, name: String, exe: String, cwd: String? = nil,
                     git: GitInfo? = nil, app: String? = nil) -> PortItem {
        Classifier.item(
            for: ProcessFacts(pid: pid, port: port, processName: name, executablePath: exe, workingDirectory: cwd),
            home: home,
            bundle: { path in
                let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                return AppBundle(path: path, name: app ?? file, bundleID: nil)
            },
            git: { dir in git.flatMap { dir.hasPrefix($0.root) ? $0 : nil } }
        )
    }

    static let storefront = item(3000, pid: 4101, name: "node", exe: "/opt/homebrew/bin/node",
                                 cwd: "\(home)/code/storefront",
                                 git: GitInfo(root: "\(home)/code/storefront", branch: "main"))
    static let checkout = item(4567, pid: 4102, name: "node", exe: "/opt/homebrew/bin/node",
                               cwd: "\(home)/code/payments",
                               git: GitInfo(root: "\(home)/code/payments", branch: "feature/checkout"))
    static let docs = item(8000, pid: 4103, name: "python3", exe: "/opt/homebrew/bin/python3",
                           cwd: "\(home)/Sites/plain-site")
    static let postgres = item(5432, pid: 812, name: "postgres",
                               exe: "/opt/homebrew/opt/postgresql@16/bin/postgres",
                               cwd: "/opt/homebrew/var/postgresql@16")
    static let redis = item(6379, pid: 813, name: "redis-server", exe: "/opt/homebrew/opt/redis/bin/redis-server",
                            cwd: "/opt/homebrew/var/db/redis")
    static let docker = item(8080, pid: 901, name: "com.docker.backend",
                             exe: "/Applications/Docker.app/Contents/MacOS/com.docker.backend", app: "Docker")
    static let spotify = item(57621, pid: 700, name: "Spotify",
                              exe: "/Applications/Spotify.app/Contents/MacOS/Spotify", app: "Spotify")
    static let raycast = item(7265, pid: 701, name: "Raycast",
                              exe: "/Applications/Raycast.app/Contents/MacOS/Raycast", app: "Raycast")
    static let rapportd = item(49152, pid: 520, name: "rapportd", exe: "/usr/libexec/rapportd")
    static let controlCenter = item(5000, pid: 521, name: "ControlCenter",
                                    exe: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter",
                                    app: "Control Center")

    static let longName = item(5173, pid: 4200, name: "node", exe: "/opt/homebrew/bin/node",
                               cwd: "\(home)/code/customer-onboarding-dashboard-experiments",
                               git: GitInfo(root: "\(home)/code/customer-onboarding-dashboard-experiments",
                                            branch: "feature/a-really-long-branch-name-for-truncation"))

    static let all = [storefront, checkout, docs, postgres, redis, docker, spotify, raycast, rapportd, controlCenter]

    static var prefs: Preferences {
        var prefs = Preferences()
        prefs.rename(checkout, to: "Checkout API")
        return prefs
    }
}

/// The panel as it ships: the real material view (Liquid Glass on macOS 26) around the SwiftUI content,
/// floating over a wallpaper-like backdrop so the glass has something to bend.
private struct PanelPreview: View {
    let model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            // The material brings its own room and shadow (see PanelWindow.shadowRoom).
            Material(model: model)
                .fixedSize()
                .padding(12)
        }
        .frame(width: Metrics.width + 56)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Roughly a stock macOS wallpaper in each appearance: pale and airy, or deep.
    private var backdrop: some View {
        let colors: [Color] = scheme == .dark
            ? [Color(red: 0.05, green: 0.09, blue: 0.22), Color(red: 0.20, green: 0.12, blue: 0.36),
               Color(red: 0.42, green: 0.16, blue: 0.24)]
            : [Color(red: 0.78, green: 0.88, blue: 0.99), Color(red: 0.93, green: 0.86, blue: 0.97),
               Color(red: 1.00, green: 0.86, blue: 0.76)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private struct Material: NSViewRepresentable {
        let model: AppModel

        final class Coordinator { var hosting: NSView? }
        func makeCoordinator() -> Coordinator { Coordinator() }

        func makeNSView(context: Context) -> NSView {
            let hosting = NSHostingView(rootView: MenuContent(model: model))
            hosting.sizingOptions = [.intrinsicContentSize]
            context.coordinator.hosting = hosting
            let view = PanelWindow.material(around: hosting)
            let room = PanelWindow.shadowRoom
            view.frame.size = NSSize(width: hosting.fittingSize.width + room.left + room.right,
                                     height: hosting.fittingSize.height + room.top + room.bottom)
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}

        func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
            guard let size = context.coordinator.hosting?.fittingSize else { return nil }
            let room = PanelWindow.shadowRoom
            return CGSize(width: size.width + room.left + room.right, height: size.height + room.top + room.bottom)
        }
    }
}

#Preview("Ports") {
    PanelPreview(model: AppModel(preview: PreviewData.all, prefs: PreviewData.prefs,
                                 highlightedID: PreviewData.checkout.id))
}

#Preview("Ports · dark") {
    PanelPreview(model: AppModel(preview: PreviewData.all, prefs: PreviewData.prefs,
                                 highlightedID: PreviewData.checkout.id))
        .preferredColorScheme(.dark)
}

#Preview("Hidden expanded") {
    PanelPreview(model: AppModel(preview: PreviewData.all, prefs: PreviewData.prefs, showHidden: true))
}

#Preview("Stop states") {
    PanelPreview(model: AppModel(
        preview: PreviewData.all, prefs: PreviewData.prefs, copiedID: PreviewData.storefront.id,
        stopStates: [AppModel.stopKey(PreviewData.checkout): .stopping, AppModel.stopKey(PreviewData.docker): .confirm,
                     AppModel.stopKey(PreviewData.docs): .needsForce([])]))
}

#Preview("Settings") {
    PanelPreview(model: AppModel(preview: PreviewData.all, tab: .settings))
}

#Preview("Settings · update available") {
    PanelPreview(model: AppModel(
        preview: PreviewData.all, tab: .settings,
        availableUpdate: Release(version: "1.1.0", url: URL(string: "https://github.com/joshrsamuel/portgas/releases")!)))
}

#Preview("Settings · dark") {
    PanelPreview(model: AppModel(preview: PreviewData.all, tab: .settings))
        .preferredColorScheme(.dark)
}

#Preview("Long name, hovered") {
    PanelPreview(model: AppModel(preview: [PreviewData.storefront, PreviewData.longName, PreviewData.docs],
                                 highlightedID: PreviewData.longName.id))
}

#Preview("Renaming") {
    PanelPreview(model: AppModel(preview: [PreviewData.storefront, PreviewData.longName, PreviewData.docs],
                                 renamingID: PreviewData.storefront.id))
}

#Preview("Empty") {
    PanelPreview(model: AppModel(preview: [PreviewData.spotify, PreviewData.raycast, PreviewData.rapportd]))
}
#endif

