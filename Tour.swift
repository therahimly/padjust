import SwiftUI

/// The first minute. It asks for a finger on the real trackpad and waits until one is there. Then a light shows
/// one edge after another; whoever follows it finds out what the edge does, and the edge comes to stay.
final class Tour: ObservableObject {
    static let shared = Tour()
    enum Step: Equatable { case touch, edge(Role), tap, pull, end }

    @Published private(set) var on = false
    @Published private(set) var step: Step?         // nothing while a find is being enjoyed
    @Published private(set) var help = false        // the second line
    @Published private(set) var near = false        // the picture of the computer has come close
    @Published private(set) var flash: Role?        // stays in the middle a little after the finger has gone
    @Published private(set) var found: [Role: Double] = [:]
    @Published private var night = false         // the moon has been out
    @Published private var day = false           // and the sun again after it
    @Published private var taps = 0
    private var learning = false, learned = false        // only the one thing that was just turned on
    private var touched = false, waiting = false, shownAt = 0.0, next: DispatchWorkItem?, hint: DispatchWorkItem?
    private let defaults = UserDefaults.standard

    var due: Bool { !defaults.bool(forKey: "toured") }
    /// How much of an edge is there already, 0...1.
    func share(_ r: Role) -> Double { on ? found[r] ?? 0 : 1 }
    func has(_ r: Role) -> Bool { share(r) >= 1 }
    private func done(_ r: Role) -> Bool { has(r) && (r != .brightness || day) }

    /// The name is being written, and is left standing for a moment.
    var opening: Bool { on && step == nil && !touched && found.isEmpty }

    func start() {
        defaults.set(true, forKey: "enabled")
        learning = false; found = [:]; taps = 0; night = false; day = false; touched = false; help = false; flash = nil; step = nil; on = true
        go(after: 2.8)              // the name is written first
    }

