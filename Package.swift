// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Orguys",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Orguys", targets: ["Orguys"]),
        .executable(name: "OrguysWidget", targets: ["OrguysWidget"]),
    ],
    targets: [
        // Shared model, persistence and planning logic (used by app + widget).
        .target(name: "OrguysCore"),

        // llama.cpp (prebuilt, Metal) for the local language model. Fetched by scripts/fetch-llama.sh.
        .binaryTarget(name: "llama", path: "Vendor/build-apple/llama.xcframework"),

        // The main app: node board, timeline, menu bar, Google Calendar.
        .executableTarget(
            name: "Orguys",
            dependencies: ["OrguysCore", "llama"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),

        // WidgetKit extension. Built as an executable and wrapped into an .appex by scripts/build.sh.
        .executableTarget(
            name: "OrguysWidget",
            dependencies: ["OrguysCore"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension"])]
        ),

        .testTarget(name: "OrguysCoreTests", dependencies: ["OrguysCore"]),
    ],
    swiftLanguageModes: [.v5]
)
