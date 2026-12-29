import SwiftUI
import MetalKit

/// What the trackpad is made of: thousands of grains that take the shape of whatever is touched.
/// Simulated here, drawn by Metal, asleep as soon as nobody plays with it.
final class Matter: NSObject, ObservableObject, MTKViewDelegate {
    static let shared = Matter()
    typealias V = SIMD3<Float>
    enum Form: Equatable { case word, sheet, ball, sun, sound, keys, icon(pid_t), heap, map, laptop }

    @Published private(set) var arrived = false     // the opening is over
    @Published private(set) var turnUp = 0           // counts the openings
    @Published private(set) var body = 0             // counts the Metal views; a new one comes when the old one has died
    var enabled = true { didSet { if enabled != oldValue { wake() } } }
    var lean = CGPoint.zero { didSet { if lean != oldValue { wake() } } }
    var dark = true { didSet { if dark != oldValue { wake() } } }
    /// Held by the pointer, in the trackpad's own points.
    var grab: CGPoint? { didSet { if grab != oldValue { wake() } } }

    private static let nx = 104, ny = 68, n = nx * ny, sheet = SIMD2<Float>(980, 690), big: Float = 1.34, up: Float = -34
    private struct Grain { var place: SIMD4<Float>, color: SIMD4<Float> }       // x, y, size, 0
    private struct Wave { let at: SIMD2<Float>, force: Float; var age: Float = 0 }

    private var pos = [V](), vel = [V](repeating: .zero, count: n), color = [SIMD4<Float>](repeating: .zero, count: n), size = [Float](repeating: 0, count: n)
    private var heat = [Float](repeating: 0, count: n)
    private let chance: [Float], globe: [V], plate: [SIMD2<Float>], keysAt: [(SIMD2<Float>, Int)]
    private let hull: [(SIMD2<Float>, Float)]
    private var glows: [pid_t: V] = [:]
    private var form = Form.word, changed: Float = 0, time: Float = 0, last = 0.0, opened: Float = 0, quiet: Float = 0, life: Float = 0
    private var nearAt: Float = 0, onPad = false
    private var dustAt: Float = -9        // when an icon fell to dust
    private var landed = true        // false while the grains fade, before they appear at their new places
    private var waves: [Wave] = [], down: Set<Int32> = [], level: [Role: Float] = [:], tilt = SIMD2<Float>.zero, tiltSpeed = SIMD2<Float>.zero
    private var swing: Float = 5, held = SIMD2<Float>.zero, roll = SIMD2<Float>.zero

