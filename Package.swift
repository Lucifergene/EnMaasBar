// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "EnMaaSCore", targets: ["EnMaaSCore"]),
    .executable(name: "enmaas", targets: ["EnMaaSCLI"]),
]
var targets: [Target] = [
    .target(name: "EnMaaSCore"),
    .executableTarget(name: "EnMaaSCLI", dependencies: ["EnMaaSCore"]),
    .testTarget(
        name: "EnMaaSCoreTests",
        dependencies: ["EnMaaSCore"],
        resources: [.process("Fixtures")]
    ),
    .testTarget(
        name: "EnMaaSCLITests",
        dependencies: ["EnMaaSCLI", "EnMaaSCore"]
    ),
]

#if os(macOS)
products.append(.executable(name: "EnMaaSMenuBar", targets: ["EnMaaSMenuBar"]))
products.append(.executable(name: "EnMaaSWidget", targets: ["EnMaaSWidget"]))
targets += [
    .executableTarget(name: "EnMaaSMenuBar", dependencies: ["EnMaaSCore", "EnMaaSWidgetKit"]),
    .target(name: "EnMaaSWidgetKit", dependencies: ["EnMaaSCore"]),
    .executableTarget(
        name: "EnMaaSWidget",
        dependencies: ["EnMaaSCore", "EnMaaSWidgetKit"],
        exclude: ["Info.plist", "EnMaaSWidget.entitlements"],
        linkerSettings: [
            .unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])
        ]
    ),
    .testTarget(name: "EnMaaSMenuBarTests", dependencies: ["EnMaaSMenuBar", "EnMaaSCore", "EnMaaSWidgetKit"]),
    .testTarget(name: "EnMaaSWidgetTests", dependencies: ["EnMaaSWidgetKit", "EnMaaSCore"]),
]
#endif

let package = Package(
    name: "EnMaaSMenuBar",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
