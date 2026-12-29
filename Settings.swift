import SwiftUI
import ServiceManagement

/// What the window shows that is not a stored setting.
final class Status: ObservableObject {
    static let shared = Status()
    @Published var trackpadFound = true
    @Published var trusted = NativeKeys.allowed
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var blocked = UserDefaults.standard.stringArray(forKey: "blockedApps") ?? [] {
        didSet { if blocked != oldValue { UserDefaults.standard.set(blocked, forKey: "blockedApps") } }
    }
    func refresh() {
        trusted = NativeKeys.allowed
        if trusted, !UserDefaults.standard.bool(forKey: "hadAccess") { UserDefaults.standard.set(true, forKey: "hadAccess") }
        login = SMAppService.mainApp.status == .enabled
        blocked = UserDefaults.standard.stringArray(forKey: "blockedApps") ?? []
    }
    func setLogin(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { NSAlert(error: error).runModal() }
        refresh()
    }
}

/// What an edge controls.
enum Role { case volume, brightness, keyboard, apps }

struct OpenApp: Identifiable { let id: pid_t, name: String, icon: NSImage, url: URL? }

/// The trackpad as it is right now, for the windows.
final class Stage: ObservableObject {
    static let shared = Stage()
    var visible = false
    var running: () -> [OpenApp] = { [] }
    @Published var active: Role?
    @Published var level: [Role: Float] = [:]
    @Published var apps: [OpenApp] = []
    @Published var picked = 0
    @Published var pull: CGFloat = 0        // the chosen app on its way down
    @Published var output: String?          // what is playing

    func set(_ r: Role, _ v: Float?) { if level[r] != v { level[r] = v } }
    /// The levels also change by keys and Control Center.
    func poll() {
        let asked = ProcessInfo.processInfo.systemUptime
        Later.ask({ (Volume.heard, Brightness.get(), KeyboardLight.get(), Volume.output) }) { [self] v, b, k, name in
            if output != name { output = name }
            guard Later.last < asked - 0.3 else { return }        // a hand is on it, and knows better
            set(.volume, v); set(.brightness, b); set(.keyboard, k)
        }
        guard active != .apps else { return }
        let now = Array(running().prefix(10))
        // Their pictures are drawn first, away from the main thread, so that no finger ever waits for them.
        if now.map(\.id) != apps.map(\.id) { Crisp.ready(now) { [self] in if active != .apps { apps = now } } }
        if picked != 0 { picked = 0 }
    }
}

/// Apart from `Stage`, so that only the dots redraw with the fingers.
final class Fingers: ObservableObject {
    static let shared = Fingers()
    @Published var touches: [Touch] = []
}
