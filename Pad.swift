import SwiftUI

private typealias T = Text
private let spring = Animation.spring(response: 0.26, dampingFraction: 0.86)
private let slide = Animation.spring(response: 0.36, dampingFraction: 0.86)

/// What the pointer is doing on the big trackpad.
final class Grip: ObservableObject {
    static let shared = Grip()
    enum Axis { case level, carry }         // along the edge, or across to the other side
    @Published var over: Role?              // pointer on this edge
    @Published var held: Role?              // and dragging it
    @Published var axis: Axis?
    @Published var at: CGFloat?             // along the row of apps
    @Published var pressed = false
    var start: Float = 0
}

/// The glass of the Mac's own Display panel. Everything in the window that is a panel or a button is made of it.
private struct SystemGlass: NSViewRepresentable {
    let radius: CGFloat
    private final class Holder: NSView {
        let glass: NSView, radius: CGFloat
        init(_ r: CGFloat) { radius = r; glass = Glass.view(radius: r); super.init(frame: .zero); addSubview(glass) }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            glass.frame = bounds
            Glass.round(glass, min(radius, bounds.height / 2, bounds.width / 2))
        }
    }
    func makeNSView(context: Context) -> NSView { Holder(radius) }
    func updateNSView(_ v: NSView, context: Context) {}
}
private struct Pane: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(scheme == .dark ? 0 : 0.42)))
            .background(SystemGlass(radius: radius))
    }
}
/// Without a radius the ends are round.
extension View { func glass(_ radius: CGFloat = 999) -> some View { modifier(Pane(radius: radius)) } }

/// An icon in the very pixels of the screen. SwiftUI by itself would blow up a small copy of it.
struct Crisp: View {
    let icon: NSImage, id: pid_t, side: CGFloat
    var spare = 1.0         // more pixels than its size needs, where it can grow
    private static var made: [String: CGImage] = [:]

    private static let queue = DispatchQueue(label: "icons", qos: .userInitiated)
    /// Draws what the window will need of these: in the row, and large in the middle.
    static func ready(_ apps: [OpenApp], then: @escaping () -> Void) {
        let want = apps.flatMap { a in [512, 134].map { (a, $0) } }.filter { made["\($0.0.id) \($0.1)"] == nil }.map { ($0.0.id, $0.0.icon.copy() as! NSImage, $0.1) }
        queue.async {
            let new = want.map { ("\($0.0) \($0.2)", draw($0.1, $0.2)?.makeImage()) }
            DispatchQueue.main.async { if made.count > 80 { made = [:] }; for (k, i) in new { made[k] = i }; then() }
        }
    }

    static func draw(_ icon: NSImage, _ n: Int) -> CGContext? {
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        return c
    }
    var body: some View {
        let n = Int((side * 2 * spare).rounded()), key = "\(id) \(n)"
        if Self.made[key] == nil {
            if Self.made.count > 80 { Self.made = [:] }
            Self.made[key] = Self.draw(icon, n)?.makeImage()
        }
        return Group {
            if let i = Self.made[key] { Image(decorative: i, scale: 2).resizable().interpolation(.high) } else { Image(nsImage: icon).resizable() }
        }
        .frame(width: side, height: side)
    }
}

/// The computer the tour points at, seen from above. Its screen goes on beyond the upper edge of the window.
private struct Computer: View {
    let near: Bool
    @Environment(\.colorScheme) private var scheme
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private static let mac = Bundle.main.image(forResource: "MacBook")?.cgImage(forProposedRect: nil, context: nil, hints: nil)

