import AppKit
import Combine

public struct TaskbarDisplayOption: Identifiable, Hashable {
    public let id: String
    public let title: String
}

@MainActor
public final class TaskbarPreferences: ObservableObject {
    public static let heightRange = Double(DockPanelHeight.minimum) ... Double(DockPanelHeight.maximum)
    public static let defaultHeight = Double(DockPanelHeight.default.points)
    public static let labelWidthRange = Double(WindowLabelWidth.minimum) ... Double(WindowLabelWidth.maximum)
    public static let defaultLabelWidth = Double(WindowLabelWidth.default.points)
    public static let autoHideDelayRange = AppSettingsStore.finiteDelayMin ... AppSettingsStore.finiteDelayMax
    public static let defaultAutoHideDelay = AppSettingsStore.defaultEnabledEdgeAutoHideDelay

    private let store: AppSettingsStore
    private var screens: [(uuid: String, title: String)] = []
    private var cancellables = Set<AnyCancellable>()
    var onLayoutEditing: ((TaskbarLayoutKind, Bool) -> Void)?

    init(store: AppSettingsStore) {
        self.store = store
        screens = DisplayIdentity.connectedScreenOptions()
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.screens = DisplayIdentity.connectedScreenOptions()
            }
            .store(in: &cancellables)
    }

    public var height: Double {
        get { Double(store.dockPanelHeight.points) }
        set { store.setDockPanelHeight(DockPanelHeight(clamping: CGFloat(newValue))) }
    }
    public var labelWidth: Double {
        get { Double(store.windowLabelWidth.points) }
        set { store.setWindowLabelWidth(WindowLabelWidth(clamping: CGFloat(newValue))) }
    }
    public var usesFixedLabelWidth: Bool {
        get { store.fixedWindowLabelWidth }
        set { store.setFixedWindowLabelWidth(newValue) }
    }
    public var showsShelf: Bool {
        get { store.showShelf }
        set { store.setShowShelf(newValue) }
    }
    public var showsTrash: Bool {
        get { store.showTrash }
        set { store.setShowTrash(newValue) }
    }
    public var keepsWindowsAboveBar: Bool {
        get { store.windowLiftEnabled }
        set { store.setWindowLiftEnabled(newValue) }
    }
    public var autoHides: Bool {
        get { store.edgeAutoHideEnabled }
        set { if newValue != store.edgeAutoHideEnabled { store.toggleEdgeAutoHideMode() } }
    }
    public var autoHideDelay: Double {
        get { min(max(store.edgeAutoHideDelay, Self.autoHideDelayRange.lowerBound), Self.autoHideDelayRange.upperBound) }
        set { store.setEdgeAutoHideDelay(newValue) }
    }

    private var presentation: TaskbarScreenMenuPresentation {
        TaskbarScreenMenuPresentation(placement: store.taskbarScreenPlacement, connectedScreens: screens)
    }
    public var showsDisplayPicker: Bool { !presentation.isHidden }
    public var displayOptions: [TaskbarDisplayOption] {
        presentation.items.map { TaskbarDisplayOption(id: $0.selection.token, title: $0.title) }
    }
    public var displaySelection: String {
        get { presentation.items.first(where: \.isChecked)?.selection.token ?? "followMouse" }
        set {
            guard let selection = TaskbarScreenMenuPresentation.Selection(token: newValue) else { return }
            switch selection {
            case .followMouse: store.setTaskbarScreenPlacement(.followMouse)
            case .allScreens: store.setTaskbarScreenPlacement(.allScreens)
            case .allScreensPerDisplay: store.setTaskbarScreenPlacement(.allScreensPerDisplay)
            case let .screen(uuid):
                guard let screen = screens.first(where: { $0.uuid == uuid }) else { return }
                store.setTaskbarScreenPlacement(.pinned(PinnedScreenSelection(uuid: uuid, name: screen.title)))
            }
        }
    }

    public func heightEditingChanged(_ isEditing: Bool) { onLayoutEditing?(.height, isEditing) }
    public func labelWidthEditingChanged(_ isEditing: Bool) { onLayoutEditing?(.labelWidth, isEditing) }
}
