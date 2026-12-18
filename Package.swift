// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-contacts-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "ContactsChangeHistory"),
        .target(name: "ContactsMCPCore", dependencies: ["ContactsChangeHistory"]),
        .executableTarget(
            name: "apple-contacts-mcp",
            dependencies: ["ContactsMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "ContactsMCPCoreTests", dependencies: ["ContactsMCPCore"]),
    ]
)
