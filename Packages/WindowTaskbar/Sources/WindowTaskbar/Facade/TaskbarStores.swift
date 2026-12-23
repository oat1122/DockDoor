import AppKit

@MainActor
final class TaskbarStores {
    private static let seededKey = "windowTaskbarSeeded"

    let inventoryLog = WindowInventoryAnomalyLog()
    let topology = DisplayTopologyStore(initialSnapshot: DisplayIdentity.topologySnapshot())
    let settings = AppSettingsStore()
    let drawer = DrawerStore()
    let messaging = MessagingAppStore()
    let kept = KeptAppStore()
    let drawerOrder = DrawerOrderStore()
    let folders = PinnedFolderStore()
    let shelf = ShelfStore()
    var isAccessibilityTrusted = false

    lazy var stripOrder = StripOrderStore(
        keptIDsProvider: { [kept] in Set(kept.bundleIDs) },
        stableKeptOrderProvider: { [kept, messaging] in kept.bundleIDs.filter { !messaging.contains($0) } },
        inventoryLog: inventoryLog
    )
    lazy var membership = AppMembershipController(keptAppStore: kept, drawerStore: drawer, messagingStore: messaging)
    lazy var folderCovers = PinnedFolderCoverStore(
        sortOrderProvider: { [folders] in folders.sortOrder(for: $0) },
        isUnopenedSeed: { [folders] in folders.isUnopenedSeed($0) },
        appearanceProvider: { [folders] in folders.appearance(for: $0) }
    )

    func seedOnFirstStart() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.seededKey) else { return }
        defaults.set(true, forKey: Self.seededKey)
        settings.seedWindowLiftEnabledForFreshInstall(lineage: .pristine)
        settings.armTaskbarPerDisplaySeedForFreshInstall(lineage: .pristine)
        folders.seedDownloadsForFreshInstall(lineage: .pristine)
        kept.seedSystemAppLauncherForFreshInstall(lineage: .pristine) {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        }
    }
}
