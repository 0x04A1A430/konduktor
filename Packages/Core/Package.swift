// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Core",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "Core", targets: ["Core"])],
    targets: [
        .target(
            name: "Core",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Core"],
            resources: [.process("Fixtures")]
        ),
    ]
)
