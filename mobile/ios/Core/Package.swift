// swift-tools-version:6.0
import PackageDescription

// Models, the API client, product rules and view models with no UI, so they compile and test on Linux
// (`swift test` in this folder) as well as inside the Xcode project.
let package = Package(
    name: "AicomCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "AicomCore", targets: ["AicomCore"])],
    targets: [
        .target(name: "AicomCore"),
        .testTarget(name: "AicomCoreTests", dependencies: ["AicomCore"]),
    ]
)