    var body: some View {
        let box = Matter.mac
        ZStack {
            if let i = Self.mac { Image(decorative: i, scale: 2).resizable().interpolation(.high).shadow(color: .black.opacity(scheme == .dark ? 0 : 0.22), radius: 20, y: 12) }
        }
        .frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
        .scaleEffect(near || still ? 1 : 1.12, anchor: .top).opacity(near ? 1 : 0)
        .animation(still ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 1.0), value: near)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Light that the levels throw into the window from their edges.
private struct Backdrop: View {
    let swapped: Bool, bottom: Bool
    @ObservedObject private var stage = Stage.shared
    @ObservedObject private var tour = Tour.shared
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark, tint = Tint(dark: dark), k = dark ? 0.17 : 0.20
        ZStack {
            LinearGradient(colors: dark ? [.black, .black] : [Color(red: 0.97, green: 0.97, blue: 0.975), Color(red: 0.94, green: 0.94, blue: 0.95)], startPoint: .top, endPoint: .bottom)
            light(tint(.brightness), .brightness, UnitPoint(x: swapped ? 1 : 0, y: 0.3), 560, k)
            light(tint(.volume), .volume, UnitPoint(x: swapped ? 0 : 1, y: 0.55), 560, k)
            if bottom { light(tint(.keyboard), .keyboard, UnitPoint(x: 0.5, y: 1.12), 420, k * 0.6) }
        }
        .animation(.easeOut(duration: 0.1), value: stage.level)
    }
    private func light(_ c: Color, _ r: Role, _ at: UnitPoint, _ far: CGFloat, _ k: Double) -> some View {
        let v = Double(stage.level[r] ?? 0), a = stage.active == r ? k * (0.35 + 0.65 * v) * tour.share(r) : 0       // only while it is used
        return RadialGradient(colors: [c.opacity(a), c.opacity(a * 0.42), c.opacity(a * 0.1), c.opacity(0)], center: at, startRadius: 0, endRadius: far * (0.6 + 0.4 * v))
    }
}

/// How one content takes the place of another in the same glass: the old one blurs away while the new one grows sharp.
private struct Haze: ViewModifier {
    let away: Double
    func body(content: Content) -> some View { content.blur(radius: 14 * away).opacity(1 - away).scaleEffect(1 - 0.08 * away) }
}
private let replace: AnyTransition = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .opacity : .modifier(active: Haze(away: 1), identity: Haze(away: 0))

/// The window is one big trackpad. Its edges are the controls, for the pointer as well as for the fingers on the real one.
struct PadView: View {
    private let size = Field.size
    @ObservedObject private var stage = Stage.shared
    @ObservedObject private var status = Status.shared
    @ObservedObject private var grip = Grip.shared
    @ObservedObject private var matter = Matter.shared
    @ObservedObject private var tour = Tour.shared
    @ObservedObject private var room = Room.shared
    @AppStorage("enabled") private var enabled = true
    @AppStorage("swapped") private var swapped = false
    @AppStorage("top") private var top = true
    @AppStorage("bottom") private var bottom = true
    @Environment(\.colorScheme) private var scheme

    /// The edge everything is about right now.
    private var focus: Role? { stage.active ?? grip.held ?? tour.flash ?? grip.over.flatMap { tour.has($0) && tour.step != .end ? $0 : nil } }

    /// The name stands in the middle: at the opening and at the end of the tour.
    private var naming: Bool { !room.settings && (!matter.arrived || tour.opening || tour.step == .end) }