    private weak var view: MTKView?
    private var queue: MTLCommandQueue?, pipe: MTLRenderPipelineState?, buffers: [MTLBuffer] = [], turn = 0
    private let free = DispatchSemaphore(value: 3)
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override init() {
        let n = Self.n
        chance = (0..<n).map { _ in .random(in: 0...1) }
        func ball(_ n: Int) -> [V] { (0..<n).map { i in
            let y = 1 - 2 * (Float(i) + 0.5) / Float(n), r = (1 - y * y).squareRoot(), a = Float(i) * 2.3999632
            return V(cos(a) * r, y, sin(a) * r)
        } }
        globe = ball(n)
        plate = (0..<n).map { i in
            [(Float(i % Self.nx) / Float(Self.nx - 1) - 0.5) * Self.sheet.x, (Float(i / Self.nx) / Float(Self.ny - 1) - 0.5) * Self.sheet.y]
        }
        // Five rows of fourteen keys, an outline and a face each.
        keysAt = (0..<n).map { i in
            let key = i % 70, k = i / 70, col = key % 14, row = key / 14
            let at = SIMD2<Float>((Float(col) - 6.5) * 27, (Float(row) - 2) * 27)
            if k < 38 {
                let a = Float(k) / 38 * 2 * .pi, c = cos(a), s = sin(a), q = pow(pow(abs(c), 5) + pow(abs(s), 5), -0.2)
                return (at + SIMD2(c, s) * q * 11.5, col)
            }
            let f = k - 38
            return (at + SIMD2(Float(f % 8) - 3.5, Float(f / 8 % 8) - 3.5) * 2.35, col)
        }
        hull = Self.computer(plate)
        super.init()
        scatter()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.stale = true }
    }

    // MARK: Told from outside

    /// The opening: the name writes itself, then the trackpad comes out of the dark.
    func arrive() {
        // The clock begins anew: after days of counting, a Float has no room left for the hundredths.
        turnUp += 1; time = 0; opened = 0; nearAt = 0; dustAt = -9; form = .word; changed = 0; waves = []; grab = nil
        if still { arrived = true } else { arrived = false; scatter() }
        byHand?.invalidate(); byHand = nil
        wake()
        // The controls come even if not a single picture could be drawn.
        let turn = turnUp
        DispatchQueue.main.async { [self] in DispatchQueue.main.asyncAfter(deadline: .now() + Lettering.takes + 0.6) { [self] in if turn == turnUp { open() } } }
    }
    private func open() {
        guard !arrived else { return }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { arrived = true }
        wake()
    }
    func wake() {
        quiet = 0
        guard asleep, Stage.shared.visible else { return }
        asleep = false; last = 0
        if stale { renew() }
        view?.isPaused = byHand != nil
        guard guardian == nil else { return }
        seen = drawn; missed = 0
        let t = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(t, forMode: .common)
        guardian = t
    }

    // MARK: Kept alive

    // The clock inside the Metal view can stop for good, after the display slept for instance, and says nothing about it.
    private var asleep = true, stale = false, drawn = 0, seen = 0, missed = 0, guardian: Timer?, byHand: Timer?
    /// Also told when the window goes: the view's clock stops with it and never starts again, so the window comes back with a new view.
    func sleep() { asleep = true; view?.isPaused = true; if let w = view?.window, !w.isVisible { stale = true } }
    func gone() { sleep(); stale = true }
    private func look() {
        if asleep { guardian?.invalidate(); guardian = nil; return }
        guard Stage.shared.visible, let view, view.window?.occlusionState.contains(.visible) == true, drawn == seen else { seen = drawn; missed = 0; return }
        missed += 1
        if missed == 3 { NSLog("Padjust: no pictures, a new view"); renew() }
        if missed >= 6, byHand == nil {
            NSLog("Padjust: still no pictures, drawn by a timer")
            view.isPaused = true
            let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in if let self, !self.asleep { self.view?.draw() } }
            RunLoop.main.add(t, forMode: .common)
            byHand = t
        }
    }
    private func renew() { stale = false; if let view { view.isPaused = true; view.delegate = nil; self.view = nil; body += 1 } }
    /// The icon in the middle becomes the grains it was made of, and they find their way back into the surface.
    func crumble(_ icon: NSImage) {
        let n = 84, side: Float = 226, at = SIMD2<Float>(0, Self.up + 46)
        guard !still, let c = Crisp.draw(icon, n), let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return }
        dustAt = time
        for i in 0..<n * n {
            let x = i % n, y = i / n, k = y * c.bytesPerRow + x * 4, a = Float(d[k + 3]) / 255
            guard a > 0.05 else { color[i].w = 0; continue }
            pos[i] = V(at.x + ((Float(x) + 0.5) / Float(n) - 0.5) * side, at.y + ((Float(y) + 0.5) / Float(n) - 0.5) * side, 20)
            vel[i] = V((chance[i] - 0.5) * 160, 60 + 260 * chance[(i * 7) % Self.n], 0)
            color[i] = SIMD4(Float(d[k]) / 255 / a, Float(d[k + 1]) / 255 / a, Float(d[k + 2]) / 255 / a, a); size[i] = 1.55
        }
        wake()
    }
    func ring(at p: CGPoint, force: Double = 1) { waves.append(Wave(at: Self.local(p), force: Float(force))); wake() }

    private static func local(_ p: CGPoint) -> SIMD2<Float> { [Float(p.x - Field.size.width / 2), Float(p.y - Field.size.height / 2)] }

    private func scatter() {
        pos = plate.map { V($0.x, $0.y, -150) }
        for i in vel.indices { vel[i] = .zero; color[i] = .zero; size[i] = 1 }
    }

    // MARK: Moulds

    /// The picture of the computer in the window, and the trackpad in it.
    static let mac = CGRect(x: 110, y: -170, width: 700, height: 646.7)      // most of its screen lies above the window
    private static let pad = CGRect(x: 341.1, y: 306.5, width: 236.4, height: 157.5)
    static func laptop(_ at: CGPoint) -> CGPoint { CGPoint(x: pad.minX + at.x * pad.width, y: pad.minY + at.y * pad.height) }

    /// How far a grain lies beside the computer. The lid grows narrower towards the hinge.
    private static func beside(_ g: SIMD2<Float>) -> Float { max(abs(g.x) - 299 - 50 * min(1, max(0, (-261 - g.y) / 229)), g.y - 156) }

    /// The grains that lie under the picture of the computer gather on its trackpad (0) or hide (1); the others stay where they are (2).
    private static func computer(_ plate: [SIMD2<Float>]) -> [(SIMD2<Float>, Float)] {
        let across = 58, down = 39, mid = local(CGPoint(x: pad.midX, y: pad.midY)), room = SIMD2(Float(pad.width) - 16, Float(pad.height) - 16)
        var k = 0
        return plate.map { g in
            guard beside(g) < -4 else { return (g, 2) }
            guard k < across * down else { return (g, 1) }
            defer { k += 1 }
            return (mid + (SIMD2(Float(k % across) / Float(across - 1), Float(k / across) / Float(down - 1)) - 0.5) * room, 0)
        }
    }

    /// The colour an app's icon throws on the grains around it: that of its most colourful parts.
    private func glow(_ id: pid_t) -> V? {
        if let have = glows[id] { return have }
        guard let app = Stage.shared.apps.first(where: { $0.id == id }), let c = Crisp.draw(app.icon, 32), let d = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var sum = V.zero, all: Float = 0
        for y in 0..<32 {
            for x in 0..<32 {
                let at = y * c.bytesPerRow + x * 4, q = V(Float(d[at]), Float(d[at + 1]), Float(d[at + 2])) / 255, k = pow(q.max() - q.min(), 2)
                sum += q * k; all += k
            }
        }
        if glows.count > 40 { glows = [:] }
        glows[id] = all > 12 ? sum / all : nil      // a grey icon has none
        return glows[id]
    }

    private func wanted() -> Form {
        if !arrived || Tour.shared.opening { return .word }
        if Room.shared.settings { return .map }
        if Tour.shared.step == .end { return .word }
        if Tour.shared.step == .touch { return .laptop }
        if !enabled { return .heap }
        switch Field.shared.focus {
        case .brightness: return .sun
        case .volume: return .sound
        case .keyboard: return .keys
        case .apps:
            let s = Stage.shared, i = s.active == .apps ? s.picked : Field.shared.app
            if s.apps.indices.contains(i) { return .icon(s.apps[i].id) }
            return .sheet
        case nil: return grab == nil ? .sheet : .ball
        }
    }

    // MARK: One moment

    private func step(_ dt: Float) {
        let still = self.still
        time += dt
        if !arrived && time - opened > Float(Lettering.takes) + 0.3 {
            DispatchQueue.main.async { [self, turn = turnUp] in if turn == turnUp { open() } }
        }
        let to = wanted()
        if to != form { morph(from: form, to: to) }
        for r in [Role.volume, .brightness, .keyboard] {
            let want = Stage.shared.level[r] ?? 0
            level[r] = (level[r] ?? want) + (want - (level[r] ?? want)) * (1 - exp(-dt * 45))
        }
        let goal = still ? .zero : SIMD2<Float>(Float(lean.x), Float(lean.y))
        tiltSpeed += (158 * (goal - tilt) - 18.8 * tiltSpeed) * dt
        tilt += tiltSpeed * dt
        for i in waves.indices { waves[i].age += dt }
        if !Tour.shared.near { nearAt = time }
        waves.removeAll { $0.age > 1.3 }
        if still { waves = [] }

        let touches = Fingers.shared.touches
        for t in touches where !down.contains(t.id) && form != .map { waves.append(Wave(at: Self.local(Field.place(t)), force: 0.7)) }
        down = Set(touches.map(\.id))
        let clock = CACurrentMediaTime(), tour = Tour.shared, lit = tour.light(clock).map { (Self.local($0.at), Float($0.press), $0.role) }
        if let lit, form == .sheet, tour.knocks(clock - Double(dt), clock) { waves.append(Wave(at: lit.0, force: 1)) }
        var hot = touches.map { Self.local(Field.place($0)) }
        if hot.isEmpty, let p = Field.shared.pointer { hot.append(Self.local(p)) }
        if form == .word, let pen = Lettering.pen(clock) { hot = [Self.local(pen)] }       // the grains follow the hand that writes
        if grab != nil, NSEvent.pressedMouseButtons == 0 { DispatchQueue.main.async { self.grab = nil } }
        if let grab { let p = Self.local(grab), d = p - held; held = p; roll += SIMD2(d.x, d.y) / 62 }

        // A pointer that merely rests somewhere keeps nothing awake.
        let busy = !touches.isEmpty || !waves.isEmpty || lit != nil || tour.step == .touch || form == .word || form == .ball
        quiet = busy ? 0 : quiet + dt
        life += ((quiet < 1.5 && !still ? 1 : 0) - life) * (1 - exp(-dt * 2))

        let tint = Tint(dark: dark), ink = tint.rgb(nil, ink: true), sun = tint.rgb(.brightness), rose = tint.rgb(.volume), green = tint.rgb(.keyboard)
        let vol = level[.volume] ?? 0, bright = level[.brightness] ?? 0, keys = level[.keyboard] ?? 0
        let seen = SIMD3<Float>(Float(tour.share(.volume)), Float(tour.share(.brightness)), Float(tour.share(.keyboard))), hint = lit.map { $0.2 == .apps ? ink : tint.rgb($0.2) } ?? ink
        let store = UserDefaults.standard, zone = form == .map ? store.float(forKey: "edge") : 0, hasTop = form == .map && store.bool(forKey: "top"), hasBottom = form == .map && store.bool(forKey: "bottom"), swapped = form == .map && store.bool(forKey: "swapped")
        let map = Room.map, mid = Self.local(CGPoint(x: map.midX, y: map.midY)), room = SIMD2(Float(map.width), Float(map.height)), shape = room.x / room.y
        let since = time - changed, settle = min(1, max(0, (since - 0.08) / 0.4)), t = still ? 0 : time
        let foot = Float(Field.foot - Field.size.height / 2), long = Float(Field.long), side = Float(Field.size.width / 2 - Field.inset)
        let rowAt = Float(Field.row.minX - Field.size.width / 2), rowLong = Float(Field.row.width), rowY = Float(Field.row.midY - Field.size.height / 2)
        let sunX: Float = Field.shared.swapped ? side : -side, sunAt = SIMD2<Float>(sunX, foot - bright * long)
        let cool = exp(-dt * 2.2)
        let halo: V? = { if case .icon(let id) = form { return glow(id) }; return nil }(), framed: Bool = { if case .icon = form { return true }; return false }()
        let naming = form == .word, name = Self.local(Lettering.place), hole: Float = 112, sunk = 46 * Float(min(1.1, Stage.shared.pull))
        let finger = hot.first ?? .zero, wide: Float = touches.isEmpty ? 2900 : 1100, middle = lit.map { Self.local(CGPoint(x: min(Field.size.width - 24, max(24, Field.size.width / 2 + Double($0.0.x))), y: Field.size.height / 2 + Double($0.0.y))) }

        // The picture of the computer comes over the grains, and the ones below it only appear on its trackpad once it covers them.
        let cover = form == .laptop && tour.near ? Self.ease((time - nearAt - 0.1) / 0.5) : 0, toPad = form == .laptop && !onPad && cover > 0.6
        if toPad { onPad = true }
        let fading = !landed && since < 0.08, landing = !landed && !fading, vanish = 1 - exp(-dt * 40), onPad = self.onPad, held = self.held, roll = self.roll, waves = self.waves, life = self.life, time = self.time, form = self.form
        if landing { landed = true }

        // Asked once: these are watched values, and asking seven thousand times a picture kept the whole app waiting.
        let touring = tour.on, stage = tour.step, powered = enabled, night = dark, big = Self.big, up = Self.up

        // Shared among the cores: the fingers must never wait for the grains.
        let loose = 0.12 + 0.88 * Self.ease((time - dustAt - 0.15) / 0.9), tone = 1 - exp(-dt * 13 * loose * loose)
        let parts = 6, each = (Self.n + parts - 1) / parts
        pos.withUnsafeMutableBufferPointer { pos in vel.withUnsafeMutableBufferPointer { vel in color.withUnsafeMutableBufferPointer { color in size.withUnsafeMutableBufferPointer { size in heat.withUnsafeMutableBufferPointer { heat in
        DispatchQueue.concurrentPerform(iterations: parts) { part in
        for i in part * each..<min(Self.n, (part + 1) * each) {
            if fading { color[i].w -= color[i].w * vanish; continue }
            let u = chance[i]
            var p = V.zero, c = ink, a: Float = 1, clear: Float = 1, r: Float = 1.2, w: Float = 8 + 6 * u, z: Float = 0.74
            heat[i] *= cool
            switch form {
            case .word, .sheet, .icon:
                var g = plate[i], rim: Float = 0
                if framed {
                    // The icon lies on the surface; its grains have moved over and stand close around it.
                    let d = g - SIMD2(0, up + sunk), x = d.x * d.x, y = d.y * d.y, q = (x * x + y * y).squareRoot().squareRoot(), far = pow(q * q * q + hole * hole * hole, 1 / 3)
                    g = SIMD2(0, up + sunk) + d * (far / max(1, q)); rim = exp(-(far - hole) / 34)
                }
                // A finger opens like a flower (that is drawn by `Field`): the grains make room for it, rise and turn rose gold.
                var h: Float = 0, gone: Float = 0, pull = SIMD2<Float>.zero
                for f in hot {
                    let d = g - f, q = (d.x * d.x + d.y * d.y) / wide
                    if q < 7 { h = max(h, exp(-q)); pull += d * 0.40 * exp(-q * 1.6); if !touches.isEmpty { gone = max(gone, min(1, max(0, (27 - (q * wide).squareRoot()) / 9))) } }
                }
                heat[i] = max(heat[i], h)
                let swell = life * (sin(g.x * 0.011 + t * 1.1 + g.y * 0.004) + cos(g.y * 0.017 - t * 0.8 + g.x * 0.006)) * 17
                p = V(g.x + pull.x, g.y + pull.y, swell + 34 * h)
                a = 0.34 + 0.0085 * swell; r = 1.35 + 0.017 * swell
                let ds = g - sunAt, ls = seen.y * bright * exp(-(ds.x * ds.x + ds.y * ds.y) / 60000)
                let dv = (g.x + sunX) / 250, lv = seen.x * vol * exp(-dv * dv) * (g.y > foot - vol * long ? 1 : 0.35)
                let dk = (g.y - rowY) / 110, lk = seen.z * keys * exp(-dk * dk) * (g.x < rowAt + keys * rowLong ? 1 : 0.2)
                a += 0.22 * max(ls, max(lv, lk)); r += 0.4 * max(ls, max(lv, lk))      // the levels only make them brighter
                let k = heat[i]
                c += (rose - c) * min(1, k * 1.8); a = max(a, min(1, 1.25 * k)); r = max(r, 1.25 + 1.15 * k)      // as clear in a trough of the swell as on a crest
                w = 14 + 5 * u; z = 0.46
                if touring && !naming { a *= 0.6 }
                if framed { c += ((halo ?? ink) - c) * rim; a = max(a, 0.95 * rim); r += 0.75 * rim }
                if let lit, form == .sheet {
                    // The light, and the edge it wanders along.
                    let d = g - lit.0, flat = lit.2 == .apps || lit.2 == .keyboard, across = flat ? d.y : d.x, along = flat ? d.x : d.y
                    let band = exp(-across * across / 1500), glow = band * (0.16 + exp(-along * along / 9000)) * (stage == .tap ? 0.35 + 0.65 * lit.1 : 1)
                    c += (hint - c) * min(1, glow * 1.8); a += 0.9 * glow; r += 1.5 * glow; p.z += 60 * glow
                    let near = exp(-(d.x * d.x + d.y * d.y) / 1100) * lit.1
                    p.x += d.x * 0.40 * near; p.y += d.y * 0.40 * near
                    if let middle, touches.isEmpty { let m = g - middle; gone = max(gone, min(1, max(0, (27 - (m.x * m.x + m.y * m.y).squareRoot()) / 9))) }
                }
                a *= 1 - gone
                if naming {
                    // The four edges light up one after another while the name is written: this is what it is about.
                    func band(_ d: Float, _ turn: Float) -> Float { exp(-d * d / 2600) * Self.ease((since - 0.5 - turn * 0.5) / 0.8) * (0.8 + 0.2 * sin(t * 1.6 - turn)) }
                    let left = band(g.x + 460, 1), right = band(g.x - 460, 0), low = band(g.y - 320, 2), top = band(g.y + 320, 3), most = max(max(left, right), max(low, top))
                    c = ink; c += (ink - c) * top; c += (green - c) * low
                    c += ((sunX > 0 ? rose : sun) - c) * min(1, 1.3 * left); c += ((sunX > 0 ? sun : rose) - c) * min(1, 1.3 * right); c += (rose - c) * min(1, k * 1.8)
                    a = 0.30 + 0.0085 * swell + 0.65 * most; r = 1.35 + 0.017 * swell + 1.1 * most
                    p.z += 30 * most
                    let q = SIMD2(abs(g.x - name.x) / 372, abs(g.y - name.y) / 128), far = (q.x * q.x * q.x + q.y * q.y * q.y)
                    a *= min(1, max(0, (far - 0.62) * 1.5))
                    if stage == .end { let w = SIMD2(g.x / 330, (g.y - 170) / 62); a *= min(1, max(0, ((w.x * w.x + w.y * w.y).squareRoot() - 0.75) * 1.9)) }
                    a = max(a, 0.9 * k) * min(1, since / 0.9); r = max(r, 1.2 + 0.9 * k)
                } else {
                    // Room for the words.
                    let q = SIMD2(g.x / (touring ? 330 : 215), (g.y - (touring ? 170 : 180)) / (touring ? 62 : 44)), room = min(1, max(0, ((q.x * q.x + q.y * q.y).squareRoot() - 0.75) * 1.9))
                    a *= room; clear = room
                }
            case .ball:
                let g = globe[i], b = Self.turned(g, roll.y, roll.x), far = 72 + 12 * u * sin(t * 5 + u * 40)
                p = V(held.x, held.y, 50) + b * far
                let band = 0.5 + 0.5 * sin(g.y * 9)
                c = rose + (ink - rose) * (band > 0.8 ? 0.8 : 0); a = b.z > -0.1 ? 0.95 : 0.12; r = 1.5
                w = 11 + 9 * u; z = 0.6
            case .sun:
                // `Field` draws the sun and the moon. Most of the grains are gone, the others are the stars around the moon.
                let m = Self.n * 52 / 100
                if i < m { p = V(plate[i].x, plate[i].y - up, 0) / big; c = rose; a = 0 } else {
                    let k = i - m, j = k / 16, s = (j / 10 * 16 + k % 16) * 37 % Self.n, sx = chance[s], sy = chance[(s + 911) % Self.n]        // ten grains share a star
                    var spot = V((sx - 0.5) * 500, (sy - 0.5) * 285, -40 * sx)
                    let near = (spot.x * spot.x + spot.y * spot.y).squareRoot()
                    if near < 82 { spot *= 82 / max(8, near) }
                    p = spot; c = night ? V(0.92, 0.91, 0.92) : V(0.48, 0.46, 0.47)
                    a = j % 10 == 0 && j < 210 ? (0.45 + 0.55 * sin(t * (1 + 1.6 * sx) + sy * 40)) * 0.9 * (1 - Self.ease((bright - 0.36) / 0.04)) : 0
                    r = 0.55 + 1.0 * pow(chance[(s + 401) % Self.n], 3)
                }
                w = 8 + 8 * u; z = 0.78
            case .sound:
                // `Field` shows the system's own speaker. The grains make room for it.
                p = V(plate[i].x, plate[i].y - up, 0) / big; c = rose; a = 0
                w = 8 + 8 * u; z = 0.78
            case .keys:
                let (g, col) = keysAt[i], on = min(1, max(0, keys * 14 - Float(col))), face = i / 70 >= 38
                let far = (g.x * big - finger.x) / 46, press = hot.isEmpty ? 0 : exp(-far * far)
                let hop = on * 7 * (0.5 + 0.5 * sin(Float(col) * 0.7 - t * 3.4)) - 20 * press
                p = V(g.x, g.y * 0.72 - hop * 0.7, g.y * 0.7 + hop * 0.7)
                c = ink + (green - ink) * on
                a = face ? 0.08 + 0.72 * on : 0.4 + 0.6 * on; r = face ? 1.1 + 0.5 * on : 1.15
                w = 8 + 6 * u + 20 * settle; z = 0.6
            case .heap:
                // Without power it all falls down.
                let g = plate[i], x = g.x * 0.98
                p = V(x, 306 - pow(u, 2.2) * (84 + 44 * sin(x * 0.009 + 1)), (chance[(i * 7) % Self.n] - 0.5) * 60)
                a = 0.4; r = 1.2; w = 4.2 + 4.5 * chance[(i * 13) % Self.n]; z = 0.62
            case .laptop:
                let (g, part) = hull[i]
                p = V(g.x, g.y, 0); w = 14 + 5 * u; z = 0.7
                if part == 0, onPad {
                    // The place to touch breathes until it is touched.
                    let e = g - Self.local(CGPoint(x: Self.pad.midX, y: Self.pad.midY)), size = SIMD2(Float(Self.pad.width), Float(Self.pad.height)), breath = 0.5 + 0.5 * sin(t * 2.6 - (e.x * e.x + e.y * e.y).squareRoot() / 34)
                    c = V(0.42, 0.19, 0.13); a = (0.16 + 0.50 * breath) * Self.ease((cover - 0.6) / 0.4); r = 0.70 + 0.45 * breath
                    for f in touches {
                        let d = e - SIMD2((f.x - 0.5) * size.x, (0.5 - f.y) * size.y), k = exp(-(d.x * d.x + d.y * d.y) / 320)
                        p.x += d.x * 0.35 * k; p.y += d.y * 0.35 * k
                        a *= 1 - min(1, 1.5 * k)
                    }
                } else {
                    // The same surface as everywhere else.
                    let g = plate[i]
                    let swell = life * (sin(g.x * 0.011 + t * 1.1 + g.y * 0.004) + cos(g.y * 0.017 - t * 0.8 + g.x * 0.006)) * 17
                    let beside = Self.beside(g), q = SIMD2(g.x / 330, (g.y - 236) / 56), clear = min(1, max(0, beside / 26)) * min(1, max(0, ((q.x * q.x + q.y * q.y).squareRoot() - 0.75) * 1.9))
                    p = V(g.x, g.y, swell); r = 1.35 + 0.017 * swell
                    a = (0.34 + 0.0085 * swell) * 0.6 * (part == 2 ? 1 - cover * (1 - clear) : 1 - cover)
                }
            case .map:
                // The whole trackpad, with its edges as wide as they really are.
                let g = plate[i] / Self.sheet
                var q = g * room
                let corner = room / 2 - 30, over = SIMD2(abs(q.x), abs(q.y)) - corner
                if over.x > 0, over.y > 0 {
                    let far = (over.x * over.x + over.y * over.y).squareRoot()
                    if far > 30 { q = SIMD2(q.x < 0 ? -1 : 1, q.y < 0 ? -1 : 1) * (corner + over * (30 / far)) }
                }
                func inside(_ d: Float, _ wide: Float) -> Float { min(1, max(0, (wide - d) * 104 + 0.5)) }
                let l = inside(g.x + 0.5, zone), rr = inside(0.5 - g.x, zone)
                let up = hasTop ? inside((g.y + 0.5) / shape, zone) * (1 - max(l, rr)) : 0, dn = hasBottom ? inside((0.5 - g.y) / shape, zone * 1.6) * (1 - max(l, rr)) : 0
                let k = max(max(l, rr), max(up, dn)), flow = 0.5 + 0.5 * sin((l + rr > 0 ? g.y * 16 : g.x * 22) - t * 2.4)
                let tone = l > 0 ? (swapped ? rose : sun) : rr > 0 ? (swapped ? sun : rose) : dn > 0 ? green : ink
                var h: Float = 0
                for f in touches {
                    let d = (g + 0.5 - SIMD2(f.x, 1 - f.y)) * room, k = exp(-(d.x * d.x + d.y * d.y) / 900)
                    h = max(h, k); q -= d * 0.5 * k
                }
                heat[i] = max(heat[i], h)
                p = V(mid.x + q.x, mid.y + q.y, 8 * k * flow + 26 * heat[i])
                c = ink + (tone - ink) * k; c += (rose - c) * min(1, heat[i])
                a = (powered ? 1 : 0.5) * (0.20 + (0.55 + 0.25 * flow) * k) + 0.7 * heat[i]; r = 0.95 + (0.75 + 0.25 * flow) * k + heat[i]
                w = 9 + 7 * u + 10 * settle; z = 0.7
            }
            switch form {
            case .sun, .sound, .keys: p = p * big + V(0, up, 0); r *= form == .keys ? 1.12 : 1.22
            default: break
            }
            for wave in waves {
                let d = SIMD2(p.x, p.y) - wave.at, far = max(1, (d.x * d.x + d.y * d.y).squareRoot()), off = (far - wave.age * 620) / 44
                guard abs(off) < 3 else { continue }
                let k = exp(-off * off) * wave.force * pow(1 - wave.age / 1.3, 1.5)
                p += V(d.x / far * 12, d.y / far * 12, 70) * k
                a += 0.6 * k * clear; r += 0.9 * k          // a wave does not wash over the words
                if form == .sheet { heat[i] = max(heat[i], 0.7 * k) }
            }
            if landing || toPad && hull[i].1 == 0 {
                // It appears where it belongs, still settling a little.
                pos[i] = p + V(p.x * 0.05, (p.y - up) * 0.05, 0) * (0.4 + u) * (toPad ? 0 : 1); vel[i] = .zero; color[i] = SIMD4(c, 0); size[i] = r
            }
            if still { pos[i] = p; vel[i] = .zero } else {
                w *= loose
                vel[i] += (w * w * (p - pos[i]) - 2 * z * w * vel[i]) * dt
                pos[i] += vel[i] * dt
            }
            color[i] += (SIMD4(c, min(1, a)) - color[i]) * tone
            size[i] += (r - size[i]) * tone
        }
        }
        } } } } }
    }

    /// It does not just move over: it is thrown apart and finds together again.
    private func morph(from: Form, to: Form) {
        form = to; changed = time
        landed = true
        guard !still else { onPad = false; return }
        if from == .laptop {
            // The ones that were on the picture's trackpad are back in their place before the picture is gone.
            if onPad { for i in pos.indices where hull[i].1 == 0 { pos[i] = V(plate[i].x, plate[i].y, 0); vel[i] = .zero; color[i].w = 0 } }
            onPad = false
            if to == .sheet { return }
        }
        if to == .laptop { return }
        // To and from these there is no flight: thousands of grains on their way through one another are only a dark cloud.
        func small(_ f: Form) -> Bool { f == .sun || f == .sound || f == .keys }
        func flat(_ f: Form) -> Bool { if case .icon = f { return true }; return small(f) || f == .sheet }
        if small(from) || small(to), flat(from), flat(to) { landed = false; return }
        let burst: Float, spin: Float
        switch (from, to) {
        case (.word, _), (.laptop, _), (_, .word): burst = 24; spin = 0
        case (.ball, _): burst = 900; spin = 260
        case (_, .heap): burst = 60; spin = 0
        case (_, .sheet): burst = 90; spin = 120
        case (_, .icon): burst = 60; spin = 90
        case (_, .ball): burst = 40; spin = 500
        default: burst = 170; spin = 380
        }
        let mid = from == .ball || to == .ball ? V(held.x, held.y, 0) : .zero
        for i in pos.indices {
            let d = pos[i] - mid, far = max(20, (d.x * d.x + d.y * d.y).squareRoot()), g = globe[(i * 1777) % globe.count], k = 0.4 + 0.9 * chance[i]
            vel[i] += (V(d.x, d.y, 0) / far * burst * 0.6 + g * burst * 0.7 + V(-d.y, d.x, 0) / far * spin) * k
        }
        if case .icon = to { waves.append(Wave(at: SIMD2(0, Self.up), force: 0.9)) }
        if from == .ball { waves.append(Wave(at: SIMD2(mid.x, mid.y), force: 1.3)) }
    }

    private static func ease(_ x: Float) -> Float { let k = min(1, max(0, x)); return k * k * (3 - 2 * k) }

    /// About x, then about y.
    private static func turned(_ v: V, _ x: Float, _ y: Float) -> V {
        let a = V(v.x, v.y * cos(x) - v.z * sin(x), v.y * sin(x) + v.z * cos(x))
        return V(a.x * cos(y) + a.z * sin(y), a.y, -a.x * sin(y) + a.z * cos(y))
    }

    // MARK: Metal

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Grain { float4 place; float4 color; };
    struct Out { float4 at [[position]]; float size [[point_size]]; float wide; float4 color; };
    vertex Out v(uint i [[vertex_id]], const device Grain *g [[buffer(0)]], constant float4 &view [[buffer(1)]]) {
        Out o; float4 p = g[i].place;
        o.at = float4(p.x / view.x * 2, -p.y / view.y * 2, 0, 1);
        o.size = p.z * 2 * view.z + 1; o.wide = o.size; o.color = g[i].color;
        return o;
    }
    fragment float4 f(Out in [[stage_in]], float2 q [[point_coord]]) {
        float d = length(q - 0.5) * in.wide, r = in.wide * 0.5;
        float a = in.color.a * saturate(r - d);
        return float4(in.color.rgb * a, a);
    }
    """

    func makeView() -> MTKView {
        let v = Pane(frame: .zero, device: MTLCreateSystemDefaultDevice())
        v.colorPixelFormat = .bgra8Unorm
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        v.layer?.isOpaque = false
        v.preferredFramesPerSecond = 120
        (v.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        if pipe == nil, let device = v.device {
            queue = device.makeCommandQueue()
            buffers = (0..<3).compactMap { _ in device.makeBuffer(length: MemoryLayout<Grain>.stride * Self.n, options: .storageModeShared) }
            do {
                let lib = try device.makeLibrary(source: Self.shader, options: nil), d = MTLRenderPipelineDescriptor()
                d.vertexFunction = lib.makeFunction(name: "v"); d.fragmentFunction = lib.makeFunction(name: "f")
                let c = d.colorAttachments[0]!
                c.pixelFormat = v.colorPixelFormat; c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                pipe = try device.makeRenderPipelineState(descriptor: d)
            } catch { NSLog("Padjust: \(error)") }
        }
        v.delegate = self
        v.isPaused = asleep || byHand != nil
        view = v
        return v
    }

    private final class Pane: MTKView {
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        #if DRIVE
        override var isPaused: Bool { get { super.isPaused } set { super.isPaused = newValue || Drive.dead > 0 } }
        #endif
    }
    #if DRIVE
    /// What a night with the lid closed does to it.
    func die() { view?.isPaused = true }
    var lives: Bool { !asleep }
    var pictures: Int { drawn }
    var handmade: Bool { byHand != nil }
    #endif

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { wake() }

    func draw(in v: MTKView) {
        let now = CACurrentMediaTime(), gone = last == 0 ? 1 / 60 : min(1 / 20, now - last)
        last = now; drawn += 1
        #if DRIVE
        Drive.frame(now)
        #endif
        let parts = max(1, Int((gone * 45).rounded(.up)))
        for _ in 0..<parts { step(Float(gone) / Float(parts)) }
        // Nothing left to see moving, or nobody looking.
        if quiet > (form == .sheet || form == .heap ? 5 : 20) || !Stage.shared.visible { sleep() }
        // Behind other windows the system hands out no pictures, and asking for one would hold up the whole app for a second.
        guard Stage.shared.visible, v.window?.occlusionState.contains(.visible) == true else { return }

        guard let pipe, !buffers.isEmpty, v.bounds.width > 0 else { return }
        guard free.wait(timeout: .now()) == .success else { return }
        guard let pass = v.currentRenderPassDescriptor, let drawable = v.currentDrawable, let b = queue?.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: pass) else { free.signal(); return }
        turn = (turn + 1) % buffers.count
        let out = buffers[turn].contents().bindMemory(to: Grain.self, capacity: Self.n)
        let turns: Float = { switch form { case .map, .laptop, .word: return 0; case .sun, .sound, .keys: return 22; default: return 5 } }()
        swing += (turns - swing) * Float(1 - exp(-gone * 5))      // shapes can be looked around
        let lean = swing
        let ax = -tilt.y * lean * .pi / 180, ay = tilt.x * lean * Float.pi / 180, deep: Float = 900
        let cx = cos(ax), sx = sin(ax), cy = cos(ay), sy = sin(ay)
        for i in 0..<Self.n {
            let p = pos[i], y = p.y * cx - p.z * sx, z0 = p.y * sx + p.z * cx, x = p.x * cy + z0 * sy, z = -p.x * sy + z0 * cy
            let k = deep / max(120, deep - z)
            var c = color[i]
            c.w *= min(1, max(0.25, 1 + z / 330))
            out[i] = Grain(place: [x * k, y * k, max(0.2, size[i] * k), 0], color: c)
        }
        var frame = SIMD4<Float>(Float(v.bounds.width), Float(v.bounds.height), Float(v.drawableSize.width / v.bounds.width), 0)
        e.setRenderPipelineState(pipe)
        e.setVertexBuffer(buffers[turn], offset: 0, index: 0)
        e.setVertexBytes(&frame, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.n)
        e.endEncoding()
        b.present(drawable)
        b.addCompletedHandler { [free] _ in free.signal() }
        b.commit()
    }
}

struct MatterView: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { Matter.shared.makeView() }
    func updateNSView(_ v: MTKView, context: Context) {}
}
