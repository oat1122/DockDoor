import AppKit
import Combine

@MainActor
final class TaskbarSession {
    let orchestrator: TaskbarScreenOrchestrator
    let runtime: AppRuntime
    let lift: WindowLiftAvoidanceController
    private let stores: TaskbarStores
    private let badges = BadgeStore()
    private let running = RunningApplicationStore()
    private var scrollReverser: ScrollReverserMonitor?
    private var cancellables = Set<AnyCancellable>()
    private var isTornDown = false
    private var recovery: Task<Void, Never>?

    init(stores: TaskbarStores) {
        self.stores = stores
        runtime = AppRuntime(
            inventoryLog: stores.inventoryLog,
            displayTableProvider: { [topology = stores.topology] in topology.table },
            isAccessibilityTrusted: { [stores] in stores.isAccessibilityTrusted }
        )
        orchestrator = TaskbarScreenOrchestrator(
            runtime: runtime, drawerStore: stores.drawer, messagingStore: stores.messaging, badgeStore: badges,
            stripOrderStore: stores.stripOrder, drawerOrderStore: stores.drawerOrder, settingsStore: stores.settings,
            pinnedFolderStore: stores.folders, folderCoverStore: stores.folderCovers, shelfStore: stores.shelf,
            keptAppStore: stores.kept, runningApplicationStore: running, appMembershipController: stores.membership,
            displayTopologyStore: stores.topology
        )
        lift = WindowLiftAvoidanceController(host: orchestrator)
    }

    func start(restoring frozenLift: WindowLiftAvoidanceController?) {
        stores.membership.reconcileInvalidMemberships()
        running.start()
        runtime.start()
        observeMemberships()
        runtime.onToggleDrawer = { [weak orchestrator] in orchestrator?.toggleDrawer() }
        orchestrator.start()

        if let frozenLift {
            recovery = Task { [weak self] in
                await frozenLift.restoreAndStopForPermissionRecovery()
                guard let self, !self.isTornDown else { return }
                self.startLift()
            }
        } else {
            startLift()
        }

        let settings = stores.settings
        DocumentUsageStore.shared.start()
        TrashStateStore.shared.setEnabled(settings.showTrash)
        TrashStateStore.shared.start(revealOpenedWindow: TrashStateStore.revealTrashWindow(runtime: runtime))
        settings.$showTrash.removeDuplicates()
            .sink { TrashStateStore.shared.setEnabled($0) }
            .store(in: &cancellables)
        settings.$scrollReverserEnabled.removeDuplicates()
            .sink { [weak self] in self?.applyScrollReverser($0) }
            .store(in: &cancellables)
        badges.start()
    }

    private func startLift() {
        lift.setEnabledBySetting(stores.settings.windowLiftEnabled)
        lift.start()
        stores.settings.$windowLiftEnabled.removeDuplicates()
            .sink { [weak self] in self?.lift.setEnabledBySetting($0) }
            .store(in: &cancellables)
    }

    func restoreWindows() async {
        scrollReverser?.stop()
        scrollReverser = nil
        await recovery?.value
        if AXIsProcessTrusted() {
            // Also thaws a controller that froze during a short permission loss.
            await lift.restoreAndStopForPermissionRecovery()
        } else {
            await lift.stopAndRestore()
        }
    }

    func tearDown() {
        guard !isTornDown else { return }
        isTornDown = true
        cancellables.removeAll()
        scrollReverser?.stop()
        scrollReverser = nil
        lift.stop()
        TrashStateStore.shared.stop()
        DocumentUsageStore.shared.stop()
        runtime.onToggleDrawer = nil
        orchestrator.suspendAndRelease()
        orchestrator.overlaySpaceHost?.tearDown()
        stores.folderCovers.sync(paths: [])
        badges.stop()
        runtime.stop()
        running.stop()
        SystemResizeCursor.shared.reset()
        SystemCursorHider.shared.show()
        IssueLog.shared.flush()
    }

    private func applyScrollReverser(_ enabled: Bool) {
        let isEnabled = ScrollReverserDecision.isEnabled(settingEnabled: enabled, environment: ProcessInfo.processInfo.environment)
        guard isEnabled else {
            scrollReverser?.stop()
            scrollReverser = nil
            return
        }
        guard scrollReverser == nil else { return }
        let monitor = ScrollReverserMonitor()
        scrollReverser = monitor
        monitor.start()
    }

    private func observeMemberships() {
        running.$runningBundleIDs
            .combineLatest(runtime.$snapshot)
            .receive(on: DispatchQueue.main)
            .sink { [stores] running, snapshot in
                let identifiable = MessagingZoneAdmission.mainWindowIdentifiableBundleIDs(
                    windows: StripItem.items(from: snapshot).map {
                        .init(bundleID: $0.bundleIdentifier ?? "", title: $0.title, isAppLevelFallback: $0.isAppLevelFallback)
                    },
                    titleMatchesAppName: { AppDisplayNameResolver.titleMatchesAppName($0, bundleID: $1) }
                )
                stores.membership.autoRegisterMessaging(runningBundleIDs: running, mainWindowIdentifiableBundleIDs: identifiable)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(stores.messaging.$bundleIDs, stores.drawer.$bundleIDs, running.$runningBundleIDs)
            .receive(on: DispatchQueue.main)
            .sink { [stores, badges] _, drawer, running in
                badges.updateMessagingContext(
                    visibleMessagingIDs: AppMembershipProjection.badgeEligibleIDs(
                        isMessagingApp: { stores.messaging.isMessagingApp($0) }, drawerIDs: drawer, runningIDs: running
                    ),
                    runningBundleIDs: running
                )
            }
            .store(in: &cancellables)
    }
}
