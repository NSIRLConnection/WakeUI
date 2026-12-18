// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WakeUI",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "WakeUI", targets: ["WakeUI"])],
    targets: [
        .target(
            name: "WakeUI",
            // Keep the MSL source intact for runtime compilation, including with swift test.
            resources: [.copy("Shaders")]
        ),
        .testTarget(name: "WakeUITests", dependencies: ["WakeUI"])
    ]
)
