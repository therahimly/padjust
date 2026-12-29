import Foundation

struct Touch { let id: Int32; let x: Float; let y: Float; var major: Float = 0 }   // 0...1, (0,0) = bottom left; major axis in mm
enum Edge { case left, right, top, bottom
    var isSide: Bool { self == .left || self == .right } }

/// How much proof of intent a slide needs before it changes anything.
enum Protection: Int {
    case light, normal, strong, fnKey
    var travel: Float { self == .light || self == .fnKey ? 0.03 : 0.06 }   // distance along the edge before it starts
    var dwell: Double { self == .strong ? 0.18 : 0 }                       // rest on the edge first
}

/// Recognises one-finger slides along an edge, and taps on it.
/// Distances are in trackpad heights; the pad is about 1.6 times wider than tall.
final class EdgeGesture {
    /// Slides report the change along the edge (0...1).
    /// `pulled` is how far the finger has left the top edge downwards: 0 is back in the row, 1 far enough.
    enum Event: Equatable { case began(Edge), moved(Edge, Float), pulled(Float), ended, doubleTap(Edge) }
    private enum State { case idle, rejected, pending(Edge, Touch, Double, armed: Bool), active(Edge, Touch) }

    var edgeWidth: Float = 0.04               // share of the width, as in the menu
    var protection = Protection.normal
    /// In the app's own window nothing can go wrong by accident, so there it answers almost at once.
    var eager = false
    var pullEnabled = false, pulling = false
    var topEnabled = false, bottomEnabled = false
    private let palm: Float = 15              // wider contacts are a palm, not a fingertip
    private let thumb: Float = 25             // the bottom edge is used with a flat thumb
    private let tapTime = 0.3
    private let aspect: Float = 1.6
    private let corner: Float = 0.10          // top and bottom leave the corners to the sides
    /// A thumb's centre sits further in, so the bottom strip is taller.
    private func strip(_ e: Edge) -> Float { edgeWidth * aspect * (e == .bottom ? 1.6 : 1) }
    private var state = State.idle
    private var tap: (edge: Edge, down: Touch, at: Double)?       // current touch, while it can still be a tap
    private var lastTap: (edge: Edge, at: Double)?

    var isActive: Bool { if case .active = state { return true }; return false }
    var isTracking: Bool {
        switch state { case .pending, .active: return true; default: return false }
    }

    func cancel() -> Event? {
        defer { state = .rejected; tap = nil; lastTap = nil }
        return isActive ? .ended : nil
    }

    private func place(_ t: Touch, _ e: Edge) -> Float { e.isSide ? t.y : t.x }
    private func along(_ t: Touch, _ e: Edge) -> Float { e.isSide ? t.y : t.x * aspect }
    private func depth(_ t: Touch, _ e: Edge) -> Float {
        switch e { case .left: return t.x * aspect; case .right: return (1 - t.x) * aspect; case .top: return 1 - t.y; case .bottom: return t.y }
    }
    private func edge(at t: Touch) -> Edge? {
        if depth(t, .left) <= strip(.left) { return .left }
        if depth(t, .right) <= strip(.right) { return .right }
        guard t.x > corner && t.x < 1 - corner else { return nil }
        if topEnabled && depth(t, .top) <= strip(.top) { return .top }
        if bottomEnabled && depth(t, .bottom) <= strip(.bottom) { return .bottom }
        return nil
    }
    /// Thumbs rest on the bottom edge, so it asks for a longer slide.
    private func travel(_ e: Edge) -> Float { eager && protection != .strong ? 0.015 : e == .bottom ? max(0.1, protection.travel) : protection.travel }

    private func finishTap(_ time: Double) -> Event? {
        guard let t = tap, t.edge.isSide, time - t.at <= tapTime else { return nil }
        if let last = lastTap, last.edge == t.edge, t.at - last.at < 0.3 {
            lastTap = nil
            return .doubleTap(t.edge)
        }
        lastTap = (t.edge, time)
        return nil
    }