    var body: some View {
        let shown = matter.arrived ? enabled ? 1 : 0.45 : 0
        ZStack {
            Backdrop(swapped: swapped, bottom: bottom).zIndex(-1)       // or whatever fades away would do so behind it, unseen
            sunlight
            surface
            if tour.step == .touch, !room.settings { Computer(near: tour.near).transition(.opacity) }
            MatterView().id(matter.body).allowsHitTesting(false).accessibilityHidden(true)
            portrait
            if naming { Signature(width: Lettering.size).id(matter.turnUp).position(Lettering.place).allowsHitTesting(false).transition(.opacity) }
            if !room.settings {
                caption.opacity(tour.step == .touch && !tour.near ? 0 : 1).animation(.easeInOut(duration: 0.5).delay(tour.near ? 0.35 : 0), value: tour.near)
                    .position(x: size.width / 2, y: tour.step == .touch ? 555 : tour.on ? 490 : 504).transition(.opacity)
            }
            Group {
                if bottom { lower }
                side(right: false)
                side(right: true)
            }
            .opacity(room.settings ? 0 : shown)
            FieldView(edge: nil).opacity(shown)
            if room.settings { WorkshopView().transition(.opacity) }
            Group {
                if !enabled { Toggle(isOn: $enabled) { SwiftUI.Text(verbatim: T.active.string).font(.title2) }.toggleStyle(.switch).controlSize(.large) }
                Group {
                    apps.opacity(tour.share(.apps))
                    level(.brightness)
                    level(.volume)
                    level(.keyboard)
                }
                .disabled(!enabled || !matter.arrived || room.settings).opacity(shown)
            }
            // Hidden and not taken away: building all this glass again would hold up the app for a moment.
            .opacity(room.settings ? 0 : 1).allowsHitTesting(!room.settings).accessibilityHidden(room.settings)
            if tour.on { skip } else { header.opacity(matter.arrived ? 1 : 0) }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(spring, value: focus)
        .animation(spring, value: chosenApp)
        .animation(spring, value: enabled)
        .animation(slide, value: room.settings)
        .animation(slide, value: tour.on)
        .animation(.easeInOut(duration: 0.35), value: tour.step)
        .animation(.easeInOut(duration: 0.35), value: tour.help)
        .coordinateSpace(name: "window")
        .onContinuousHover { phase in
            if case .active(let p) = phase { Field.shared.pointer = p } else { Field.shared.pointer = nil }
            if case .active(let p) = phase { Matter.shared.lean = CGPoint(x: p.x / size.width - 0.5, y: p.y / size.height - 0.5) } else { Matter.shared.lean = .zero }
        }
        .onChange(of: focus) { Field.shared.focus = $0 }
        .onChange(of: chosenApp) { Field.shared.app = $0 }
        .onChange(of: enabled) { Matter.shared.enabled = $0 }
        .onChange(of: scheme) { Matter.shared.dark = $0 == .dark }
        .onChange(of: swapped) { Field.shared.swapped = $0 }
        .onChange(of: stage.level) { _ in Field.shared.wake() }
        .onReceive(Fingers.shared.$touches) { _ in Field.shared.wake() }
        .onAppear {
            Field.shared.swapped = swapped
            Matter.shared.enabled = enabled; Matter.shared.dark = scheme == .dark
        }
        .environment(\.layoutDirection, .leftToRight)       // a trackpad does not mirror
        .ignoresSafeArea()
    }

    // MARK: Glass and middle

    /// Glow behind the big moon and sun, and behind the speaker.
    @ViewBuilder private var sunlight: some View {
        let v = Double(stage.level[.brightness] ?? 0)
        halo(.brightness, v, min(1, max(0, (v - 0.3) / 0.32)))
        halo(.volume, Double(stage.level[.volume] ?? 0), 1)
    }

    private func halo(_ r: Role, _ v: Double, _ day: Double) -> some View {
        let on = focus == r && enabled && matter.arrived && !room.settings, dark = scheme == .dark
        let a = (dark ? 0.42 : 0.46) * (day == 0 ? 0.34 : 0.34 + 0.66 * day * (r == .volume ? v : 0.5 + 0.5 * v))
        let rose = Tint(dark: dark).rgb(r), c = Color(red: 0.72 + (Double(rose.x) - 0.72) * day, green: 0.72 + (Double(rose.y) - 0.72) * day, blue: 0.74 + (Double(rose.z) - 0.74) * day)       // moonlight, daylight
        return RadialGradient(colors: [c.opacity(a), c.opacity(a * 0.45), c.opacity(a * 0.12), c.opacity(0)], center: UnitPoint(x: 0.5, y: 286 / size.height), startRadius: 30, endRadius: 190 + 170 * v)
            .opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.7).allowsHitTesting(false)
    }

    /// An icon that is about to go trembles. While a finger is down the field keeps drawing, and this with it.
    private var shake: Double { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 1.8 * sin(CACurrentMediaTime() * 28) }

