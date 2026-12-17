// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Orgize",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Orgize", targets: ["Orgize"]),
        .executable(name: "OrgizeWidget", targets: ["OrgizeWidget"]),
    ],
    targets: [
        // Shared model, persistence and planning logic (used by app + widget).
        .target(name: "OrgizeCore"),

        // llama.cpp (prebuilt, Metal) for the local language model. Fetched by scripts/fetch-llama.sh.
        .binaryTarget(name: "llama", path: "Vendor/build-apple/llama.xcframework"),

        // The main app: node board, timeline, menu bar, Google Calendar.
        .executableTarget(
            name: "Orgize",
            dependencies: ["OrgizeCore", "llama"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),

        // WidgetKit extension. Built as an executable and wrapped into an .appex by scripts/build.sh.
        .executableTarget(
            name: "OrgizeWidget",
            dependencies: ["OrgizeCore"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension"])]
        ),

        .testTarget(name: "OrgizeCoreTests", dependencies: ["OrgizeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
