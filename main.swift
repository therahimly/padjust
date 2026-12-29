import AppKit
import SwiftUI
import ServiceManagement

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    /// The flower of the app's icon, that opens from the edge, for the menu bar.
    private static let mark: NSImage = {
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let edge = NSPoint(x: 11.4, y: 9)
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 15.6, height: 18)).addClip()
            for k in 0...9 {
                let a = (108 + 36 * Double(k)) * .pi / 180, p = NSBezierPath()
                p.move(to: NSPoint(x: edge.x + 3.9 * cos(a), y: edge.y + 3.9 * sin(a))); p.line(to: NSPoint(x: edge.x + 6.7 * cos(a), y: edge.y + 6.7 * sin(a)))
                p.lineWidth = 2.8; p.lineCapStyle = .round; p.stroke()
            }
            return true
        }
        i.isTemplate = true; i.accessibilityDescription = "Padjust"
        return i
    }()
    private let gesture = EdgeGesture()
    private let hud = HUD()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var value: Float?, label = ""      // asked for once a slide: a speaker over Bluetooth takes its time to answer
    private var cursor: CGPoint?
    private var trackpadFound = false
    private var native = false        // this slide drives Apple's own panel
    private var panelShown = false
    private var switching = false, practice = false     // this slide picks an app
    private var blockedApps: [String] { defaults.stringArray(forKey: "blockedApps") ?? [] }
    private var inBlockedApp = false
    private let switcher = Switcher()

    private let window = PadWindow()
    private var sliding: Role?
    private var running: Bool?

    func applicationDidFinishLaunching(_ n: Notification) {
        #if !DRIVE
        if Home.settle() { return }
        #endif
        defaults.register(defaults: Room.factory)
        item.button?.image = Self.mark
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        NSApp.mainMenu = mainMenu()
        Trackpad.shared.onTouches = { [weak self] in self?.handle($0) }
        Stage.shared.running = { [weak self] in self?.switcher.running() ?? [] }
        switcher.prepare()          // before anything moves that it could hold up
        restart()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(slept), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: UserDefaults.didChangeNotification, object: nil)
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == kAEOpenApplication && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        // Opens at login from the start; whoever does not want that turns it off once and it stays off.
        // Not from the disk image it came on: that is gone at the next login. It is asked for once it runs from its own place.
        let updated = defaults.bool(forKey: "loginAsked") && defaults.object(forKey: "hadAccess") == nil
        if !Home.passing, !defaults.bool(forKey: "loginAsked") {
            defaults.set(true, forKey: "loginAsked")
            do { try SMAppService.mainApp.register() } catch { NSLog("Padjust: not opening at login: \(error)") }
        }
        if !atLogin { window.show() }
        #if !DRIVE
        // A new version is a stranger to macOS: the switch in System Settings stays on, but means the old one. Asked for once.
        if NativeKeys.allowed { defaults.set(true, forKey: "hadAccess") }
        else if updated || defaults.bool(forKey: "hadAccess") { defaults.set(false, forKey: "hadAccess"); NativeKeys.requestAccess() }
        #endif
        #if DRIVE
        Drive.begin()
        #endif
    }

    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { window.show(); return false }

    @objc private func settingsChanged() {
        DispatchQueue.main.async { [self] in
            if running != defaults.bool(forKey: "enabled") { restart() } else { applySettings() }
        }
    }

    private func applySettings() {
        gesture.edgeWidth = defaults.float(forKey: "edge")
        gesture.protection = Protection(rawValue: defaults.integer(forKey: "protection")) ?? .normal
        appChanged()
    }

    func applicationWillTerminate(_ n: Notification) { if running != nil { suspend() } }

    private func suspend() {
        Trackpad.shared.stop()
        if gesture.cancel() != nil { finish() }
        _ = gesture.update([], time: 0)
    }

    @objc private func slept() { suspend() }
    @objc private func woke() { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.restart() } }

    private func restart() {
        suspend()
        running = defaults.bool(forKey: "enabled")
        if running == true { trackpadFound = Trackpad.shared.start() }
        Status.shared.trackpadFound = trackpadFound
        applySettings()
    }

    /// The menu bar icon dims wherever the gestures are off.
    @objc private func appChanged() {
        if let front = NSWorkspace.shared.frontmostApplication { switcher.used(front) }
        warm(after: 0.4)
        gesture.pullEnabled = defaults.bool(forKey: "pullQuit")
        gesture.topEnabled = defaults.bool(forKey: "top")
        gesture.bottomEnabled = defaults.bool(forKey: "bottom")
        if NativeKeys.allowed { ClickFilter.start() }
        inBlockedApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(blockedApps.contains) ?? false
        item.button?.appearsDisabled = !defaults.bool(forKey: "enabled") || inBlockedApp
    }

    /// The panel of the top edge is made while nobody waits for it.
    private var warming: DispatchWorkItem?
    private func warm(after t: Double) {
        warming?.cancel()
        let w = DispatchWorkItem { [self] in if gesture.isTracking || Tour.shared.on { warm(after: 1) } else { switcher.prepare() } }
        warming = w
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
    }

    // MARK: Gesture

    private func glyph(_ edge: Edge) -> Glyph {
        switch edge {
        case .top, .bottom: return .keyboard       // the top edge has no level
        case .left, .right: return (edge == .right) != defaults.bool(forKey: "swapped") ? .volume : .brightness
        }
    }
    private func role(_ e: Edge) -> Role {
        if e == .top { return .apps }
        switch glyph(e) { case .volume: return .volume; case .brightness: return .brightness; case .keyboard: return .keyboard }
    }
    private func title(_ g: Glyph) -> String {
        switch g { case .volume: return Volume.output ?? Text.sound.string; case .brightness: return Text.displayTitle; case .keyboard: return Text.keyboardTitle }
    }
    private func level(_ g: Glyph) -> Float? {
        switch g { case .volume: return Volume.get(); case .brightness: return Brightness.get(); case .keyboard: return KeyboardLight.get() }
    }
    private func setLevel(_ g: Glyph, _ v: Float) {
        Later.set(g == .volume ? .volume : g == .brightness ? .brightness : .keyboard, v)
    }

    private func handle(_ touches: [Touch]) {
        // A pressed button means click or drag, not a slide.
        var blocked = NSEvent.pressedMouseButtons != 0
        if !gesture.isActive {      // hands on the keyboard brush the trackpad
            blocked = blocked || inBlockedApp || CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < 0.7
                || (gesture.protection == .fnKey && !NSEvent.modifierFlags.contains(.function))
        }
        #if DRIVE
        blocked = !gesture.isActive && inBlockedApp
        #endif
        gesture.eager = Stage.shared.visible && NSApp.isActive
        let wasTracking = gesture.isTracking
        let event = blocked && !touches.isEmpty ? gesture.cancel() : gesture.update(touches, time: ProcessInfo.processInfo.systemUptime)
        if !wasTracking && gesture.isTracking { cursor = CGEvent(source: nil)?.location }

        if Stage.shared.visible {
            Fingers.shared.touches = touches
            if !touches.isEmpty { Tour.shared.felt() }
            if case .began(let e) = event { Stage.shared.active = role(e) } else if !gesture.isActive, Stage.shared.active != nil { Stage.shared.active = nil }
        }

        switch event {
        case .began(let edge):
            native = edge.isSide && defaults.bool(forKey: "applePanel") && NativeKeys.allowed
            panelShown = false
            #if !DRIVE
            CGAssociateMouseAndMouseCursorPosition(0)
            #endif
            holdCursor()
            switching = edge == .top
            sliding = role(edge)
            practice = Tour.shared.on             // what began as practice stays practice
            Tour.shared.began(role(edge))
            if switching { switcher.begin(at: touches.first?.x ?? 0.3); showPick(); return }
            value = level(glyph(edge)); label = title(glyph(edge))
            if !native { hud.show(glyph(edge), title: title(glyph(edge)), value: value) }
        case .moved(let edge, let dy):
            holdCursor()
            guard dy != 0 else { return }
            if edge == .top { if switcher.move(dy) { tick(); showPick() } } else { apply(dy, glyph(edge)) }
            Tour.shared.moved(role(edge), dy)
        case .pulled(let p):
            holdCursor()
            let before = switcher.pulled
            switcher.pull(CGFloat(p), practice: practice)
            if (before >= 1) != (switcher.pulled >= 1) { tick() }
            if Stage.shared.visible { showPick(); Stage.shared.pull = switcher.pulled }
        case .ended:
            finish(lifted: touches.isEmpty)       // a second finger or leaving the edge cancels
        case .doubleTap(let edge):
            guard glyph(edge) == .volume, defaults.bool(forKey: "tapMute") else { return }
            dropClick()
            if defaults.bool(forKey: "applePanel") && NativeKeys.allowed { NativeKeys.mute() }
            else { hud.show(.volume, title: title(.volume), value: Volume.toggleMute()) }
            tick()
            Tour.shared.tapped()
        case nil:
            break
        }
    }

    private func showPick() {
        guard Stage.shared.visible else { return }
        Stage.shared.apps = switcher.shown
        Stage.shared.picked = switcher.chosen
    }

    private func dropClick() { ClickFilter.start(); ClickFilter.dropNextClick() }

    private func holdCursor() {
        #if DRIVE
        return
        #endif
        if let cursor, let now = CGEvent(source: nil)?.location, now != cursor { CGWarpMouseCursorPosition(cursor) }
    }

    private func finish(lifted: Bool = false) {
        CGAssociateMouseAndMouseCursorPosition(1)
        if switching {
            let tour = practice || Tour.shared.on, falls = lifted && switcher.pulled >= 1
            if falls, Stage.shared.visible, let icon = switcher.picture { Matter.shared.crumble(icon) }
            switcher.end(open: lifted, practice: tour)
            if Stage.shared.pull != 0 { withAnimation(falls ? nil : .spring(response: 0.3, dampingFraction: 0.8)) { Stage.shared.pull = 0 } }
            if falls { Tour.shared.fell() }
        } else if !native { hud.release() }
        if let sliding { Tour.shared.released(sliding) }
        sliding = nil
        switching = false
        value = nil
        cursor = nil
    }

    private func tick() {
        if defaults.bool(forKey: "haptics") { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    private func apply(_ dy: Float, _ g: Glyph) {
        let old = value ?? 0
        let new = min(1, max(0, old + dy * defaults.float(forKey: "sensitivity")))
        if value != nil && new != old && (new == 0 || new == 1 || (old < 0.5) != (new < 0.5)) { tick() }
        if native {
            var count = 0
            if value != nil {
                value = new
                count = Int((new * NativeKeys.steps).rounded()) - Int((old * NativeKeys.steps).rounded())
            }
            // Already at the limit, or not adjustable: one press still brings the panel up.
            if count == 0 && !panelShown && (value == nil || new == old) { count = dy > 0 ? 1 : -1 }
            if count != 0 {
                panelShown = true
                NativeKeys.press(volume: g == .volume, up: count > 0, count: abs(count))
            }
            return
        }
        if value != nil && new != old {
            value = new
            setLevel(g, new)
        }
        if Stage.shared.visible { Stage.shared.set(g == .volume ? .volume : g == .brightness ? .brightness : .keyboard, value) }
        hud.show(g, title: label, value: value, sliding: true)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let enabled = defaults.bool(forKey: "enabled")
        if enabled && !trackpadFound {
            menu.addItem(withTitle: Text.noTrackpad.string, action: nil, keyEquivalent: "")
        }
        add(menu, Text.active.string, #selector(toggleEnabled), on: enabled)
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, id != Bundle.main.bundleIdentifier {
            addApp(menu, String(format: Text.offIn.string, front.localizedName ?? id), id)
        }
        menu.addItem(.separator())
        add(menu, "Padjust", #selector(openWindow), on: false)
        add(menu, Text.settings.string, #selector(openSettings), on: false)
        menu.items.last?.keyEquivalent = ","
        menu.addItem(.separator())
        add(menu, Text.quit.string, #selector(quit), on: false)
        menu.items.last?.keyEquivalent = "q"
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, on: Bool) {
        let i = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        i.target = self
        i.state = on ? .on : .off
    }

    private func addApp(_ menu: NSMenu, _ title: String, _ id: String) {
        add(menu, title, #selector(toggleApp(_:)), on: blockedApps.contains(id))
        menu.items.last?.representedObject = id
    }

    /// Only seen while the window is open.
    private func mainMenu() -> NSMenu {
        let bar = NSMenu(), menu = NSMenu()
        add(menu, Text.settings.string, #selector(openSettings), on: false)
        menu.items.last?.keyEquivalent = ","
        menu.addItem(.separator())
        menu.addItem(withTitle: Text.close.string, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(.separator())
        add(menu, Text.quit.string, #selector(quit), on: false)
        menu.items.last?.keyEquivalent = "q"
        let first = NSMenuItem()
        first.submenu = menu
        bar.addItem(first)
        return bar
    }

    @objc func openSettings() { window.show(settings: true) }
    @objc private func openWindow() { window.show() }
    @objc private func toggleApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        defaults.set(blockedApps.contains(id) ? blockedApps.filter { $0 != id } : blockedApps + [id], forKey: "blockedApps")
        Status.shared.refresh()
        appChanged()
    }
    @objc private func toggleEnabled() { defaults.set(!defaults.bool(forKey: "enabled"), forKey: "enabled") }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
