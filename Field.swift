import SwiftUI

/// Rose gold on black, or on white. Keys are simply lit, and everything else is grey.
struct Tint {
    let dark: Bool
    var ink: Color { dark ? .white : Color(white: 0.12) }
    /// What stands on a rose gold ground.
    var onRose: Color { dark ? Color(red: 0.13, green: 0.05, blue: 0.03) : .white }
    func callAsFunction(_ r: Role?) -> Color { let c = rgb(r); return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)) }
    func rgb(_ r: Role?, ink: Bool = false) -> SIMD3<Float> {
        if ink { return dark ? [1, 1, 1] : [0.12, 0.12, 0.12] }
        switch r {
        case .keyboard: return dark ? [1, 1, 1] : [0.23, 0.23, 0.235]
        default: return dark ? [0.95, 0.67, 0.58] : [0.75, 0.43, 0.36]
        }
    }
}

/// The edges of the big trackpad: a sun that climbs, a sound that trembles, keys that light up.
/// It sleeps as soon as nothing moves. What happens between the edges is `Matter`.
final class Field: ObservableObject {
    static let shared = Field()
    static let size = CGSize(width: 920, height: 640)
    // One rule for the panels at the edges: as thick and as round, their ends half circles, and as far from everything around them as one another.
    static let gap = 22.0, thick = 64.0, round = thick / 2
    static let inset = gap + thick / 2, tall = CGRect(x: gap, y: 104, width: thick, height: 450)       // the left one; the right one is its mirror
    static let wide = CGRect(x: 152, y: size.height - gap - thick, width: 616, height: thick)
    // In them the symbol stands where the level begins and the number where it ends.
    static let foot = 493.0, long = 314.0                              // of the two sides
    static let row = CGRect(x: 218, y: wide.midY - 15, width: 484, height: 30)     // of the keys
    /// Counts the pictures. A clock of its own, that only runs while something moves.
    @Published private(set) var frame = 0
    private var clock: Timer?
    var awake: Bool { clock != nil }

    struct Spring {
        var value = 0.0, speed = 0.0
        mutating func step(_ to: Double, _ dt: Double, _ w: Double, _ z: Double) {
            speed += (w * w * (to - value) - 2 * z * w * speed) * dt
            value += speed * dt
        }
        func rests(_ to: Double) -> Bool { abs(value - to) < 0.002 && abs(speed) < 0.01 }
    }

    // What it is told
    var app = -1 { didSet { if app != oldValue { wake() } } }      // under the pointer
    var pointer: CGPoint? { didSet { if pointer != oldValue { wake() } } }
    var focus: Role? { didSet { if focus != oldValue { wake() } } }
    var swapped = false { didSet { if swapped != oldValue { wake() } } }
    var stretch: (Role, Double)? { didSet { wake() } }

    // What it makes of it
    private(set) var level: [Role: Spring] = [:], energy: [Role: Spring] = [:], pull: [Role: Spring] = [:]
    private(set) var time = 0.0
    private struct Blossom { var at: CGPoint, open = Spring(), turn = 0.0 }      // at: 0...1 of the trackpad, from its upper left
    private var blossoms: [Int32: Blossom] = [:]
    private var last = 0.0
    private var noon = Spring()      // 0 is the moon, 1 the sun; never left half way