    func update(_ touches: [Touch], time: Double) -> Event? {
        if touches.isEmpty {
            defer { state = .idle; tap = nil }
            return isActive ? .ended : finishTap(time)
        }
        guard touches.count == 1, let t = touches.first else { return cancel() }
        switch state {
        case .pending(.bottom, _, _, _), .active(.bottom, _): if t.major >= thumb { return cancel() }
        case .idle where bottomEnabled && edge(at: t) == .bottom: if t.major >= thumb { return cancel() }
        default: if t.major >= palm { return cancel() }
        }
        if let d = tap, time - d.at > tapTime || abs(t.x - d.down.x) * aspect > 0.025 || abs(t.y - d.down.y) > 0.025 { tap = nil; lastTap = nil }

        switch state {
        case .rejected:
            return nil
        case .idle:
            guard let e = edge(at: t) else { state = .rejected; lastTap = nil; return nil }
            state = .pending(e, t, time, armed: protection.dwell == 0)
            tap = (e, t, time)
            return nil
        case .pending(let e, let start, let since, let armed):
            guard t.id == start.id else { return cancel() }
            let go = abs(along(t, e) - along(start, e)), stray = abs(depth(t, e) - depth(start, e))
            if !armed {
                if go > 0.02 || stray > 0.02 { state = .rejected }     // moved off before resting
                else if time - since >= protection.dwell { state = .pending(e, t, time, armed: true) }
                return nil
            }
            // Must stay on the strip and go straight along it.
            if depth(t, e) > strip(e) + 0.032 || stray > max(go * 0.5, e.isSide ? 0.02 : 0.045) { state = .rejected; return nil }
            if go >= travel(e) { state = .active(e, t); pulling = false; return .began(e) }
            return nil
        case .active(.top, let last) where pullEnabled:
            guard t.id == last.id else { return cancel() }
            state = .active(.top, t)
            let p = (depth(t, .top) - strip(.top) - 0.07) / 0.28
            if p > 0 { pulling = true; return .pulled(p) }
            if pulling { pulling = false; return .pulled(0) }
            // On the way down the choice stays as it is.
            if last.y - t.y > abs(t.x - last.x) * aspect { return nil }
            return .moved(.top, t.x - last.x)
        case .active(let e, let last):
            guard t.id == last.id, depth(t, e) < strip(e) + 0.19 else { return cancel() }
            state = .active(e, t)
            return .moved(e, place(t, e) - place(last, e))
        }
    }
}

/// Turns a slide into a choice from a row. Every item is within reach of one slide.
struct Picker {
    let count: Int
    private(set) var chosen = 0
    private let step: Float               // share of the trackpad's width per item
    private var rest: Float = 0, before = 0, changed = -1.0, started = false, last = -1.0
    private var recent: [(dx: Float, at: Double)] = []

    /// `x` is where the finger starts: with little room to its right, the steps get shorter.
    init(count: Int, from x: Float = 0.3) {
        self.count = count
        step = min(0.055, max(0.022, (0.95 - x) / Float(max(count - 1, 1))))
    }

    /// Returns true when the choice changed. The ends stop it instead of jumping to the other side.
    mutating func move(_ dx: Float, time: Double) -> Bool {
        let speed = last < 0 ? 0 : abs(dx) / Float(max(time - last, 0.004))      // widths a second
        last = time
        recent = recent.filter { time - $0.at < 0.07 } + [(dx, time)]
        rest += dx * min(1.8, max(1, 0.6 + speed * 0.8))                        // slow is exact, fast goes further
        if (chosen == 0 && rest < 0) || (chosen >= count - 1 && rest > 0) { rest = 0 }     // nothing to wind up at the ends
        let need = started ? step : step * 0.5                                  // the first step answers at once
        guard abs(rest) >= need else { return false }
        let n = started ? Int(rest / step) : (rest > 0 ? 1 : -1) * max(1, Int(abs(rest) / step))
        let to = min(max(chosen + n, 0), max(count - 1, 0))
        if to != chosen + n { rest = 0 } else if started { rest -= Float(n) * step } else { rest = 0 }
        guard to != chosen else { return false }
        started = true
        if time - changed > 0.07 { before = chosen }
        chosen = to
        changed = time
        return true
    }

    /// Goes on from here, after the finger has been elsewhere.
    mutating func stay(_ i: Int) { chosen = i; before = i; rest = 0; recent = [] }

    /// A finger rolls a little as it lifts; a change from such a tiny move was not meant. A quick flick was.
    func final(at time: Double) -> Int {
        let travel = abs(recent.filter { time - $0.at < 0.07 }.reduce(0) { $0 + $1.dx })
        return time - changed < 0.07 && travel < 0.015 ? before : chosen
    }
}
