// swift-tools-version: 5.10
import PackageDescription

// Upstream files that belong to its own app shell. They stay in the tree, unbuilt, so upstream updates merge cleanly.
let appShell = [
    "App/TungstenEdge-Bridging-Header.h",
] + [
    "AppDelegate", "MacOSDockCCV2App", "SettingsWindowController", "StatusMenuController", "StackPopupSnapshotProbe",
].map { "App/Entry/\($0).swift" } + [
    "SparkleUpdateService", "FeedbackSubmitter", "FeedbackAttachment", "SubscriptionSubmitter", "LicenseStore",
    "LaunchAtLoginService", "LegacyLoginItemBackend", "HotKeyShortcutValidation", "HotKeyGlyphs",
    "AutoHideToggleMenuModel", "DiagnosticReport", "DiagnosticSnapshotCollector", "SettingsCoordinator",
    "NativeDockPreferencesService", "GlobalHotKeyMonitor",
].map { "App/Composition/\($0).swift" } + [
    "WelcomeGuideView", "PermissionOnboardingView", "SettingsWindowView", "SettingsTab", "HotKeyRecorderView",
    "StatusMenuWidgets", "MenuGlassIcon", "WindowLabelWidthSlider",
].map { "App/Scenes/\($0).swift" } + [
    "ScheduledUpdatePresentation", "LicenseVerifier", "WelcomeGuideDecision", "WelcomeGuideSelection",
    "BuildProvenance", "InstallationRecord", "ProcessEnvironmentScrub", "AppLanguageOption", "AccessoryWindowPresentation",
].map { "Core/Support/\($0).swift" } + [
    "AccessibilityPermissionDecision", "AccessibilityPermissionModel", "PermissionRecoveryCoordinator", "PermissionRecoveryMachine",
].map { "Platform/Permissions/\($0).swift" }

let package = Package(
    name: "WindowTaskbar",
    platforms: [.macOS(.v13)],
    products: [.library(name: "WindowTaskbar", targets: ["WindowTaskbar"])],
    targets: [
        .target(name: "WindowTaskbarObjC"),
        .target(name: "WindowTaskbar", dependencies: ["WindowTaskbarObjC"], exclude: appShell),
        .testTarget(name: "WindowTaskbarTests", dependencies: ["WindowTaskbar"]),
    ]
)