    /// How to quit an app from the row, asked for by turning it on.
    func learn() {
        for k in ["enabled", "top"] { defaults.set(true, forKey: k) }
        next?.cancel(); hint?.cancel()
        found = [.volume: 1, .brightness: 1, .keyboard: 1, .apps: 1]; day = true; touched = true
        learning = true; learned = false; help = false; flash = nil; near = false; step = nil; on = true
        Room.shared.settings = false
        go(after: 0.5)
    }
    /// An icon has fallen to dust.
    func fell() {
        guard on, step == .pull, !learned else { return }
        learned = true; help = false
        tick()
        next?.cancel(); hint?.cancel()
        let over = DispatchWorkItem { self.finish() }
        next = over
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: over)
    }

    func finish() {
        pause()
        defaults.set(true, forKey: "toured")
    }

    /// Closing the window half way: it begins anew the next time.
    func pause() {
        next?.cancel(); hint?.cancel()
        // Left after the first double tap: the sound does not stay off.
        if on, step == .tap, taps == 1 { Later.ask({ if Volume.heard == 0 { _ = Volume.toggleMute() } }) { Stage.shared.poll() } }
        on = false; waiting = false; step = nil; flash = nil; help = false; near = false
        Matter.shared.wake()
    }

    // MARK: What was done

    /// A finger is on the trackpad.
    func felt() {
        guard on, step == .touch, !touched else { return }
        touched = true
        tick()
        go(after: max(1.0, shownAt + 2.2 - CACurrentMediaTime()))              // even the shortest touch counts; long enough to see oneself in the picture
    }
    /// The next finger is already there: it does not have to wait for the last one's applause.
    func began(_ r: Role) {
        guard on, waiting, !done(r) else { return }
        next?.cancel(); advance()
    }

    func moved(_ r: Role, _ by: Float) {
        guard on, step != .end, !done(r) else { return }
        if step != .touch { touched = true }
        let had = has(r)
        if !had { found[r] = min(1, (found[r] ?? 0) + Double(abs(by)) / (r == .apps ? 0.09 : 0.24)) }
        if r == .brightness {
            if let v = Stage.shared.level[r] {
                if v < 0.4 { night = true }
                if night, v >= 0.5 { day = true }
            } else if has(r) { day = true }         // a display that cannot be dimmed has no moon to show
        }
        if !had && has(r) || done(r) { cheer() }
    }

    func released(_ r: Role) {
        guard on, step != .end else { return }
        guard done(r) else { return ask(after: 2) }
        guard step == nil || step == .touch || step == .edge(r) else { return }
        flash = r; touched = true; waiting = true
        go(after: 1.0)
    }

    func tapped() {
        guard on, step == .tap else { return }
        taps += 1
        flash = .volume
        // Over when it can be heard again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [self] in
            // Asked now, not remembered: what the window shows may still be from before the tap.
            Later.ask({ Volume.heard }) { [self] v in
                guard on, step == .tap else { return }
                Stage.shared.set(.volume, v)
                if v == nil || v! > 0.001 { cheer(); waiting = true; go(after: 1.0) } else { flash = .volume }
            }
        }
    }

    private func cheer() { Matter.shared.ring(at: CGPoint(x: Field.size.width / 2, y: 286), force: 1.2); tick() }
    private func tick() {
        if defaults.bool(forKey: "haptics") { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    // MARK: What comes next

    private var following: Step {
        if learning { return .pull }
        if !touched && Status.shared.trackpadFound { return .touch }
        let there: [Role] = [.volume, .brightness] + (defaults.bool(forKey: "bottom") ? [.keyboard] : []) + (defaults.bool(forKey: "top") ? [.apps] : [])
        if let r = there.first(where: { !done($0) }) { return .edge(r) }
        return step != .end && taps == 0 && defaults.bool(forKey: "tapMute") && Status.shared.trackpadFound ? .tap : .end
    }

    private func go(after t: Double) {
        next?.cancel(); hint?.cancel()
        let w = DispatchWorkItem { [self] in advance() }
        next = w
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
    }
    private func advance() {
            guard on else { return }
            waiting = false
            flash = nil; help = false; near = false; step = following; shownAt = CACurrentMediaTime()
            if step == .touch { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [self] in if on, step == .touch { near = true; Field.shared.wake() } } }
            Field.shared.wake()
            ask(after: step == .touch ? 1.0 : step == .end ? 0.4 : 1.1)
            guard step == .end else { return }
            defaults.set(true, forKey: "toured")
            let over = DispatchWorkItem { self.finish() }
            next = over
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: over)
    }
    private func ask(after t: Double) {
        hint?.cancel()
        let h = DispatchWorkItem { [self] in if on { help = true; Field.shared.wake() } }
        hint = h
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: h)
    }

    // MARK: What it says

    /// Something to try with the light.
    private var dare: Text? { has(.brightness) && !day ? (night ? .sunAgain : .moon) : nil }

    var lines: (Text, Text?)? {
        switch step {
        case .touch: return (.trackpad, .trackpadWhy)
        case .edge(.brightness) where dare != nil: return (dare!, nil)
        case .edge(.keyboard): return (.goBottom, .howStart)
        case .edge(.apps): return (.goTop, .howStart)
        case .edge(let r): return ((r == .volume) != defaults.bool(forKey: "swapped") ? .goRight : .goLeft, .howStart)
        case .tap: return (taps == 0 ? .tapTwice : .tapAgain, nil)
        case .pull: return learned ? (.pullDone, nil) : (.goPull, .pullWhy)
        case .end: return (.finished, .finishedWhy)
        case nil: return nil
        }
    }

    /// Said below the level while the finger is still on the edge.
    func note(_ r: Role) -> Text? {
        guard on, has(r) else { return nil }
        if step == .pull { return r == .apps && !learned ? .nowPull : nil }
        if step == .tap, r != .volume { return nil }
        if step == .tap { return Stage.shared.level[.volume] ?? 0 > 0.001 ? nil : .tapAgain }
        switch r {
        case .volume: return .tipVolume
        case .brightness: return dare
        case .keyboard: return .tipKeys
        case .apps: return .tipApps
        }
    }

    // MARK: The light

    /// Where the finger that shows the way is, and how hard it presses.
    func light(_ t: Double) -> (at: CGPoint, press: Double, role: Role)? {
        guard on, let step else { return nil }
        let s = 0.5 - 0.5 * cos(t * 1.9), swapped = defaults.bool(forKey: "swapped"), w = Field.size.width
        func side(_ r: Role) -> CGFloat { (r == .volume) != swapped ? w - 26 : 26 }
        switch step {
        case .edge(.keyboard): return (CGPoint(x: 210 + 500 * s, y: 610), 1, .keyboard)
        case .edge(.apps): return (CGPoint(x: 210 + 500 * s, y: 30), 1, .apps)
        case .edge(let r): return (CGPoint(x: side(r), y: 520 - 380 * s), 1, r)
        case .tap:
            let k = knock(t), hit = max(exp(-pow((k - 0.10) / 0.06, 2)), exp(-pow((k - 0.36) / 0.06, 2)))
            return (CGPoint(x: side(.volume), y: 330), hit, .volume)
        case .pull:
            // Along the row, a halt, and straight down.
            func ease(_ x: Double) -> Double { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }
            let k = t.truncatingRemainder(dividingBy: 3.4)
            return learned ? nil : (CGPoint(x: 330 + 170 * ease(k / 1.0), y: 30 + 330 * ease((k - 1.35) / 0.85)), ease(k / 0.2) * (1 - ease((k - 2.5) / 0.3)), .apps)
        case .touch, .end: return nil
        }
    }
    private func knock(_ t: Double) -> Double { t.truncatingRemainder(dividingBy: 2.2) }
    /// True in the moment the light knocks.
    func knocks(_ before: Double, _ now: Double) -> Bool {
        guard step == .tap else { return false }
        let a = knock(before), b = knock(now)
        return [0.10, 0.36].contains { a < $0 && b >= $0 }
    }
}
