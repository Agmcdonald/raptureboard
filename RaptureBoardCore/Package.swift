// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RaptureBoardCore",
    platforms: [
        .iOS(.v18),
        .tvOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "RaptureBoardCore", targets: ["RaptureBoardCore"]),
        .library(name: "RaptureBoardUI", targets: ["RaptureBoardUI"]),
    ],
    targets: [
        .target(
            name: "RaptureBoardCore",
            // The quote catalog ships with the shared module, so the package's
            // own tests validate the exact file the apps load. A quote that
            // cannot render is a build failure, not a TV surprise.
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("StrictConcurrency")]
        ),
        .target(
            name: "RaptureBoardUI",
            dependencies: ["RaptureBoardCore"],
            swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(
            name: "RaptureBoardCoreTests",
            dependencies: ["RaptureBoardCore"],
            swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(
            name: "RaptureBoardUITests",
            dependencies: ["RaptureBoardUI"],
            swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("StrictConcurrency")]
        ),
    ]
)