    /// The chosen app in the middle, as sharp as the screen can show it.
    @ViewBuilder private var portrait: some View {
        if focus == .apps, enabled, matter.arrived, !room.settings, stage.apps.indices.contains(chosenApp) {
            let app = stage.apps[chosenApp]
            Crisp(icon: app.icon, id: app.id, side: 256)
                .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.22), radius: 22, y: 12)
                .rotationEffect(.degrees(stage.pull >= 1 ? shake : 0)).scaleEffect(1 - 0.12 * min(1, stage.pull)).offset(y: 46 * min(1.1, stage.pull))
                .animation(nil, value: app.id).transition(.scale(scale: 0.9).combined(with: .opacity))        // one icon takes the place of another at once: a pause between them would be an empty square
                .position(x: size.width / 2, y: 286).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private var surface: some View {
        Color.clear.contentShape(Rectangle())
            // Press to gather everything under the pointer, carry it around, let go and it flies apart.
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if tour.step == .end { tour.finish() }
                    guard !room.settings else { return }
                    if !grip.pressed { grip.pressed = true; tick(.generic) }
                    Matter.shared.grab = g.location
                }
                .onEnded { _ in if grip.pressed { grip.pressed = false; Matter.shared.grab = nil; tick(.alignment) } })
    }

    /// The name in one corner, the buttons in the other.
    private var header: some View {
        ZStack {
            HStack(spacing: 0) {
                if room.settings { SwiftUI.Text(verbatim: T.settings.string.trimmingCharacters(in: CharacterSet(charactersIn: "… "))).font(.system(size: 19, weight: .semibold)) }
                else { Wordmark(height: 40) }
                Spacer()
                HStack(spacing: 2) {
                    button("power", T.active, on: enabled) { enabled.toggle() }
                    button("arrow.left.arrow.right", T.swap) { withAnimation(slide) { swapped.toggle() } }.disabled(!enabled)
                    if room.settings { button("xmark", T.close) { room.settings = false }.keyboardShortcut(.cancelAction) }
                    else { button("gearshape", T.settings) { grip.over = nil; grip.at = nil; room.settings = true } }
                }
                .padding(4).glass()
            }
            if room.settings {
                HStack(spacing: 10) {
                    pill(room.before == nil ? .reset : .undo, room.before == nil ? "arrow.counterclockwise" : "arrow.uturn.backward") { withAnimation(slide) { room.before == nil ? room.reset() : room.undo() } }
                    pill(.again, "play.fill") { room.settings = false; Matter.shared.arrive(); tour.start() }
                }
            }
        }
        .padding(.horizontal, Field.gap)
        .frame(width: size.width, height: 44).position(x: size.width / 2, y: 58)
    }

    private func pill(_ t: T, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            SwiftUI.Label { SwiftUI.Text(verbatim: t.string).lineLimit(1) } icon: { Image(systemName: icon) }
                .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).frame(height: 38).contentShape(Capsule())
        }
        .buttonStyle(Press()).glass()
    }

    private var skip: some View {
        Button { tour.finish() } label: {
            SwiftUI.Text(verbatim: T.skip.string).font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).frame(height: 36).contentShape(Capsule())
        }
        .buttonStyle(Press()).glass().keyboardShortcut(.cancelAction)
        .opacity(matter.arrived && tour.step != .end ? 1 : 0)
        .fixedSize().frame(width: 200, alignment: .trailing).position(x: size.width - 100 - Field.gap, y: 58)
    }

    private func button(_ icon: String, _ t: T, on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34)
                .foregroundStyle(on ? AnyShapeStyle(Tint(dark: scheme == .dark).onRose) : AnyShapeStyle(.primary))
                .background(Circle().fill(on ? Tint(dark: scheme == .dark)(.volume) : .clear)).contentShape(Circle())
        }
        .buttonStyle(.plain).help(t.string).accessibilityLabel(t.string)
    }

    /// The glass an edge lives in, and its level in numbers.
    private var lower: some View {
        ZStack(alignment: .trailing) { Color.clear; number(.keyboard, 72) }
            .frame(width: Field.wide.width, height: Field.wide.height).glass(Field.round)
            .overlay(FieldView(edge: .keyboard, part: Field.wide))
            .opacity(tour.share(.keyboard)).scaleEffect(0.86 + 0.14 * tour.share(.keyboard))
            .allowsHitTesting(false).accessibilityHidden(true)
            .position(x: size.width / 2, y: Field.row.midY)
    }

    /// The glass of a side stays where it is. When the sides are changed, only what is in it is replaced.
    private func side(right: Bool) -> some View {
        let r: Role = right != swapped ? .volume : .brightness
        return ZStack {
            Color.clear
            ZStack(alignment: .top) {
                FieldView(edge: r, part: Field.tall)
                number(r, 64).padding(.top, 24)
            }
            .id(r).transition(replace)
        }
        .animation(.spring(response: 0.34, dampingFraction: 1), value: swapped)
        .frame(width: Field.tall.width, height: Field.tall.height)
        .glass(Field.round)
        .opacity(tour.share(r)).scaleEffect(0.86 + 0.14 * tour.share(r))
        .allowsHitTesting(false).accessibilityHidden(true)
        .position(x: right ? size.width - Field.inset : Field.inset, y: Field.tall.midY)
    }

    private func number(_ r: Role, _ wide: CGFloat) -> some View {
        SwiftUI.Text(verbatim: stage.level[r].map { Int(($0 * 100).rounded()).formatted(.percent) } ?? "–")
            .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(focus == r ? AnyShapeStyle(Tint(dark: scheme == .dark)(r)) : AnyShapeStyle(.primary.opacity(0.7)))
            .frame(width: wide)
    }

    /// Says below the shape what it is.
    @ViewBuilder private var caption: some View {
        if !matter.arrived || !enabled {
            EmptyView()
        } else if tour.on, focus == nil {
            if let (what, how) = tour.lines { say(what, how) }
        } else if let r = focus, r != .apps {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Number(value: stage.level[r].map { Int(($0 * 100).rounded()) }).foregroundStyle(Tint(dark: scheme == .dark)(r))
                SwiftUI.Text(verbatim: name(r)).font(.title2).foregroundStyle(.secondary)
            }
            .overlay(alignment: .bottom) { note(r) }
        } else if focus == .apps, stage.apps.indices.contains(chosenApp) {
            SwiftUI.Text(verbatim: stage.apps[chosenApp].name).font(.system(size: 28, weight: .semibold)).id(chosenApp).transition(.identity).overlay(alignment: .bottom) { note(.apps) }
        } else {
            SwiftUI.Text(verbatim: (status.trackpadFound ? T.hint : .noTrackpad).string).font(.title2.weight(.medium)).foregroundStyle(.secondary)
        }
    }

    private func say(_ what: T, _ how: T?) -> some View {
        VStack(spacing: 7) {
            SwiftUI.Text(verbatim: what.string).font(.system(size: 26, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            SwiftUI.Text(verbatim: how?.string ?? "").font(.system(size: 14.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .lineLimit(2).frame(height: 38, alignment: .top).opacity(tour.help ? 1 : 0)
        }
        .frame(width: 560).id(what)
        // One after the other, so that two sentences never lie over each other.
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.14)), removal: .opacity.animation(.easeIn(duration: 0.12))))
    }

    /// What the edge is good for, below its level.
    @ViewBuilder private func note(_ r: Role) -> some View {
        if let t = r == .apps && stage.pull >= 1 ? T.letGo : tour.note(r) {
            SwiftUI.Text(verbatim: t.string).font(.system(size: 14.5, weight: .medium)).foregroundStyle(.primary.opacity(0.8))
                .fixedSize().offset(y: 24).id(t).transition(.opacity)
        }
    }

    private struct Number: View {
        let value: Int?
        var body: some View {
            let t = SwiftUI.Text(verbatim: value.map { ($0).formatted(.percent) } ?? "–").font(.system(size: 44, weight: .semibold)).monospacedDigit()
            t.transaction { $0.animation = nil }        // the number is where the finger is
        }
    }

    private func name(_ r: Role) -> String {
        switch r { case .volume: return stage.output ?? T.volume.string; case .brightness: return T.brightness.string; case .keyboard: return T.keyboardTitle; case .apps: return T.switchApps.string }
    }

    // MARK: Level edges

    /// The edges are drawn by the field; this is what the pointer takes hold of.
    @ViewBuilder private func level(_ r: Role) -> some View {
        let upright = r != .keyboard, right = (r == .volume) != swapped
        let place = upright ? CGPoint(x: right ? size.width - Field.inset : Field.inset, y: Field.tall.midY) : CGPoint(x: size.width / 2, y: Field.row.midY)
        if r == .keyboard && !bottom { empty { bottom = true }.position(place) } else { handle(r, upright).position(place) }
    }

    private func handle(_ r: Role, _ upright: Bool) -> some View {
        Color.clear
            .frame(width: (upright ? Field.tall.width : Field.wide.width) + 16, height: (upright ? Field.tall.height : Field.wide.height) + 16)
            .contentShape(Rectangle())
            .onHover { grip.over = $0 ? r : grip.over == r ? nil : grip.over }
            .gesture(drag(r, upright, upright ? Field.long : Field.row.width))
            .contextMenu {
                if r == .keyboard { Button { withAnimation(spring) { bottom = false } } label: { SwiftUI.Text(verbatim: T.off.string) } }
                else { Button { withAnimation(slide) { swapped.toggle() } } label: { SwiftUI.Text(verbatim: T.swap.string) } }
            }
            .accessibilityElement().accessibilityLabel(name(r)).accessibilityValue(Int((stage.level[r] ?? 0) * 100).formatted(.percent))
            .accessibilityAdjustableAction { put(r, (stage.level[r] ?? 0) + ($0 == .increment ? 0.0625 : -0.0625)) }
    }

    /// Along the edge changes the level. Across it, to the other side, the two sides change places.
    private func drag(_ r: Role, _ upright: Bool, _ long: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { g in
                // A drag that was cut off never says so; the next one must not wait for it.
                if grip.held != nil, grip.held != r { grip.held = nil; grip.axis = nil; Field.shared.stretch = nil }
                if grip.held == nil {
                    grip.held = r
                    grip.start = stage.level[r] ?? 0
                    grip.axis = upright && abs(g.translation.width) > abs(g.translation.height) * 1.4 ? .carry : .level
                }
                guard grip.held == r else { return }
                if grip.axis == .carry { return }
                let want = CGFloat(grip.start) + (upright ? -g.translation.height : g.translation.width) / long
                let over = want > 1 ? want - 1 : want < 0 ? want : 0
                Field.shared.stretch = over == 0 ? nil : (r, (over < 0 ? -1 : 1) * (upright ? 8 : 10) * (1 - exp(-abs(Double(over)) * 2.2)))
                let was = stage.level[r] ?? 0
                put(r, Float(want))
                tour.moved(r, (stage.level[r] ?? 0) - was)
            }
            .onEnded { g in
                let crossed = grip.axis == .carry && abs(g.translation.width) > size.width * 0.35
                withAnimation(slide) {
                    if crossed { swapped.toggle(); Field.shared.swapped = swapped; tick(.alignment) }
                    grip.held = nil; grip.axis = nil
                    Field.shared.stretch = nil
                }
                tour.released(r)
            }
    }

    private func put(_ r: Role, _ want: Float) {
        let old = stage.level[r] ?? 0, new = min(1, max(0, want))
        guard new != old else { return }
        if new == 0 || new == 1 || (old < 0.5) != (new < 0.5) { tick(.levelChange) }
        Later.set(r, new)
        stage.set(r, new)
    }

    private func tick(_ p: NSHapticFeedbackManager.FeedbackPattern) {
        if UserDefaults.standard.bool(forKey: "haptics") { NSHapticFeedbackManager.defaultPerformer.perform(p, performanceTime: .now) }
    }

    /// An edge that is off; a click turns it on again.
    private func empty(_ on: @escaping () -> Void) -> some View {
        Button { withAnimation(spring) { on() } } label: {
            Image(systemName: "plus").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary).frame(width: 250, height: 44)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Apps edge

    private let cell: CGFloat = 50
    private var chosenApp: Int {
        if stage.active == .apps || tour.flash == .apps { return stage.picked }
        guard let at = grip.at else { return -1 }
        return min(stage.apps.count - 1, max(0, Int(at / cell)))
    }

    /// Grows under the pointer like the Dock, and under the finger on the real trackpad.
    @ViewBuilder private var apps: some View {
        if top {
            let list = stage.apps, middle: CGFloat? = stage.active == .apps ? (CGFloat(stage.picked) + 0.5) * cell : grip.at
            HStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, app in
                    let far = middle.map { abs((CGFloat(i) + 0.5) * cell - $0) / cell } ?? 9
                    Crisp(icon: app.icon, id: app.id, side: 42, spare: 1.6)
                        .scaleEffect(1 + 0.42 * exp(-far * far * 0.9), anchor: .top)
                        .frame(width: cell, height: 42, alignment: .top)
                        .zIndex(-Double(far))
                        .onTapGesture { if !tour.on { open(app) } }
                        .accessibilityLabel(app.name).accessibilityAddTraits(.isButton)
                }
            }
            .padding(.vertical, 11).contentShape(Rectangle())
            .onContinuousHover { phase in
                // Without a trackpad the pointer finds it.
                if case .active(let p) = phase, tour.on, !status.trackpadFound { tour.moved(.apps, Float(abs(p.x - (grip.at ?? p.x)) / 900)); tour.released(.apps) }
                if case .active(let p) = phase { grip.at = p.x; grip.over = .apps } else { grip.at = nil; if grip.over == .apps { grip.over = nil } }
            }
            .animation(.interactiveSpring(response: 0.2, dampingFraction: 0.8), value: middle)
            .contextMenu { Button { withAnimation(spring) { top = false } } label: { SwiftUI.Text(verbatim: T.off.string) } }
            .padding(.horizontal, 10)
            .background(Color.clear.glass(24))
            .position(x: size.width / 2, y: 58)
        } else {
            empty { top = true }.position(x: size.width / 2, y: 58)
        }
    }

    private func open(_ app: OpenApp) {
        guard let url = app.url else { return }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: c)
    }
}

