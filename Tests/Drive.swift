import AppKit
import SwiftUI

/// Uses the app with made-up fingers and measures how long it keeps them waiting. Only in the test build (-D DRIVE):
/// levels are pretended, the pointer and the real trackpad are left alone.
enum Drive {
    static var muted = false
    private static let lock = NSLock()
    private static var levels: [Role: Float] = [.volume: 0.5, .brightness: 0.6, .keyboard: 0.3]
    static func level(_ r: Role) -> Float? { lock.lock(); defer { lock.unlock() }; return levels[r] }
    static func put(_ r: Role, _ v: Float?) { usleep(3000); lock.lock(); levels[r] = v; lock.unlock() }

    static let t0 = CACurrentMediaTime()
    static func say(_ s: String) { print(String(format: "%7.3f  ", CACurrentMediaTime() - t0) + s); fflush(stdout) }
    static var fails = 0
    static func check(_ what: String, _ ok: Bool) { if !ok { fails += 1 }; say((ok ? "ok    " : "FAIL  ") + what) }

    // MARK: How smooth it is

    private static var before = 0.0, frames = 0, worst = 0.0
    static func frame(_ now: Double) {
        if before > 0, now - before < 0.5 { frames += 1; if now - before > 0.030 { say("      frame gap \(Int((now - before) * 1000)) ms") }; worst = max(worst, now - before) }
        before = now
    }
    private static func watch() {
        Thread { while true {
            let a = CACurrentMediaTime(), s = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { s.signal() }
            if s.wait(timeout: .now() + 0.08) == .timedOut { let w = Where.now(); s.wait(); if Where.told < 6 { Where.told += 1; say("      stuck in " + w.prefix(45).joined(separator: " < ")) } }
            let d = CACurrentMediaTime() - a
            if d > 0.025 { say("      main thread busy \(Int(d * 1000)) ms") }
            usleep(3000)
        } }.start()
    }

    // MARK: Fingers

    static func wait(_ t: Double) { usleep(UInt32(t * 1e6)) }
    static func on<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
    @discardableResult static func until(_ what: String, _ most: Double, _ f: @escaping () -> Bool) -> Double {
        let a = CACurrentMediaTime()
        while !on(f) { if CACurrentMediaTime() - a > most { check("\(what) (waited \(most) s)", false); return most }; usleep(4000) }
        let d = CACurrentMediaTime() - a; say(String(format: "      %@ after %.2f s", what, d)); return d
    }
    private static var id: Int32 = 1
    private static func at(_ x: Float, _ y: Float) { Trackpad.shared.inject([Touch(id: id, x: x, y: y, major: 9)]); usleep(8000) }
    /// Through the points, `d` seconds each, 120 times a second.
    static func finger(_ p: [(Float, Float)], _ d: Double = 0.4, hold: Double = 0, lift: Bool = true) {
        id += 1
        at(p[0].0, p[0].1)
        for (a, b) in zip(p, p.dropFirst()) { let n = max(1, Int(d * 120)); for i in 1...n { let k = Float(i) / Float(n); at(a.0 + (b.0 - a.0) * k, a.1 + (b.1 - a.1) * k) } }
        if hold > 0 { for _ in 0..<Int(hold * 120) { at(p.last!.0, p.last!.1) } }
        if lift { Trackpad.shared.inject([]) }
    }
    static func tapTwice(_ x: Float) { for _ in 0..<2 { finger([(x, 0.5)], hold: 0.05); wait(0.10) } }
    static let up: [(Float, Float)] = [(0.985, 0.3), (0.985, 0.75)], swipe: [(Float, Float)] = [(0.25, 0.985), (0.6, 0.985)], keys: [(Float, Float)] = [(0.25, 0.02), (0.75, 0.02)]
    static let nightAndDay: [(Float, Float)] = [(0.015, 0.8), (0.015, 0.2), (0.015, 0.8)], middle: [(Float, Float)] = [(0.5, 0.5), (0.55, 0.5)]

