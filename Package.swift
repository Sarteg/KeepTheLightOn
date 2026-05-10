// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Klo",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Klo",
            path: "Sources/Klo",
            linkerSettings: [.linkedFramework("IOKit")]
        )
    ]
)
