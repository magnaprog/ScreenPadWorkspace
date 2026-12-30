// swift-tools-version: 5.9
import PackageDescription

let ux481 = Context.environment["SCREENPAD_UX481"] == "1"
let swiftProfile: [SwiftSetting] = ux481 ? [.define("UX481")] : []
let cProfile: [CSetting] = ux481 ? [.define("UX481")] : []
var products: [Product] = []
var targets: [Target] = [
    .target(name: "WorkspaceCore", exclude: ux481 ? [] : ["NotebookStatus.swift"], swiftSettings: swiftProfile),
    .testTarget(name: ux481 ? "UX481Tests" : "UX582Tests", dependencies: ["WorkspaceCore"]),
]

#if os(macOS)
products.append(.executable(name: "ScreenPadWorkspace", targets: ["ScreenPadWorkspace"]))
targets += [
    .target(
        name: "WorkspaceBridge",
        exclude: ux481 ? ["Keys.c", "Oled.c", "PadLevel.c"] : [], cSettings: cProfile,
        linkerSettings: [
            .linkedFramework("Carbon"), .linkedFramework("CoreGraphics"), .linkedFramework("IOKit"),
        ]),
    .target(
        name: "PanelRegistry", cSettings: cProfile,
        linkerSettings: [
            .linkedFramework("CoreFoundation"), .linkedFramework("CoreGraphics"), .linkedFramework("IOKit"),
        ]),
    .target(
        name: "WorkspaceMac",
        dependencies: ["WorkspaceCore", "WorkspaceBridge", "PanelRegistry"] + (ux481 ? [] : ["FanControls"]),
        exclude: ux481 ? ["HelloID.swift", "TouchOptions.swift"] : [], swiftSettings: swiftProfile),
    .executableTarget(name: "ScreenPadWorkspace", dependencies: ["WorkspaceMac"]),
]
if ux481 {
    products.append(.executable(name: "NotebookStatus", targets: ["NotebookStatus"]))
    targets.append(.executableTarget(name: "NotebookStatus", dependencies: ["WorkspaceCore"]))
} else {
    products.append(.executable(name: "FanControl", targets: ["FanControl"]))
    targets += [
        .target(name: "FanControls", dependencies: ["WorkspaceCore", "WorkspaceBridge"]),
        .executableTarget(name: "FanControl", dependencies: ["FanControls"]),
    ]
}
#endif

let package = Package(
    name: "ScreenPadWorkspace",
    platforms: [.macOS(.v12)],
    products: products,
    targets: targets,
    swiftLanguageVersions: [.v5]
)