    func wake() {
        Matter.shared.wake()
        guard clock == nil else { return }
        last = 0
        let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)       // also while something is dragged
        clock = t
    }
    private func tick() {
        let calm = step(CACurrentMediaTime())
        frame &+= 1
        if calm || !Stage.shared.visible { clock?.invalidate(); clock = nil }
    }
    static func place(_ t: Touch) -> CGPoint { CGPoint(x: Double(t.x) * size.width, y: Double(1 - t.y) * size.height) }

    /// Returns true when nothing moves any more.
    private func step(_ now: Double) -> Bool {
        let dt = last == 0 ? 1 / 120 : min(1 / 30, max(0, now - last))
        guard dt > 0 else { return false }
        last = now; time += dt
        let touches = Fingers.shared.touches, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var calm = true
        func move(_ s: inout [Role: Spring], _ r: Role, _ to: Double, _ w: Double, _ z: Double) {
            var v = s[r] ?? Spring(value: to)
            v.step(to, dt, w, still ? 1 : z)
            if v.rests(to) { v = Spring(value: to) } else { calm = false }
            s[r] = v
        }
        for r in [Role.volume, .brightness, .keyboard, .apps] {
            if r != .apps {
                // Right under the finger. Only what changes by itself takes its time.
                let to = Double(Stage.shared.level[r] ?? 0), was = level[r]?.value ?? to, now = was + (to - was) * (still ? 1 : 1 - exp(-dt * (focus == r ? 90 : 22)))
                if abs(to - now) < 0.0015 { level[r] = Spring(value: to) } else { level[r] = Spring(value: now); calm = false }
            }
            move(&energy, r, focus == r ? 1 : 0, 24, 0.95)
            move(&pull, r, stretch.map { $0.0 == r ? $0.1 : 0 } ?? 0, 24, 0.6)
        }
        let sun = Stage.shared.level[.brightness] ?? 0 >= 0.4 ? 1.0 : 0
        if still { noon = Spring(value: sun) } else { noon.step(sun, dt, 9, 0.9); if noon.rests(sun) { noon = Spring(value: sun) } else { calm = false } }
        for t in touches {
            let to = CGPoint(x: Double(t.x), y: Double(1 - t.y)), k = still ? 1 : 1 - exp(-dt * 95)
            var b = blossoms[t.id] ?? Blossom(at: to)
            let by = CGVector(dx: (to.x - b.at.x) * k, dy: (to.y - b.at.y) * k)
            b.at.x += by.dx; b.at.y += by.dy
            if still { b.open.value = 1 } else { b.open.step(1, dt, 24, 0.6); b.turn += dt * 0.45 + (by.dx + by.dy) * 5 }
            blossoms[t.id] = b
        }
        for (id, var b) in blossoms where !touches.contains(where: { $0.id == id }) {
            b.open.step(0, dt, 19, 1); b.turn += still ? 0 : dt * 0.45
            blossoms[id] = still || b.open.value < 0.02 ? nil : b
            calm = false
        }
        // The sound only trembles, and the sun only grows, while they are being changed.
        if !touches.isEmpty || focus == .volume || focus == .brightness || Tour.shared.light(0) != nil { calm = false }
        return calm
    }

    // MARK: Drawing

    /// One edge at a time, in the glass it belongs to; without one, the fingers.
    func draw(_ c: GraphicsContext, _ tint: Tint, _ edge: Role?) {
        switch edge {
        case .volume: wave(c, tint.ink, tint(.volume))
        case .brightness: sun(c, tint.ink, tint(.brightness))
        case .keyboard: drawKeys(c, tint.ink, tint(.keyboard))
        default:
            if Fingers.shared.touches.isEmpty, focus == nil, let (p, press, r) = Tour.shared.light(CACurrentMediaTime()) {
                petals(c, Self.inside(p), 0.45 + 0.55 * press, time * 0.45, r == .apps ? tint.ink : tint(r), tint.dark)
            }
            guard !Room.shared.settings else { return }
            let laptop = Tour.shared.on && Tour.shared.step == .touch
            if !laptop, Tour.shared.step != .end { daylight(c, tint); speaker(c, tint) }
            for b in blossoms.values {
                let p = CGPoint(x: b.at.x * Self.size.width, y: b.at.y * Self.size.height), there = laptop ? 1 : free(p)
                // On the rose gold of the computer the flower is a dark one.
                petals(c, laptop ? Matter.laptop(b.at) : Self.inside(p), b.open.value * there, b.turn, laptop ? Color(red: 0.50, green: 0.19, blue: 0.12) : tint(nil), tint.dark && !laptop)
            }
        }
    }

    /// The brightness in the middle: a crescent at night, whose shadow moves off as it grows light, and then a sun with the proportions of the system's own symbols: sun.min where it begins, sun.max at full.
    private func daylight(_ c: GraphicsContext, _ tint: Tint) {
        let here = energy[.brightness]?.value ?? 0, v = l(.brightness)
        guard here > 0.01 else { return }
        func ease(_ x: Double) -> Double { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }
        let day = min(1, max(0, noon.value)), size = 58.0
        let silver = tint.dark ? SIMD3(0.90, 0.89, 0.90) : SIMD3(0.62, 0.60, 0.61), gold = tint.dark ? SIMD3(1, 0.855, 0.80) : SIMD3(0.75, 0.43, 0.36), mix = silver + (gold - silver) * day
        c.drawLayer { c in
            c.opacity = min(1, max(0, here))
            c.translateBy(x: Self.size.width / 2, y: 286)
            c.scaleBy(x: 0.6 + 0.4 * here, y: 0.6 + 0.4 * here)
            let ray = Self.ray(min(1, max(0, (v - 0.4) / 0.6))), near = ray.near * size, far = ray.far * size, wide = ray.wide * size
            for i in 0..<8 where day > 0.01 {
                var ray = c
                ray.rotate(by: .degrees(Double(i) * 45))
                // They come out of the sun one just after the other.
                let out = ease((day - 0.25) * 2.2 - Double(i) * 0.09), from = near * (0.55 + 0.45 * out), long = wide + (far - near - wide) * out
                ray.fill(Path(roundedRect: CGRect(x: -wide / 2, y: -from - long, width: wide, height: long), cornerRadius: wide / 2), with: .color(Color(red: mix.x, green: mix.y, blue: mix.z).opacity(out)))
            }
            c.drawLayer { c in
                c.fill(Path(ellipseIn: CGRect(x: -size, y: -size, width: 2 * size, height: 2 * size)), with: .color(Color(red: mix.x, green: mix.y, blue: mix.z)))
                let off = 0.55 + 0.45 * min(1, v / 0.4) + 1.4 * ease(day * 1.4), at = CGPoint(x: 0.85 * off * size, y: -0.5 * off * size), wide = size * 0.95
                guard hypot(at.x, at.y) < size + wide else { return }
                c.blendMode = .destinationOut
                c.fill(Path(ellipseIn: CGRect(x: at.x - wide, y: at.y - wide, width: 2 * wide, height: 2 * wide)), with: .color(.black))
            }
        }
    }

    /// speaker.wave.3.fill itself, drawn by the system with none, one, two and all of its waves lit.
    private static let speakers: [Image] = [0, 0.3, 0.6, 1].compactMap {
        let i = NSImage(systemSymbolName: "speaker.wave.3.fill", variableValue: $0, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 184, weight: .regular))
        i?.isTemplate = true
        return i.map(Image.init(nsImage:))
    }

    /// The volume in the middle: the system's speaker, whose waves light up one after another.
    private func speaker(_ c: GraphicsContext, _ tint: Tint) {
        let here = energy[.volume]?.value ?? 0, all = Self.speakers
        guard here > 0.01, all.count == 4 else { return }
        let at = l(.volume) * 3, low = min(2, Int(at)), part = at - Double(low), next = part * part * (3 - 2 * part)
        c.drawLayer { c in
            c.opacity = min(1, max(0, here))
            c.translateBy(x: Self.size.width / 2, y: 286)
            c.scaleBy(x: 0.6 + 0.4 * here, y: 0.6 + 0.4 * here)
            // One picture turns into the next; added up, what both of them show stays as it is.
            c.drawLayer { c in
                c.blendMode = .plusLighter
                for (i, much) in [(low, 1 - next), (low + 1, next)] where much > 0.001 {
                    c.opacity = much
                    c.draw(all[i], at: .zero)
                }
                c.opacity = 1; c.blendMode = .sourceIn
                c.fill(Path(CGRect(x: -220, y: -160, width: 440, height: 320)), with: .color(tint.dark ? Color(red: 1, green: 0.855, blue: 0.80) : Color(red: 0.75, green: 0.43, blue: 0.36)))
            }
        }
    }

    /// The flower belongs to the open middle: it closes before it comes to the glass, and while an edge is in use.
    private func free(_ p: CGPoint) -> Double {
        let used = [Role.volume, .brightness, .keyboard, .apps].map(e).max() ?? 0
        guard !Tour.shared.on else { return 1 - min(1, used) }
        let far = min(p.x - Self.tall.maxX, Self.size.width - Self.tall.maxX - p.x, p.y - 90, Self.wide.minY - p.y)       // from the glass around it
        return min(1, max(0, (far - 8) / 30)) * (1 - min(1, used))
    }

    /// So far from the rim of the window that the whole flower can be seen.
    private static func inside(_ p: CGPoint) -> CGPoint { CGPoint(x: min(size.width - 24, max(24, p.x)), y: min(size.height - 24, max(24, p.y))) }

    /// The mark of a finger: six clear petals that open around it. Where they lie over each other they grow brighter, or deeper on a light ground.
    private func petals(_ c: GraphicsContext, _ at: CGPoint, _ open: Double, _ turn: Double, _ color: Color, _ glows: Bool, _ scale: Double = 0.44) {
        guard open > 0.01 else { return }
        c.drawLayer { c in
            c.translateBy(x: at.x, y: at.y)
            c.rotate(by: .radians(turn - (1 - open) * 1.1))         // it turns while it opens
            c.scaleBy(x: scale, y: scale)
            if glows { c.blendMode = .plusLighter }
            let long = 20 + 16 * open, out = (19 + 2.2 * (1 + sin(time * 1.8))) * open
            for _ in 0..<6 {
                c.rotate(by: .degrees(60))
                c.fill(Path(roundedRect: CGRect(x: -10, y: -out - long / 2, width: 20, height: long), cornerRadius: 10, style: .continuous), with: .color(color.opacity((glows ? 0.62 : 0.46) * min(1, open))))
            }
        }
    }

    private func e(_ r: Role) -> Double { min(1.1, max(0, energy[r]?.value ?? 0)) }
    private func l(_ r: Role) -> Double { min(1, max(0, level[r]?.value ?? 0)) }

    private func x(_ r: Role) -> Double { Self.inset }          // the glass goes to its side, not the drawing
    private func reach(_ r: Role) -> Double { Self.long + abs(pull[r]?.value ?? 0) }
    private func foot(_ r: Role) -> Double { Self.foot + max(0, -(pull[r]?.value ?? 0)) }

    /// Where along an edge the finger or pointer is, 0...1.
    private func hand(_ r: Role) -> Double? {
        guard e(r) > 0.02 else { return nil }
        let p = Fingers.shared.touches.first.map(Self.place) ?? pointer
        return p.map { r == .keyboard ? ($0.x - Self.row.minX) / Self.row.width : (foot(r) - $0.y) / reach(r) }
    }

    /// A sound wave: lit up to the level, and swelling under the finger.
    private func wave(_ c: GraphicsContext, _ ink: Color, _ color: Color) {
        let n = 47, r = Role.volume, side = x(r), at = hand(r), long = reach(r), foot = foot(r)
        for i in 0..<n {
            let q = Double(i) / Double(n - 1), lit = min(1, max(0, l(r) * Double(n) - Double(i)))
            var w = 18 + 8 * sin(Double(i) * 0.9) * sin(Double(i) * 0.37)
            if let at { w += 18 * e(r) * exp(-pow((q - at) / 0.13, 2)) }
            w += e(r) * lit * 6 * sin(time * 7 + Double(i) * 0.8)
            w = max(6, w)
            let mid = side
            c.fill(Path(roundedRect: CGRect(x: mid - w / 2, y: foot - q * long - 1.75, width: w, height: 3.5), cornerRadius: 1.75), with: .color(ink.opacity(0.17 * (1 - lit))))
            if lit > 0 { c.fill(Path(roundedRect: CGRect(x: mid - w / 2, y: foot - q * long - 1.75, width: w, height: 3.5), cornerRadius: 1.75), with: .color(color.opacity(lit))) }
        }
        symbol(c, l(r) < 0.005 ? "speaker.slash.fill" : "speaker.fill", CGPoint(x: side, y: foot + 29), ink)
    }

    /// It climbs its edge, and its rays grow with the light.
    private func sun(_ c: GraphicsContext, _ ink: Color, _ color: Color) {
        let r = Role.brightness, v = l(r), long = reach(r), foot = foot(r), at = CGPoint(x: x(r), y: foot - v * long), up = e(r)
        func rail(_ from: Double, _ to: Double, _ fill: Color) {
            guard to - from > 1 else { return }
            c.fill(Path(roundedRect: CGRect(x: at.x - 1.75, y: from, width: 3.5, height: to - from), cornerRadius: 1.75), with: .color(fill))
        }
        let disc = 10.7 + 1.3 * up, room = Self.ray(v).far * disc + 6
        rail(foot - long, at.y - room, ink.opacity(0.17))
        rail(at.y + room, foot, color)
        symbol(c, "sun.min.fill", CGPoint(x: at.x, y: foot + 29), ink.opacity(min(1, max(0, (v * long - 4) / 16))))      // the sun itself sits there at the bottom
        var c = c
        c.translateBy(x: at.x, y: at.y)
        c.fill(Path(ellipseIn: CGRect(x: -disc, y: -disc, width: disc * 2, height: disc * 2)), with: .color(color))
        let (near, far, wide) = Self.ray(v)
        for _ in 0..<8 {
            c.fill(Path(roundedRect: CGRect(x: -wide / 2 * disc, y: -far * disc, width: wide * disc, height: (far - near) * disc), cornerRadius: wide / 2 * disc), with: .color(color))
            c.rotate(by: .degrees(45))
        }
    }

    /// Where a ray begins and ends and how wide it is, in radii of the disc: measured from sun.min.fill (0) and sun.max.fill (1).
    private static func ray(_ full: Double) -> (near: Double, far: Double, wide: Double) { (1.54 - 0.17 * full, 1.945 + 0.185 * full, 0.40 - 0.06 * full) }

    /// Keys that light up one after another and give way under the finger.
    private func drawKeys(_ c: GraphicsContext, _ ink: Color, _ color: Color) {
        let r = Role.keyboard, n = 14, tug = pull[r]?.value ?? 0, w = (Self.row.width + abs(tug)) / Double(n), left = Self.row.minX + min(0, tug), at = hand(r)
        for i in 0..<n {
            let lit = min(1, max(0, l(r) * Double(n) - Double(i)))
            var press = 0.0
            if let at { let far = (at * Double(n) - Double(i) - 0.5) / 1.1; press = exp(-far * far) * e(r) }
            let s = 1 - 0.12 * press, kw = (w - 6) * s, kh = Self.row.height * s
            let key = Path(roundedRect: CGRect(x: left + (Double(i) + 0.5) * w - kw / 2, y: Self.row.midY + 2.5 * press - kh / 2, width: kw, height: kh), cornerRadius: 7.5, style: .continuous)
            c.fill(key, with: .color(ink.opacity(0.11 * (1 - lit))))
            if lit > 0 { c.fill(key, with: .color(color.opacity(lit))) }
        }
        symbol(c, "light.max", CGPoint(x: Self.wide.minX + 36, y: Self.row.midY - 1), ink)
    }

    private func symbol(_ c: GraphicsContext, _ name: String, _ at: CGPoint, _ ink: Color) {
        c.draw(SwiftUI.Text(Image(systemName: name)).font(.system(size: 15, weight: .medium)).foregroundColor(ink.opacity(0.6)), at: at)
    }
}

/// Draws an edge, as often as the screen allows while it moves and not at all while it rests.
struct FieldView: View {
    let edge: Role?
    var part = CGRect(origin: .zero, size: Field.size)       // of the window
    @ObservedObject private var field = Field.shared
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let _ = field.frame
        Canvas { c, _ in
            c.translateBy(x: -part.minX, y: -part.minY)
            field.draw(c, Tint(dark: scheme == .dark), edge)
        }
        .frame(width: part.width, height: part.height)
        .allowsHitTesting(false).accessibilityHidden(true)
        .onAppear { field.wake() }
    }
}
