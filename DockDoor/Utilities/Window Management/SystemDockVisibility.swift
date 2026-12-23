import Foundation

struct SystemDockState: Codable, Equatable {
    var autohide: Bool?
    var autohideDelay: Double?
    var noBouncing: Bool?

    static let hidden = SystemDockState(autohide: true, autohideDelay: 999, noBouncing: true)

    /// Puts back only what still holds our value, so a change the user made meanwhile survives.
    func restored(over current: SystemDockState) -> SystemDockState {
        SystemDockState(
            autohide: current.autohide == Self.hidden.autohide ? autohide : current.autohide,
            autohideDelay: current.autohideDelay == Self.hidden.autohideDelay ? autohideDelay : current.autohideDelay,
            noBouncing: current.noBouncing == Self.hidden.noBouncing ? noBouncing : current.noBouncing
        )
    }
}

@MainActor
final class SystemDockVisibility {
    private static let domain = "com.apple.dock" as CFString
    private static let originalKey = "originalState"
    // A separate suite: resetting or importing DockDoor's settings must not lose the original Dock state.
    private let store = UserDefaults(suiteName: (Bundle.main.bundleIdentifier ?? "DockDoor") + ".system-dock")

    private var original: SystemDockState? {
        store?.data(forKey: Self.originalKey).flatMap { try? JSONDecoder().decode(SystemDockState.self, from: $0) }
    }

    func hide() {
        if original == nil {
            guard let store, let data = try? JSONEncoder().encode(Self.read()) else { return }
            store.set(data, forKey: Self.originalKey)
        }
        apply(.hidden)
    }

    func restore() {
        guard let original else { return }
        guard apply(original.restored(over: Self.read())) else { return }
        store?.removeObject(forKey: Self.originalKey)
    }

    @discardableResult
    private func apply(_ state: SystemDockState) -> Bool {
        guard state != Self.read() else { return true }
        let values: [(String, CFPropertyList?)] = [
            ("autohide", state.autohide.map { $0 as CFBoolean }),
            ("autohide-delay", state.autohideDelay.map { $0 as CFNumber }),
            ("no-bouncing", state.noBouncing.map { $0 as CFBoolean }),
        ]
        for (key, value) in values { CFPreferencesSetAppValue(key as CFString, value, Self.domain) }
        guard CFPreferencesAppSynchronize(Self.domain), Self.read() == state else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        do {
            try process.run()
        } catch {
            return false
        }
        return true
    }

    private static func read() -> SystemDockState {
        CFPreferencesAppSynchronize(domain)
        func value(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, domain) }
        return SystemDockState(
            autohide: value("autohide") as? Bool,
            autohideDelay: (value("autohide-delay") as? NSNumber)?.doubleValue,
            noBouncing: value("no-bouncing") as? Bool
        )
    }
}
