import AppKit
import Combine
import Defaults
import WindowTaskbar

@MainActor
final class WindowTaskbarCoordinator: ObservableObject {
    static let shared = WindowTaskbarCoordinator()
    nonisolated static let reservationPrefix = "windowTaskbar."
    private static let conflictingBundleIdentifier = "com.caye.macosdockcc.v2"

    enum Blocker: Equatable {
        case accessibility
        case conflictingApp(name: String)
    }

    @Published private(set) var blocker: Blocker?
    @Published private(set) var preferences: TaskbarPreferences?

    private var controller: TaskbarController?
    private var bridge: TaskbarPreviewBridge?
    private let systemDock = SystemDockVisibility()
    private var reservationSources: Set<String> = []
    private var keepsSystemDockHidden = false
    private var cancellables = Set<AnyCancellable>()

    var needsAsyncStop: Bool {
        guard let controller, controller.state != .stopped else { return false }
        return AXIsProcessTrusted()
    }

    func activate() {
        guard cancellables.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        Publishers.Merge(
            workspace.publisher(for: NSWorkspace.didLaunchApplicationNotification),
            workspace.publisher(for: NSWorkspace.didTerminateApplicationNotification)
        )
        .filter {
            ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.conflictingBundleIdentifier
        }
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in self?.applySettings() }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self, blocker != nil else { return }
                applySettings()
            }
            .store(in: &cancellables)
        applySettings()
    }

    func applySettings() {
        let isWanted = Defaults[.enableWindowTaskbar]
        blocker = isWanted ? currentBlocker() : nil
        guard isWanted, blocker == nil else {
            Task { await stop() }
            return
        }
        (controller ?? makeController()).start()
        reconcileSystemDock()
    }

    /// The taskbar reads its stored settings once, so cleared defaults only apply to a new controller.
    func reloadSettings() async {
        await stop()
        controller?.stopImmediately()
        controller = nil
        bridge = nil
        preferences = nil
        applySettings()
    }

    func stop() async {
        await controller?.stop()
        reconcileSystemDock()
    }

    func stop(timeout: TimeInterval, keepingSystemDockHidden: Bool = false) async {
        // Quitting asks again after a restart that ran out of time, when the new instance already owns the Dock.
        keepsSystemDockHidden = keepsSystemDockHidden || keepingSystemDockHidden
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var isFinished = false
            let finish = {
                guard !isFinished else { return }
                isFinished = true
                continuation.resume()
            }
            let timer = Timer(timeInterval: timeout, repeats: false) { _ in finish() }
            RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.add(timer, forMode: .modalPanel)
            Task { @MainActor in
                await stop()
                timer.invalidate()
                finish()
            }
        }
    }

    func stopImmediately() {
        controller?.stopImmediately()
        reconcileSystemDock()
    }

    private func currentBlocker() -> Blocker? {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.conflictingBundleIdentifier).first {
            return .conflictingApp(name: app.localizedName ?? Self.conflictingBundleIdentifier)
        }
        return AXIsProcessTrusted() ? nil : .accessibility
    }

    private func makeController() -> TaskbarController {
        let controller = TaskbarController()
        let bridge = TaskbarPreviewBridge { [weak controller] in controller?.setPreviewVisible($0) }
        controller.onHoverChange = { [weak bridge] in bridge?.hoverChanged($0) }
        controller.onScreenAreasChange = { [weak self] in self?.screenAreasChanged($0) }
        controller.onRequestMenu = { [weak self] event, view in self?.showMenu(for: event, in: view) }
        controller.onAccessibilityLost = { [weak self] in self?.applySettings() }
        controller.onStateChange = { [weak self, weak bridge] state in
            if state == .running { bridge?.start() } else { bridge?.stop() }
            self?.reconcileSystemDock()
        }
        self.controller = controller
        self.bridge = bridge
        preferences = controller.preferences
        return controller
    }

    private func screenAreasChanged(_ areas: [TaskbarScreenArea]) {
        TaskbarPointerRegion.shared.update(areas.flatMap(\.coveredFrames))
        var sources: Set<String> = []
        for area in areas where area.reservedThickness > 0 {
            let source = Self.reservationPrefix + String(area.displayID)
            sources.insert(source)
            let reservation = ScreenReservation(edge: .bottom, thickness: area.reservedThickness, display: String(area.displayID))
            guard !ScreenReservations.shared.reports.contains(.init(source: source, reservation: reservation)) else { continue }
            ScreenReservations.shared.report(reservation, from: source)
        }
        reservationSources.subtracting(sources).forEach { ScreenReservations.shared.remove(source: $0) }
        reservationSources = sources
    }

    private func reconcileSystemDock() {
        switch controller?.state {
        case .running where Defaults[.hideSystemDockWithTaskbar]: systemDock.hide()
        case .stopping: break
        default: if !keepsSystemDockHidden { systemDock.restore() }
        }
    }

    private func showMenu(for event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        let settings = NSMenuItem(title: String(localized: "Open Settings"), action: #selector(AppDelegate.openSettingsWindow(_:)), keyEquivalent: "")
        let quit = NSMenuItem(title: String(localized: "Quit DockDoor"), action: #selector(AppDelegate.quitAppWrapper), keyEquivalent: "")
        for item in [settings, .separator(), quit] {
            item.target = NSApp.delegate
            menu.addItem(item)
        }
        let location = view.convert(event.locationInWindow, from: nil)
        menu.popUp(positioning: nil, at: NSPoint(x: location.x, y: view.bounds.maxY + menu.size.height), in: view)
    }
}
