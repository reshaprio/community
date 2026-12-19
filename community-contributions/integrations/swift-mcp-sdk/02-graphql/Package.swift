// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GraphQLClient",
    platforms: [.macOS("15.0"), .iOS("18.0")],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0")
    ],
    targets: [
        .executableTarget(
            name: "GraphQLClient",
            dependencies: [.product(name: "MCP", package: "swift-sdk")])
    ]
)
