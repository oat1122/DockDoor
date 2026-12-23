import AppKit
import ApplicationServices
import Combine

@MainActor
public final class TaskbarController {
    public enum State { case stopped, running, stopping }

    public private(set) var state: State = .stopped {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public let preferences: TaskbarPreferences
    public var onStateChange: ((State) -> Void)?
    public var onHoverChange: ((TaskbarHover?) -> Void)?
    public var onScreenAreasChange: (([TaskbarScreenArea]) -> Void)?
    public var onRequestMenu: ((NSEvent, NSView) -> Void)?
    public var onAccessibilityLost: (() -> Void)?

    private struct RawHover: Equatable {
        let surfaceID: String
        let chipID: String
        let chipFrame: CGRect
        let barFrame: CGRect
    }

    private let stores = TaskbarStores()
    private var session: TaskbarSession?
    private var stopTask: Task<Void, Never>?
    private var restartsAfterStop = false
    /// Holds the original frames of lifted windows until Accessibility is back and they can be restored.
    private var frozenLift: WindowLiftAvoidanceController?
    private var watchdog: Task<Void, Never>?
    private var areaSubscription: AnyCancellable?
    private var lastAreas: [TaskbarScreenArea] = []
    private let visibilityChanges = PassthroughSubject<Void, Never>()
    private var layoutToken: UInt64?
    private var rawHover: RawHover?
    private var lastHover: TaskbarHover?
    private var previewSurfaceID: String?
    private var isHoverFlushScheduled = false

    public init() {
        preferences = TaskbarPreferences(store: stores.settings)
        preferences.onLayoutEditing = { [weak self] kind, isEditing in self?.layoutEditing(kind, isEditing) }
    }

    public func start() {
        switch state {
        case .running: return
        case .stopping: restartsAfterStop = true; return
        case .stopped: break
        }
        guard AXIsProcessTrusted() else { onAccessibilityLost?(); return }
        stores.isAccessibilityTrusted = true
        stores.seedOnFirstStart()
        stores.topology.apply(DisplayIdentity.topologySnapshot())

        let session = TaskbarSession(stores: stores)
        session.orchestrator.onAddFolder = { [weak self] in self?.presentFolderPicker() }
        session.orchestrator.onRequestTaskbarMenu = { [weak self] event, view in self?.onRequestMenu?(event, view) }
        session.orchestrator.onHoveredChipChange = { [weak self] in self?.hoverReported(by: $0, chipID: $1, frame: $2) }
        self.session = session
        session.orchestrator.onUnitVisibilityChange = { [weak self] in self?.visibilityChanges.send() }
        session.start(restoring: frozenLift)
        frozenLift = nil
        observeScreenAreas(of: session)
        watchAccessibility(of: session)
        state = .running
    }

    public func stop() async {
        restartsAfterStop = false
        if let stopTask { return await stopTask.value }
        guard let session else { return }
        state = .stopping
        let task = Task { @MainActor [weak self] in
            await session.restoreWindows()
            session.tearDown()
            self?.didStop(session)
        }
        stopTask = task
        await task.value
    }

    public func stopImmediately() {
        restartsAfterStop = false
        guard let session else { return }
        session.tearDown()
        didStop(session)
    }

    private func didStop(_ stopped: TaskbarSession) {
        guard session === stopped else { return }
        watchdog?.cancel()
        watchdog = nil
        areaSubscription = nil
        layoutToken = nil
        rawHover = nil
        previewSurfaceID = nil
        if lastHover != nil { lastHover = nil; onHoverChange?(nil) }
        if !lastAreas.isEmpty { lastAreas = []; onScreenAreasChange?([]) }
        if !AXIsProcessTrusted() { frozenLift = stopped.lift }
        session = nil
        stopTask = nil
        state = .stopped
        if restartsAfterStop { restartsAfterStop = false; start() }
    }

    /// Holds the bar on screen while a preview for one of its items is open.
    public func setPreviewVisible(_ isVisible: Bool) {
        session?.orchestrator.units.forEach { unit in
            unit.coordinator.setAutoHideInhibitor(
                .hoverPreviewOpen, active: isVisible && unit.coordinator.stripSurfaceID == previewSurfaceID
            )
        }
    }

    private func layoutEditing(_ kind: TaskbarLayoutKind, _ isEditing: Bool) {
        if isEditing {
            layoutToken = session?.orchestrator.beginLayoutSession(kind)
        } else if let token = layoutToken {
            session?.orchestrator.endLayoutSession(token: token)
            layoutToken = nil
        }
    }

    private func presentFolderPicker() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Pin")
        panel.message = String(localized: "Choose a folder to pin to the taskbar")
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach { stores.folders.add($0.path) }
    }

    // MARK: - Hover

    /// While one of these is open, a preview would cover it or take its keyboard focus.
    private static let hoverBlockers: Set<EdgeAutoHideInhibitor> = [
        .taskbarMenuOpen, .folderPopupOpen, .dragging, .interactiveResize, .interactiveLabelWidth,
    ]

