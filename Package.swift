// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MNote",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "MNote", targets: ["MNote"]),
        .executable(name: "mdrender", targets: ["mdrender"]),
        .library(name: "MNoteCore", targets: ["MNoteCore"]),
    ],
    targets: [
        // Pure-Swift Markdown -> HTML engine. No dependencies.
        .target(name: "MNoteCore"),
        // The macOS app.
        .executableTarget(name: "MNote", dependencies: ["MNoteCore"]),
        // Command-line renderer (handy for testing and scripting).
        .executableTarget(name: "mdrender", dependencies: ["MNoteCore"]),
    ]
)
