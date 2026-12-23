import CoreGraphics
import Foundation

public struct TaskbarHover: Equatable {
    public enum Target: Equatable {
        case window(processIdentifier: pid_t, windowID: CGWindowID?, bundleIdentifier: String?)
        case application(bundleIdentifier: String?, processIdentifier: pid_t?)
        case folder(path: String)
    }

    public let surfaceID: String
    public let chipID: String
    public let target: Target
    /// AppKit global coordinates.
    public let chipFrame: CGRect
    public let barFrame: CGRect

    public init(surfaceID: String, chipID: String, target: Target, chipFrame: CGRect, barFrame: CGRect) {
        self.surfaceID = surfaceID
        self.chipID = chipID
        self.target = target
        self.chipFrame = chipFrame
        self.barFrame = barFrame
    }
}

enum TaskbarHoverResolver {
    struct Window: Equatable {
        let processIdentifier: pid_t
        let windowID: CGWindowID?
        let bundleIdentifier: String?
        let isApplicationFallback: Bool
    }

    static func target(chipID: String, window: (String) -> Window?) -> TaskbarHover.Target? {
        if let path = suffix(of: chipID, after: "folder-") { return .folder(path: path) }
        if let bundleID = suffix(of: chipID, after: "msg-app-") {
            return .application(bundleIdentifier: bundleID, processIdentifier: nil)
        }
        if let window = window(chipID) {
            return window.isApplicationFallback
                ? .application(bundleIdentifier: window.bundleIdentifier, processIdentifier: window.processIdentifier)
                : .window(processIdentifier: window.processIdentifier, windowID: window.windowID, bundleIdentifier: window.bundleIdentifier)
        }
        if let bundleID = suffix(of: chipID, after: "app-"), !bundleID.hasPrefix("unbundled-") {
            return .application(bundleIdentifier: bundleID, processIdentifier: nil)
        }
        return nil
    }

    private static func suffix(of id: String, after prefix: String) -> String? {
        guard id.hasPrefix(prefix), id.count > prefix.count else { return nil }
        return String(id.dropFirst(prefix.count))
    }
}