    private func hoverReported(by unit: PanelCoordinator, chipID: String?, frame: CGRect?) {
        var next: RawHover?
        if let chipID, let frame, unit.visibilityState.autoHideInhibitors.isDisjoint(with: Self.hoverBlockers),
           let barFrame = Self.barFrame(of: unit) {
            next = RawHover(surfaceID: unit.stripSurfaceID, chipID: chipID, chipFrame: frame, barFrame: barFrame)
        } else if let rawHover, rawHover.surfaceID != unit.stripSurfaceID {
            return
        }
        guard next != rawHover else { return }
        rawHover = next
        guard !isHoverFlushScheduled else { return }
        isHoverFlushScheduled = true
        // Reported from inside a SwiftUI update, so listeners run on the next turn.
        DispatchQueue.main.async { [weak self] in self?.flushHover() }
    }

    private func flushHover() {
        isHoverFlushScheduled = false
        guard let session else { return }
        let hover = rawHover.flatMap { raw -> TaskbarHover? in
            let target = TaskbarHoverResolver.target(chipID: raw.chipID) { id in
                StripItem.items(from: session.runtime.snapshot).first { $0.id == id }.map {
                    .init(processIdentifier: $0.pid, windowID: $0.cgWindowID,
                          bundleIdentifier: $0.bundleIdentifier, isApplicationFallback: $0.isAppLevelFallback)
                }
            }
            // Pinned by us: reading it before the user opens it would raise the system's access prompt.
            if case let .folder(path)? = target, stores.folders.isUnopenedSeed(path) { return nil }
            return target.map {
                TaskbarHover(surfaceID: raw.surfaceID, chipID: raw.chipID, target: $0, chipFrame: raw.chipFrame, barFrame: raw.barFrame)
            }
        }
        guard hover != lastHover else { return }
        lastHover = hover
        if let hover { previewSurfaceID = hover.surfaceID }
        onHoverChange?(hover)
    }

    private static func barFrame(of unit: PanelCoordinator) -> CGRect? {
        unit.dockPanel.map { $0.frame.insetBy(dx: PanelLayoutMetrics.shadowPadding, dy: PanelLayoutMetrics.shadowPadding) }
    }

    // MARK: - Screen areas

    private func observeScreenAreas(of session: TaskbarSession) {
        let center = NotificationCenter.default
        let panels = [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeOcclusionStateNotification].map {
            center.publisher(for: $0).filter { $0.object is NonConstrainingPanel }.map { _ in () }.eraseToAnyPublisher()
        }
        let settings = stores.settings
        let others: [AnyPublisher<Void, Never>] = [
            visibilityChanges.eraseToAnyPublisher(),
            settings.$dockPanelHeight.map { _ in () }.eraseToAnyPublisher(),
            settings.$edgeAutoHideDelay.map { _ in () }.eraseToAnyPublisher(),
            settings.$taskbarScreenPlacement.map { _ in () }.eraseToAnyPublisher(),
            center.publisher(for: NSApplication.didChangeScreenParametersNotification).map { _ in () }.eraseToAnyPublisher(),
        ]
        areaSubscription = Publishers.MergeMany(panels + others)
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.publishScreenAreas() }
    }

    private func publishScreenAreas() {
        guard let session, state == .running else { return }
        let areas = session.orchestrator.units.compactMap { unit -> TaskbarScreenArea? in
            let coordinator = unit.coordinator
            guard let number = coordinator.currentScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return TaskbarScreenArea(
                displayID: number.uint32Value,
                coveredFrames: coordinator.isLogicallyVisible
                    ? [Self.barFrame(of: coordinator), coordinator.capsuleVisibleFrame].compactMap { $0 } : [],
                reservedThickness: TaskbarScreenArea.reservedThickness(
                    bottomGap: coordinator.layoutMetrics.bottomGap, barHeight: coordinator.layoutMetrics.panelHeight,
                    clearance: WindowLiftAvoidance.clearance, autoHides: stores.settings.edgeAutoHideEnabled
                )
            )
        }
        guard areas != lastAreas else { return }
        lastAreas = areas
        onScreenAreasChange?(areas)
    }

    // MARK: - Accessibility

    private func watchAccessibility(of session: TaskbarSession) {
        watchdog = Task { [weak self] in
            var hasMissed = false
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                let isTrusted = await Task.detached(priority: .utility) { AXIsProcessTrusted() }.value
                guard !Task.isCancelled, let self, self.session === session, self.state == .running else { return }
                if isTrusted {
                    // The lift controller also freezes on its own, so a short loss may be over before this sees it.
                    session.lift.endPermissionUncertainty()
                    hasMissed = false
                } else if hasMissed {
                    self.stores.isAccessibilityTrusted = false
                    self.stopImmediately()
                    self.onAccessibilityLost?()
                    return
                } else {
                    hasMissed = true
                    session.lift.beginPermissionUncertainty()
                }
            }
        }
    }
}
