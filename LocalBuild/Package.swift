// swift-tools-version: 5.10
// Builds DockDoor with the Command Line Tools only. DockDoor.xcodeproj stays the source of truth.
import PackageDescription

let optionalGlassSymbols = [
    "_$s7SwiftUI5GlassV8explicitAcA01_C0V_tcfC",
    "_$s7SwiftUI6_GlassV11focusBorderACvgZ",
    "_$s7SwiftUI6_GlassV11siriSnippetACvgZ",
    "_$s7SwiftUI6_GlassV13controlCenterACvgZ",
    "_$s7SwiftUI6_GlassV14VariantOptionsV21forceActiveAppearanceAEvgZ",
    "_$s7SwiftUI6_GlassV16cartouchePopoverACvgZ",
    "_$s7SwiftUI6_GlassV18notificationCenterACvgZ",
    "_$s7SwiftUI6_GlassV4dockACvgZ",
    "_$s7SwiftUI6_GlassV4menuACvgZ",
    "_$s7SwiftUI6_GlassV4siriACvgZ",
    "_$s7SwiftUI6_GlassV5clearACvgZ",
    "_$s7SwiftUI6_GlassV5loupeACvgZ",
    "_$s7SwiftUI6_GlassV6cameraACvgZ",
    "_$s7SwiftUI6_GlassV7regularACvgZ",
    "_$s7SwiftUI6_GlassV7sidebarACvgZ",
    "_$s7SwiftUI6_GlassV7widgetsACvgZ",
    "_$s7SwiftUI6_GlassV8appIconsACvgZ",
    "_$s7SwiftUI6_GlassV8avplayerACvgZ",
    "_$s7SwiftUI6_GlassV8keyboardACvgZ",
    "_$s7SwiftUI6_GlassV8monogramACvgZ",
]

let package = Package(
    name: "DockDoorLocal",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../Packages/WindowTaskbar"),
        .package(url: "https://github.com/simibac/ConfettiSwiftUI", exact: "1.1.0"),
        .package(url: "https://github.com/sindresorhus/Defaults", revision: "00a7465a0668a87fa159e779b9d80f1f9652357e"),
        .package(url: "https://github.com/sindresorhus/LaunchAtLogin-Modern", revision: "a04ec1c363be3627734f6dad757d82f5d4fa8fcc"),
        .package(url: "https://github.com/ejbills/mediaremote-adapter.git", revision: "5b6afde3f501a3da567e23bf7f23d562938a1809"),
        .package(url: "https://github.com/raymondjavaxx/SmoothGradient", exact: "1.0.1"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.6"),
    ],
    targets: [
        .executableTarget(
            name: "DockDoor",
            dependencies: [
                "ConfettiSwiftUI",
                "Defaults",
                .product(name: "LaunchAtLogin", package: "LaunchAtLogin-Modern"),
                .product(name: "MediaRemoteAdapter", package: "mediaremote-adapter"),
                "SmoothGradient",
                "Sparkle",
                "WindowTaskbar",
            ],
            exclude: [
                "AppIcon.icon", "DockDoor.entitlements", "DockDoorDebug.entitlements", "DockDoor.sdef",
                "Info.plist", "Localizable.xcstrings", "Preview Content",
                // Left in the repository but not part of the Xcode target.
                "Views/Hover Window/AudioDevicePickerView.swift",
            ],
            swiftSettings: [.define("LOCAL_BUILD")],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]
                    + optionalGlassSymbols.flatMap { ["-Xlinker", "-U", "-Xlinker", $0] }),
            ]
        ),
    ]
)