    static func shot(_ name: String) {
        if ProcessInfo.processInfo.environment["NOSHOT"] != nil { return wait(0.03) }
        let dir = ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory()
        for w in on({ NSApp.windows.filter { $0.isVisible && $0.alphaValue > 0.1 && $0.frame.width > 60 }.map { ($0.windowNumber, $0.title) } }) {
            guard let i = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.0), [.boundsIgnoreFraming, .nominalResolution]) else { continue }
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)\(w.1.isEmpty ? "-panel" : "").png"))
        }
    }

    static func begin() {
        Where.main = mach_thread_self()
        watch()
        let what = ProcessInfo.processInfo.environment["PLAY"] ?? "tour"
        Thread {
            switch what { case "tour": tour(); case "odd": odd(); case "dead": deadClock(); default: rest() }
            say("frames \(frames), longest gap \(Int(worst * 1000)) ms"); say(fails == 0 ? "ALL OK" : "\(fails) FAILED")
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }.start()
    }
    @discardableResult private static func step(_ s: Tour.Step, _ most: Double = 6) -> Double { until("step \(s)", most) { Tour.shared.step == s } }
    private static func reopen() { on { _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: true) } }

    /// As someone does who knows nothing yet, and does everything right.
    static func tour() {
        let t = Tour.shared
        until("tour on", 3) { t.on }; step(.touch); shot("1-touch0")
        until("picture near", 2) { t.near }; wait(0.05)
        finger(middle, 0.2)               // a short touch at once
        let a = until("answered the first touch", 3) { t.step != .touch }; check(String(format: "a short first touch counts (%.2f s)", a), a < 2.5)
        if on({ t.step == .touch }) { finger(middle, 1.2) }
        step(.edge(.volume)); wait(0.8); shot("2-right")
        finger(up, 0.5, hold: 0.2, lift: false); wait(0.1); shot("2-right-used"); Trackpad.shared.inject([])
        step(.edge(.brightness), 4); wait(0.4); shot("3-left")
        finger([(0.015, 0.8), (0.015, 0.2)], 0.5, hold: 0.1); wait(0.3); shot("3-moon"); wait(0.3); finger([(0.015, 0.2), (0.015, 0.8)], 0.5)
        step(.edge(.keyboard), 4); wait(0.4); shot("4-bottom"); finger(keys, 0.5)
        step(.edge(.apps), 4); wait(0.4); finger(swipe, 0.5, hold: 0.2, lift: false); shot("5-top"); Trackpad.shared.inject([])
        step(.tap, 4); wait(0.4); shot("6-tap"); tapTwice(0.985); wait(1.0)
        check("muted after the first double tap", muted); shot("6-muted"); check("still asks for the second one", on { t.step == .tap }); wait(0.6)
        tapTwice(0.985); step(.end, 4); check("not left muted", !muted); wait(1.8); shot("7-end")
        until("tour over", 12) { !t.on }; wait(1); shot("8-after")
        check("remembered", !on { t.due })
    }

    /// Above 0 no Metal view ever gets its clock to run.
    static var dead = 0
    /// Opened again after a night: the clock of the Metal view is dead and does not say so.
    static func deadClock() {
        let m = Matter.shared, w = on { NSApp.windows.first { $0.title == "Padjust" }! }
        func close() { on { w.close() }; wait(0.5) }
        func opens(_ what: String, _ most: Double = 2.6) {
            reopen(); wait(0.05); check("\(what): the name comes first", !on { m.arrived })
            let a = until("\(what): opened", 6) { m.arrived }; check("\(what): in time", a < most)
            let p = on { m.pictures }; wait(1); let q = on { m.pictures } - p; check("\(what): \(q) pictures in a second", q > 30)
        }
        on { Tour.shared.finish() }; wait(1.5)
        for i in 1...(ProcessInfo.processInfo.environment["SHORT"] != nil ? 1 : 6) { close(); opens("again \(i)") }
        func draws(_ what: String) { let a = CACurrentMediaTime(), p = on { m.pictures }; until(what, 2) { m.wake(); return m.pictures > p + 5 }; check("\(what): at once", CACurrentMediaTime() - a < 0.35) }
        on { NSApp.hide(nil) }; wait(1.2)
        say("      hidden: \(on { "\(NSApp.isHidden) shown \(w.isVisible) seen \(w.occlusionState.contains(.visible)) stage \(Stage.shared.visible)" })"); on { NSApp.unhide(nil); w.orderFrontRegardless() }        // it comes back behind the others
        until("system shows it again", 3) { !NSApp.isHidden && w.occlusionState.contains(.visible) }
        say("      back: \(on { "\(NSApp.isHidden) shown \(w.isVisible) seen \(w.occlusionState.contains(.visible)) stage \(Stage.shared.visible) lives \(m.lives)" })"); draws("hidden and back")
        if ProcessInfo.processInfo.environment["SHORT"] != nil { return }
        on { w.miniaturize(nil) }; wait(1.5); on { w.deminiaturize(nil) }; wait(0.7); draws("out of the Dock")
        close(); on { m.die() }; opens("dead while closed"); shot("x-closed")
        close(); reopen(); wait(0.4); on { m.die() }; until("dead while the name is written", 3) { m.arrived }; wait(1); check("it draws", on { !m.handmade }); shot("x-name")
        on { m.die() }; wait(1.2); do { let p = on { m.pictures }; on { m.wake() }; wait(1); check("dead while in use", on { m.pictures } - p > 30) }
        close(); NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil); wait(0.2); on { m.die() }; opens("after the display slept"); shot("x-slept")
        on { dead = 1; m.die() }; close(); opens("no clock at all"); check("drawn by the timer", on { m.handmade }); shot("x-timer")
        close(); on { UserDefaults.standard.set(false, forKey: "toured") }; reopen(); step(.touch, 6); wait(1.2); shot("x-tour"); on { Tour.shared.finish() }
        on { dead = 0 }; close(); opens("a clock again"); check("not by the timer any more", !on { m.handmade }); shot("x-again")
    }

    /// What people really do.
    static func odd() {
        let t = Tour.shared
        func again() { on { t.finish(); muted = false; Matter.shared.arrive(); t.start() }; step(.touch, 5); until("near", 2) { t.near }; wait(1) }
        again(); say("-- a little slide on an edge first, then a touch in the middle")
        finger([(0.985, 0.4), (0.985, 0.5)], 0.2); wait(0.6); finger(middle, 0.6); until("moves on", 4) { t.step != .touch }
        say("-- the wrong edge first"); wait(0.5); finger(nightAndDay, 0.4); wait(1.6)
        check("asks for the right one still", on { t.step == .edge(.volume) }); finger(up, 0.5); until("skips what is known", 4) { t.step == .edge(.keyboard) }
        say("-- goes on to the next edge without a pause"); finger(keys, 0.4); wait(0.15); finger(swipe, 0.5); until("goes to the taps", 5) { t.step == .tap }
        tapTwice(0.985); wait(0.45); tapTwice(0.985); step(.end, 5); wait(0.4); check("not left muted", !muted)
        again(); say("-- closed half way and opened again"); on { NSApp.windows.first { $0.title == "Padjust" }?.close() }; wait(0.8); check("paused", !on { t.on })
        on { UserDefaults.standard.set(false, forKey: "toured") }; reopen(); step(.touch, 6)
        say("-- no brightness to change"); put(.brightness, nil); again()
        finger(middle, 0.6); step(.edge(.volume)); finger(up, 0.5); step(.edge(.brightness), 4); finger(nightAndDay, 0.4); step(.edge(.keyboard), 4)
        put(.brightness, 0.6); on { t.finish() }
    }

    static func rest() {        let stage = Stage.shared, d = UserDefaults.standard
        on { Tour.shared.finish() }; wait(1.5); shot("a-main")
        say("-- settings"); for _ in 0..<2 { on { Room.shared.settings = true }; wait(0.8); shot("b-settings"); on { Room.shared.settings = false }; wait(0.7) }
        say("-- edges in the window"); finger(up, 0.5, hold: 0.1); wait(0.2); check("volume went up \(level(.volume)!)", level(.volume)! > 0.8)
        finger([(0.015, 0.8), (0.015, 0.1)], 0.5); wait(0.2); check("brightness went down \(level(.brightness)!)", level(.brightness)! < 0.1)
        finger(keys, 0.5); wait(0.2); check("keys went up \(level(.keyboard)!)", level(.keyboard)! > 0.6)
        on { d.set(true, forKey: "swapped") }; wait(0.3); finger([(0.015, 0.8), (0.015, 0.1)], 0.5); wait(0.2); check("swapped: left is the volume \(level(.volume)!)", level(.volume)! < 0.3)
        on { d.set(false, forKey: "swapped"); d.set(false, forKey: "bottom") }; wait(0.3)
        let k = level(.keyboard)!; finger(keys.reversed(), 0.5); wait(0.1); check("bottom edge off", level(.keyboard)! == k)
        on { d.set(true, forKey: "bottom"); d.set(false, forKey: "enabled") }; wait(0.6); shot("c-off"); on { d.set(true, forKey: "enabled") }; wait(0.6)
        say("-- how to pull an app out"); on { d.set(true, forKey: "pullQuit"); Tour.shared.learn() }; step(.pull, 3); wait(1.5); shot("d-pull")
        let out: [(Float, Float)] = [(0.25, 0.985), (0.45, 0.985), (0.45, 0.45)]
        finger(out, 0.4, hold: 0.3, lift: false); shot("d-pulled"); Trackpad.shared.inject([]); wait(0.35); shot("d-dust")
        until("over by itself", 9) { !Tour.shared.on }; on { if Tour.shared.on { say("      step \(String(describing: Tour.shared.step))"); Tour.shared.finish() } }; wait(0.6)

        // A little app of its own, to switch to and to close.
        guard let toy = ProcessInfo.processInfo.environment["TOY"] else { return }
        say("-- a real app"); let name = "local.padjust.toy"
        func running() -> Bool { NSRunningApplication.runningApplications(withBundleIdentifier: name).contains { !$0.isTerminated } }
        func inFront() -> Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == name }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = [toy]; try? p.run()
        until("toy runs", 5, inFront); wait(0.8); reopen(); wait(1)
        /// Step by step until the toy is the chosen one; lifts the finger only there.
        func pick(down: Bool, go: Bool) -> Bool {
            finger([(0.25, 0.985), (0.27, 0.985)], 0.1, lift: false); var x: Float = 0.27
            func here() -> Bool { on { stage.apps.indices.contains(stage.picked) && stage.apps[stage.picked].name == "Toy" } }
            while !here(), x < 0.9 { x += 0.004; at(x, 0.985) }
            for _ in 0..<20 { at(x, 0.985) }
            let found = here()
            guard found, go else { Trackpad.shared.inject([Touch(id: id, x: x, y: 0.985), Touch(id: 999, x: 0.5, y: 0.5)]); usleep(8000); Trackpad.shared.inject([]); return found }
            if down { for i in 1...50 { at(x, 0.985 - 0.011 * Float(i)) }; shot("e-out") }
            Trackpad.shared.inject([]); return true
        }
        check("found in the row", pick(down: false, go: false)); wait(1); check("a second finger cancels", on { NSWorkspace.shared.frontmostApplication == .current })
        if pick(down: false, go: true) { until("switched to it", 3, inFront) }
        say("-- panels over another app"); wait(1); finger(up, 0.5, hold: 0.25, lift: false); shot("f-volume"); Trackpad.shared.inject([]); wait(1.6)
        on { d.set([name], forKey: "blockedApps") }; wait(0.6); let v = level(.volume)!; finger(up.reversed(), 0.5); wait(0.2); check("quiet in an app where it is off", level(.volume)! == v)
        on { d.set([String](), forKey: "blockedApps") }; reopen(); wait(1)
        if running(), pick(down: true, go: true) { until("it was quit", 4) { !running() } } else { check("could pull it out", false) }
        wait(1)
    }
}

/// Where the main thread is right now, read from outside while it keeps everybody waiting.
enum Where {
    static var main = mach_port_t(0), told = 0
    static func now() -> [String] {
        var st = arm_thread_state64_t(), n = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / 4), at = [UInt](repeating: 0, count: 60), k = 0
        guard thread_suspend(main) == KERN_SUCCESS else { return [] }
        let r = withUnsafeMutablePointer(to: &st) { $0.withMemoryRebound(to: natural_t.self, capacity: Int(n)) { thread_get_state(main, ARM_THREAD_STATE64, $0, &n) } }
        if r == KERN_SUCCESS {
            at[0] = UInt(st.__pc); k = 1; var fp = UInt(st.__fp)
            while k < 60, fp > 0x1000, fp % 8 == 0, let p = UnsafePointer<UInt>(bitPattern: fp) { at[k] = p[1] & 0x7fffffffff; k += 1; let next = p[0]; if next <= fp { break }; fp = next }
        }
        thread_resume(main)
        return at[..<k].map { a in var i = Dl_info(); guard dladdr(UnsafeRawPointer(bitPattern: a), &i) != 0, let s = i.dli_sname else { return "?" }; return String(cString: s) }
    }
}