// MARK: Windows

/// Knows which of the app's windows are on screen: only then is it in the Dock, and only then does anything update.
final class Presence {
    static let shared = Presence()
    private var windows: [NSWindow] = [], timer: Timer?

    func show(_ w: NSWindow) {
        if !windows.contains(w) {
            windows.append(w)
            let c = NotificationCenter.default
            c.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak self] _ in self?.update() }
            c.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in self?.update(closing: w) }
        }
        Status.shared.refresh()
        NSApp.setActivationPolicy(.regular)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Stage.shared.visible = true
        Stage.shared.poll()
        // Levels, the permission and login items also change elsewhere, and nobody tells.
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            guard Stage.shared.visible else { return }
            Stage.shared.poll()
            // Nothing stays held once the button is up, even if the drag was cut off.
            if NSEvent.pressedMouseButtons == 0 {
                let g = Grip.shared
                if g.held != nil { g.held = nil; g.axis = nil; Field.shared.stretch = nil }
                if g.pressed { g.pressed = false; Matter.shared.grab = nil }
                if Room.shared.pull != 0 { Room.shared.pull = 0 }
            }
            if Status.shared.trusted != NativeKeys.allowed { Status.shared.refresh() }
        }
    }

    private func update(closing: NSWindow? = nil) {
        let open = windows.filter { $0 != closing && ($0.isVisible || $0.isMiniaturized) }
        Stage.shared.visible = open.contains { $0.occlusionState.contains(.visible) }
        if Stage.shared.visible { Field.shared.wake() }
        if !Stage.shared.visible { Matter.shared.sleep(); Fingers.shared.touches = [] }
        if closing != nil { Matter.shared.gone(); Tour.shared.pause(); Room.shared.settings = false }
        if closing != nil && open.isEmpty { timer?.invalidate(); NSApp.setActivationPolicy(.accessory) }
    }
}

final class PadWindow {
    private var window: NSWindow?
    func show(settings: Bool = false) {
        if window == nil {
            let host = NSHostingController(rootView: PadView())
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            w.title = "Padjust"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.fullScreenNone, .moveToActiveSpace]      // opens where the user is
            w.setContentSize(Field.size)
            w.center()
            window = w
        }
        let fresh = !window!.isVisible && !window!.isMiniaturized
        Presence.shared.show(window!)
        if settings { if Tour.shared.on { Tour.shared.finish() }; Room.shared.settings = true }
        if fresh { Matter.shared.arrive(); if !settings && Tour.shared.due { Tour.shared.start() } }
    }
}
