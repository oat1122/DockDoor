import AppKit
import Defaults
import WindowTaskbar

enum TaskbarPreviewLayout {
    static let barShadow: CGFloat = 20

    /// Reaches from the item to the top of the bar window's shadow, so the preview opens clear of the bar.
    static func anchor(chip: CGRect, bar: CGRect) -> CGRect {
        CGRect(x: chip.minX, y: chip.minY, width: chip.width, height: bar.maxY + barShadow - chip.minY)
    }
}

@MainActor
final class TaskbarPreviewBridge {
    private let setPreviewVisible: (Bool) -> Void
    private var hover: TaskbarHover?
    private var pressed: TaskbarHover?
    private var shownFrame: CGRect?
    private var shownItem: TaskbarHover?
    private var refreshTask: Task<Void, Never>?
    private var clickMonitor: Any?

    private var coordinator: SharedPreviewWindowCoordinator? { SharedPreviewWindowCoordinator.activeInstance }

    init(setPreviewVisible: @escaping (Bool) -> Void) {
        self.setPreviewVisible = setPreviewVisible
    }

    func start() {
        coordinator?.onExternalItemFrameChange = { [weak self] in self?.previewFrameChanged(to: $0) }
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            self?.pointerPressed()
            return event
        }
    }

    func stop() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        dismiss()
        hover = nil
        pressed = nil
        shownFrame = nil
        shownItem = nil
        coordinator?.onExternalItemFrameChange = nil
    }

    private func previewFrameChanged(to frame: CGRect?) {
        // The preview of the current item was closed, so a late window list must not reopen it.
        if frame == nil, let hover, shownFrame == anchor(for: hover) { refreshTask?.cancel() }
        shownFrame = frame
        shownItem = hover.flatMap { anchor(for: $0) == frame ? $0 : nil }
        setPreviewVisible(frame != nil)
    }

    private static func isSwitching(_ coordinator: SharedPreviewWindowCoordinator) -> Bool {
        let switcher = coordinator.windowSwitcherCoordinator
        return switcher.windowSwitcherActive || switcher.isKeybindSessionActive || DockObserver.isCmdTabSwitcherActive
    }

    func hoverChanged(_ new: TaskbarHover?) {
        let previous = hover
        hover = new
        guard let coordinator, !Self.isSwitching(coordinator) else { return }
        let pointer = NSEvent.mouseLocation

        guard let new else {
            pressed = nil
            refreshTask?.cancel()
            guard let previous else { return }
            coordinator.cancelPendingShow()
            // Still over the item: the bar was hidden, dragged or relaid out, so nothing is left to anchor to.
            if previous.chipFrame.contains(pointer) { dismiss() }
            return
        }
        if let pressed, pressed.chipFrame.contains(pointer), Self.isSameItem(pressed, new) { return }
        pressed = nil
        if let previous, previous.surfaceID == new.surfaceID, previous.chipID == new.chipID, previous.target == new.target {
            coordinator.moveExternalItemFrame(to: anchor(for: new))
            return
        }
        if let shownItem, shownItem.surfaceID == new.surfaceID, shownItem.chipID == new.chipID, shownItem.target == new.target,
           coordinator.isVisible, coordinator.alphaValue == 1
        {
            // Back from the preview to its own item.
            refreshTask?.cancel()
            coordinator.cancelPendingShow()
            coordinator.moveExternalItemFrame(to: anchor(for: new))
            return
        }
        present(new)
    }

    private func pointerPressed() {
        guard let hover, hover.barFrame.contains(NSEvent.mouseLocation) else { return }
        pressed = hover
        dismiss()
    }

    /// Clicking a pinned app replaces its item with one for the window that opens.
    private static func isSameItem(_ old: TaskbarHover, _ new: TaskbarHover) -> Bool {
        guard old.surfaceID == new.surfaceID else { return false }
        if old.chipID == new.chipID { return true }
        guard case let .application(oldBundle, _) = old.target, case let .window(_, _, newBundle) = new.target else { return false }
        return oldBundle == newBundle
    }

    private func dismiss() {
        refreshTask?.cancel()
        refreshTask = nil
        if coordinator?.externalItemFrame != nil { coordinator?.hideWindow() } else if hover != nil { coordinator?.cancelPendingShow() }
    }

    /// For an item with nothing to show. The pointer may only be crossing it on the way to the open preview.
    private func dismissIfStillHovering(_ item: TaskbarHover) {
        coordinator?.cancelPendingShow()
        guard shownFrame != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(Defaults[.hoverWindowOpenDelay])) { [weak self] in
            guard let self, let current = hover, current.surfaceID == item.surfaceID, current.chipID == item.chipID,
                  let coordinator, coordinator.externalItemFrame != nil, !coordinator.hasPendingExternalShow,
                  !Self.isSwitching(coordinator), shownFrame != anchor(for: current)
            else { return }
            coordinator.hideWindow()
        }
    }

    private func anchor(for hover: TaskbarHover) -> CGRect {
        TaskbarPreviewLayout.anchor(chip: hover.chipFrame, bar: hover.barFrame)
    }

    private func present(_ hover: TaskbarHover) {
        refreshTask?.cancel()
        switch hover.target {
        case let .folder(path):
            presentFolder(path, for: hover)
        case let .application(bundleIdentifier, pid):
            presentWindows(for: hover, bundleIdentifier: bundleIdentifier, pid: pid, windowID: nil)
        case let .window(pid, windowID, bundleIdentifier):
            presentWindows(for: hover, bundleIdentifier: bundleIdentifier, pid: pid,
                           windowID: Defaults[.taskbarPreviewAllAppWindows] ? nil : windowID)
        }
    }

    private func presentFolder(_ path: String, for hover: TaskbarHover) {
        guard Defaults[.taskbarShowFolderPreviews],
              let url = FolderWidgetAuthorization.accessibleURL(for: URL(fileURLWithPath: path))
        else { return dismissIfStillHovering(hover) }
        let anchor = anchor(for: hover)
        coordinator?.showFolderWidget(
            folderURL: url, folderName: FileManager.default.displayName(atPath: path),
            mouseLocation: CGPoint(x: anchor.midX, y: anchor.maxY), mouseScreen: NSScreen.screen(containing: anchor),
            dockItemElement: nil, dockPositionOverride: .bottom, dockItemFrameOverride: anchor
        )
    }

    private func presentWindows(for hover: TaskbarHover, bundleIdentifier: String?, pid: pid_t?, windowID: CGWindowID?) {
        guard Defaults[.taskbarShowWindowPreviews] else { return dismissIfStillHovering(hover) }
        let app = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
            ?? bundleIdentifier.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        guard let app else {
            guard let bundleIdentifier, let observer = DockObserver.activeInstance,
                  observer.canShowSpecialPreview(forNotRunningBundleIdentifier: bundleIdentifier),
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
            else { return dismissIfStillHovering(hover) }
            let name = FileManager.default.displayName(atPath: url.path)
            return show([], appName: name, bundleIdentifier: bundleIdentifier, for: hover)
        }
        guard !WindowUtil.isAppFiltered(app) else { return dismissIfStillHovering(hover) }

        let instances = windowID == nil && Defaults[.groupAppInstancesInDock] ? LauncherShortcutResolver.siblingInstances(of: app) : [app]
        let hasSpecialControls = DockObserver.isSpecialControlsApp(app.bundleIdentifier) && Defaults[.showSpecialAppControls]
        let point = DockObserver.getMousePosition()
        let name = app.localizedName ?? ""
        let started = ProcessInfo.processInfo.systemUptime

        let known = instances.flatMap { WindowUtil.readCachedWindows(for: $0.processIdentifier) }
        // Until the window itself is known, its siblings must not stand in for it.
        var cached = windowID.map { id in known.filter { $0.id == id } } ?? Self.visible(known, at: point)
        if cached.isEmpty, windowID == nil, Defaults[.showWindowlessAppsInDockPreview] { cached = [WindowInfo.windowlessEntry(for: app)] }
        if cached.isEmpty, !hasSpecialControls {
            dismissIfStillHovering(hover)
        } else {
            show(cached, appName: name, bundleIdentifier: app.bundleIdentifier, for: hover)
        }

        refreshTask = Task { [weak self] in
            var windows: [WindowInfo] = []
            for instance in instances {
                guard let found = try? await WindowUtil.getActiveWindows(of: instance, ignoreSingleWindowFilter: true) else { return }
                windows += found
            }
            guard !Task.isCancelled, let self, let current = self.hover, current.chipID == hover.chipID, let coordinator = self.coordinator,
                  !Self.isSwitching(coordinator)
            else { return }
            // The list may have native tabs collapsed; the cache it just refreshed still has every window.
            let fresh = windowID.map { id in
                WindowUtil.readCachedWindows(for: app.processIdentifier).filter { $0.id == id }
            } ?? Self.visible(windows, at: point)
            guard !fresh.isEmpty, !coordinator.replacePendingWindows(fresh, for: app.processIdentifier) else { return }
            let anchor = self.anchor(for: current)
            let freshIDs = Set(fresh.map(\.id))
            if coordinator.isVisible, coordinator.externalItemFrame != nil,
               coordinator.windowSwitcherCoordinator.windows.contains(where: { freshIDs.contains($0.id) })
            {
                coordinator.mergeWindowsIfNeeded(app.processIdentifier, windows: fresh, dockPosition: .bottom,
                                                 bestGuessMonitor: NSScreen.screen(containing: anchor) ?? NSScreen.screens[0])
                coordinator.moveExternalItemFrame(to: anchor)
            } else {
                let hasWaited = ProcessInfo.processInfo.systemUptime - started >= Double(Defaults[.hoverWindowOpenDelay])
                self.show(fresh, appName: name, bundleIdentifier: app.bundleIdentifier, for: current, skipsDelay: hasWaited)
            }
        }
    }

    private static func visible(_ windows: [WindowInfo], at point: CGPoint) -> [WindowInfo] {
        var result = WindowUtil.collapseNativeTabsIfNeeded(windows)
        if Defaults[.showWindowsFromCurrentSpaceOnly] { result = WindowUtil.filterWindowsByCurrentSpace(result) }
        if Defaults[.showWindowsFromCurrentMonitorOnly] { result = WindowUtil.filterWindowsByCurrentMonitor(result, mouseLocation: point) }
        if !Defaults[.includeHiddenWindowsInDockPreview] { result = result.filter { !$0.isHidden && !$0.isMinimized } }
        return result
    }

    private func show(_ windows: [WindowInfo], appName: String, bundleIdentifier: String?, for hover: TaskbarHover, skipsDelay: Bool = false) {
        let anchor = anchor(for: hover)
        coordinator?.showWindow(
            appName: appName, windows: windows, mouseLocation: CGPoint(x: anchor.midX, y: anchor.maxY),
            mouseScreen: NSScreen.screen(containing: anchor), dockItemElement: nil, overrideDelay: skipsDelay,
            onWindowTap: { [weak self] in self?.coordinator?.hideWindow() }, bundleIdentifier: bundleIdentifier,
            bypassDockMouseValidation: true, dockPositionOverride: .bottom, dockItemFrameOverride: anchor
        )
    }
}
