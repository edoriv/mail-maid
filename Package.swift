// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MailCleanup",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MailCleanup", targets: ["MailCleanup"]),
        .library(name: "MailCleanupCore", targets: ["MailCleanupCore"]),
    ],
    targets: [
        .target(name: "MailCleanupCore", path: "Sources/MailCleanupCore"),
        .executableTarget(
            name: "MailCleanup",
            dependencies: ["MailCleanupCore"],
            path: "Sources/MailCleanup"
        ),
        .testTarget(
            name: "MailCleanupTests",
            dependencies: ["MailCleanupCore"],
            path: "Tests/MailCleanupTests"
        ),
    ]
)
