import CoreGraphics
import Testing
@testable import WindowTaskbar

struct TaskbarFacadeTests {
    private func target(_ chipID: String, windows: [String: TaskbarHoverResolver.Window] = [:]) -> TaskbarHover.Target? {
        TaskbarHoverResolver.target(chipID: chipID) { windows[$0] }
    }

    @Test func folderChipKeepsDashesInItsPath() {
        #expect(target("folder-/Volumes/SSD-1/my-folder") == .folder(path: "/Volumes/SSD-1/my-folder"))
    }

    @Test func windowChipCarriesItsWindow() {
        let window = TaskbarHoverResolver.Window(processIdentifier: 7, windowID: 42, bundleIdentifier: "a.b", isApplicationFallback: false)
        #expect(target("cg-42", windows: ["cg-42": window]) == .window(processIdentifier: 7, windowID: 42, bundleIdentifier: "a.b"))
    }

    @Test func applicationFallbackIsLookedUpBeforeTheAppPrefix() {
        let window = TaskbarHoverResolver.Window(processIdentifier: 9, windowID: nil, bundleIdentifier: nil, isApplicationFallback: true)
        #expect(target("app-unbundled-9", windows: ["app-unbundled-9": window]) == .application(bundleIdentifier: nil, processIdentifier: 9))
        #expect(target("app-unbundled-9") == nil)
    }

    @Test func applicationChips() {
        #expect(target("app-com.apple.finder") == .application(bundleIdentifier: "com.apple.finder", processIdentifier: nil))
        #expect(target("msg-app-com.apple.MobileSMS") == .application(bundleIdentifier: "com.apple.MobileSMS", processIdentifier: nil))
    }

    @Test(arguments: ["trash", "shelf", "zone-divider-0", "extghost-x", "folder-", "app-"])
    func chipsWithoutPreview(chipID: String) {
        #expect(target(chipID) == nil)
    }

    @Test func reservedThickness() {
        #expect(TaskbarScreenArea.reservedThickness(bottomGap: 8, barHeight: 54, clearance: 2, autoHides: false) == 64)
        #expect(TaskbarScreenArea.reservedThickness(bottomGap: 8, barHeight: 54, clearance: 2, autoHides: true) == 0)
    }
}
