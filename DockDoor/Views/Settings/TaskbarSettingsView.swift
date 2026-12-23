import Defaults
import SwiftUI
import WindowTaskbar

struct TaskbarSettingsView: View {
    @ObservedObject private var taskbar = WindowTaskbarCoordinator.shared
    @Default(.enableWindowTaskbar) var enableWindowTaskbar
    @Default(.taskbarShowWindowPreviews) var taskbarShowWindowPreviews
    @Default(.taskbarPreviewAllAppWindows) var taskbarPreviewAllAppWindows
    @Default(.taskbarShowFolderPreviews) var taskbarShowFolderPreviews
    @Default(.hideSystemDockWithTaskbar) var hideSystemDockWithTaskbar

    var body: some View {
        SettingsFormView {
            taskbarSection
            if enableWindowTaskbar {
                previewsSection
                if let preferences = taskbar.preferences {
                    TaskbarLayoutSection(preferences: preferences)
                    TaskbarBehaviorSection(preferences: preferences)
                }
                systemDockSection
            }
        }
    }

    private var taskbarSection: some View {
        SettingsSection("Window taskbar") {
            Toggle(isOn: $enableWindowTaskbar) { Text("Enable Window Taskbar") }
                .settingsSearchTarget("taskbar.enable")
                .settingsAnnotation("Show every open window in a bar along the bottom edge.")
                .onChange(of: enableWindowTaskbar) { _ in taskbar.applySettings() }

            switch taskbar.blocker {
            case .accessibility:
                SettingsCallout(message: Text("The taskbar needs Accessibility permission."), actionTitle: "Try Again") { taskbar.applySettings() }
            case let .conflictingApp(name):
                SettingsCallout(message: Text("Quit \(name) to use the taskbar. Two taskbars can’t share the bottom edge."))
            case nil:
                if enableWindowTaskbar, !hideSystemDockWithTaskbar, DockUtils.getDockPosition() == .bottom {
                    SettingsCallout(
                        message: Text("The system Dock covers the taskbar while both are at the bottom of the screen."),
                        actionTitle: "Hide System Dock"
                    ) { hideSystemDockWithTaskbar = true }
                }
            }
        }
    }

    private var previewsSection: some View {
        SettingsSection("Previews") {
            Toggle(isOn: $taskbarShowWindowPreviews) { Text("Show window previews on hover") }
                .settingsSearchTarget("taskbar.windowPreviews")
            Toggle(isOn: $taskbarPreviewAllAppWindows) { Text("Preview all windows of the app") }
                .settingsSearchTarget("taskbar.allAppWindows")
                .settingsAnnotation("Otherwise a window’s item previews only that window.")
                .disabled(!taskbarShowWindowPreviews)
            Toggle(isOn: $taskbarShowFolderPreviews) { Text("Show folder contents on hover") }
                .settingsSearchTarget("taskbar.folderPreviews")
        }
    }

    private var systemDockSection: some View {
        SettingsSection("System Dock") {
            Toggle(isOn: $hideSystemDockWithTaskbar) { Text("Hide the system Dock while the taskbar is on") }
                .settingsSearchTarget("taskbar.hideSystemDock")
                .settingsAnnotation(
                    "Your Dock settings come back when the taskbar or DockDoor quits.",
                    more: "If DockDoor stops unexpectedly, open it again or press Option+Cmd+D to show the Dock."
                )
                .onChange(of: hideSystemDockWithTaskbar) { _ in taskbar.applySettings() }

            if hideSystemDockWithTaskbar {
                Button("Restore System Dock") { hideSystemDockWithTaskbar = false }
                    .buttonStyle(.settings)
            }
        }
    }
}

private struct TaskbarLayoutSection: View {
    @ObservedObject var preferences: TaskbarPreferences

    var body: some View {
        SettingsSection("Size and items") {
            SettingsSliderRow(title: "Taskbar height", value: $preferences.height, range: TaskbarPreferences.heightRange,
                              defaultValue: TaskbarPreferences.defaultHeight, unit: "pt",
                              onEditingChanged: preferences.heightEditingChanged)
                .settingsSearchTarget("taskbar.height")
            SettingsSliderRow(title: "Window title width", value: $preferences.labelWidth, range: TaskbarPreferences.labelWidthRange,
                              defaultValue: TaskbarPreferences.defaultLabelWidth, unit: "pt",
                              onEditingChanged: preferences.labelWidthEditingChanged)
                .settingsSearchTarget("taskbar.labelWidth")
            Toggle(isOn: $preferences.usesFixedLabelWidth) { Text("Keep all titles the same width") }
                .settingsSearchTarget("taskbar.fixedLabelWidth")
            Toggle(isOn: $preferences.showsShelf) { Text("Show file shelf") }
                .settingsSearchTarget("taskbar.shelf")
            Toggle(isOn: $preferences.showsTrash) { Text("Show Trash") }
                .settingsSearchTarget("taskbar.trash")
            SettingsNote(icon: "folder", text: "Right-click a folder on the taskbar to change its color or icon.")
        }
    }
}

private struct TaskbarBehaviorSection: View {
    @ObservedObject var preferences: TaskbarPreferences

    var body: some View {
        SettingsSection("Behavior") {
            Toggle(isOn: $preferences.keepsWindowsAboveBar) { Text("Keep maximized windows above the taskbar") }
                .settingsSearchTarget("taskbar.windowLift")
                .settingsAnnotation("Resizes a window that would sit under the bar.")
            Toggle(isOn: $preferences.autoHides) { Text("Automatically hide the taskbar") }
                .settingsSearchTarget("taskbar.autoHide")
            if preferences.autoHides {
                SettingsSliderRow(title: "Show delay", value: $preferences.autoHideDelay, range: TaskbarPreferences.autoHideDelayRange,
                                  defaultValue: TaskbarPreferences.defaultAutoHideDelay, unit: "s", step: 0.1)
                    .settingsSearchTarget("taskbar.autoHideDelay")
                    .settingsAnnotation("How long the pointer rests on the bottom edge before the taskbar appears.")
            }
            if preferences.showsDisplayPicker {
                Picker("Display", selection: $preferences.displaySelection) {
                    ForEach(preferences.displayOptions) { Text(verbatim: $0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
                .settingsSearchTarget("taskbar.display")
            }
        }
    }
}
