import AppKit

/// Bar frames for DockObserver's event tap, which runs off the main thread.
final class TaskbarPointerRegion: @unchecked Sendable {
    static let shared = TaskbarPointerRegion()
    private let lock = NSLock()
    private var quartzFrames: [CGRect] = []

    @MainActor
    func update(_ frames: [CGRect]) {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let converted = frames.map { CGRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height) }
        lock.lock()
        quartzFrames = converted
        lock.unlock()
    }

    func contains(_ point: CGPoint) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return quartzFrames.contains { $0.contains(point) }
    }
}
