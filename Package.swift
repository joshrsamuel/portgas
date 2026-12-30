// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Portgas",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Portgas", targets: ["Portgas"]),
        // Its own scheme in Xcode, which is what lets Previews render the views.
        .library(name: "PortgasUI", targets: ["PortgasUI"]),
    ],
    targets: [
        // Everything that can be tested without a UI: parsing, naming, hiding, stop planning.
        .target(name: "PortgasCore"),
        // The status item, panel and every view. A library so Xcode Previews can render it.
        .target(name: "PortgasUI", dependencies: ["PortgasCore"]),
        // The app's entry point and nothing else.
        .executableTarget(name: "Portgas", dependencies: ["PortgasUI"]),
        .testTarget(name: "PortgasCoreTests", dependencies: ["PortgasCore"]),
    ]
)
