import SwiftUI
import UniformTypeIdentifiers

private typealias T = Text
private let soft = Animation.spring(response: 0.26, dampingFraction: 0.84)

/// The settings. No second window: the trackpad steps back until it can be seen as a whole, and is set by hand.
final class Room: ObservableObject {
    static let shared = Room()
    static let map = CGRect(x: 40, y: 108, width: 520, height: 336)        // the trackpad, seen from further away
    @Published var settings = false {
        didSet { if settings != oldValue { before = nil; Field.shared.wake() } }
    }
    /// How everything was before the last reset, for as long as the settings are open.
    @Published private(set) var before: [String: Any]?
    static let factory: [String: Any] = ["enabled": true, "swapped": false, "applePanel": false, "sensitivity": 1.3, "edge": 0.04, "protection": 1, "haptics": true, "tapMute": true, "pullQuit": false, "top": true, "bottom": true]

    func reset() {
        let d = UserDefaults.standard, s = Status.shared
        var was = d.dictionaryWithValues(forKeys: Array(Self.factory.keys))
        was["blocked"] = s.blocked; was["login"] = s.login
        for k in Self.factory.keys { d.removeObject(forKey: k) }
        s.blocked = []
        if !s.login { s.setLogin(true) }
        before = was
        Matter.shared.wake()
    }
    func undo() {
        guard let was = before else { return }
        let s = Status.shared
        for k in Self.factory.keys { UserDefaults.standard.set(was[k], forKey: k) }
        s.blocked = was["blocked"] as? [String] ?? []
        if let on = was["login"] as? Bool, on != s.login { s.setLogin(on) }
        before = nil
        Matter.shared.wake()
    }
    @Published fileprivate var over: String?          // under the pointer
    @Published var pull: CGFloat = 0      // a side under way to the other one
}

struct WorkshopView: View {
    @ObservedObject private var status = Status.shared
    @ObservedObject private var room = Room.shared
    @AppStorage("enabled") private var enabled = true
    @AppStorage("swapped") private var swapped = false
    @AppStorage("top") private var top = true
    @AppStorage("bottom") private var bottom = true
    @AppStorage("edge") private var edge = 0.04
    @AppStorage("sensitivity") private var speed = 1.3
    @AppStorage("protection") private var protection = 1
    @AppStorage("haptics") private var haptics = true
    @AppStorage("tapMute") private var tapMute = true
    @AppStorage("pullQuit") private var pullQuit = false
    @AppStorage("applePanel") private var applePanel = false
    @Environment(\.colorScheme) private var scheme

    private var tint: Tint { Tint(dark: scheme == .dark) }

    var body: some View {
        ZStack {
            pad.opacity(enabled ? 1 : 0.4)
            pace.frame(width: 296, height: 150).glass(34).position(x: 732, y: 183)
            guarding.frame(width: 296, height: 172).glass(34).position(x: 732, y: 358)
            keys.frame(width: 520, height: 148).glass(34).position(x: 300, y: 538)
            quiet.frame(width: 296, height: 148).glass(34).position(x: 732, y: 538)
        }
    }

    private func title(_ t: T) -> some View { SwiftUI.Text(verbatim: t.string).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75) }

    // MARK: The trackpad

    private var pad: some View {
        let m = Room.map, w = m.width * edge
        return ZStack {
            side(false)
            side(true)
            name(.apps, $top).position(x: m.midX, y: m.minY + w + 34)
            name(.keyboard, $bottom).position(x: m.midX, y: m.maxY - w * 1.6 - 34)
            grip(false).position(x: m.minX + w, y: m.midY)
            grip(true).position(x: m.maxX - w, y: m.midY)
            HStack(spacing: 8) {
                Image(systemName: "arrow.left.and.right")
                SwiftUI.Text(verbatim: T.edgeWidth.string)
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(.primary)
            .opacity(room.over == "grip" ? 1 : 0).position(x: m.midX, y: m.midY)
        }
    }

    private func look(_ r: Role) -> (String, String) {
        switch r {
        case .volume: return ("speaker.wave.2.fill", T.volume.string)
        case .brightness: return ("sun.max.fill", T.brightness.string)
        case .keyboard: return ("light.max", T.keyboardTitle)
        case .apps: return ("macwindow.on.rectangle", T.switchApps.string)
        }
    }

    private func tag(_ r: Role, on: Bool = true) -> some View {
        let (icon, name) = look(r), color = r == .apps ? tint.ink : tint(r)
        return HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(on ? color : .secondary)
            SwiftUI.Text(verbatim: name).foregroundStyle(on ? .primary : .secondary).lineLimit(1)
        }
        .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 36)
    }

    /// Volume and brightness trade places: carry one across, or just click it.
    private func side(_ right: Bool) -> some View {
        let r: Role = right != swapped ? .volume : .brightness, m = Room.map, w = m.width * edge
        return tag(r).glass().contentShape(Capsule())
            .scaleEffect(room.over == "\(r)" ? 1.05 : 1)
            .onHover { hover("\(r)", $0) }
            .offset(x: right ? min(0, -abs(room.pull)) : abs(room.pull))
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { g in room.pull = min(300, max(0, right ? -g.translation.width : g.translation.width)) }
                .onEnded { g in
                    let far = room.pull
                    withAnimation(soft) { if far > 110 || abs(g.translation.width) < 3 { swapped.toggle(); tap() }; room.pull = 0 }
                })
            .help(T.swap.string)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint(T.swap.string)
            .accessibilityAction { swapped.toggle() }
            .frame(width: 190, alignment: right ? .trailing : .leading)
            .position(x: right ? m.maxX - w - 22 - 95 : m.minX + w + 22 + 95, y: m.midY)
            .id(r)
    }

    /// The other two edges are there or not.
    private func name(_ r: Role, _ on: Binding<Bool>) -> some View {
        Button { withAnimation(soft) { on.wrappedValue.toggle() }; tap() } label: {
            if on.wrappedValue { tag(r).glass() }
            else { tag(r, on: false).background(Capsule().strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))).contentShape(Capsule()) }
        }
        .buttonStyle(Press()).accessibilityValue(on.wrappedValue ? T.active.string : T.off.string)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }

    /// Takes the border of the edge and pulls it wider.
    private func grip(_ right: Bool) -> some View {
        let m = Room.map
        return Capsule().fill(.primary.opacity(room.over == "grip" ? 1 : 0.55)).frame(width: 4, height: 56)
            .frame(width: 26, height: 200).contentShape(Rectangle())
            .onHover { hover("grip", $0); if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("window"))
                .onChanged { g in
                    room.over = "grip"
                    set((right ? m.maxX - g.location.x : g.location.x - m.minX) / m.width)
                })
            .accessibilityElement().accessibilityLabel(T.edgeWidth.string).accessibilityValue(edge.formatted(.percent))
            .accessibilityAdjustableAction { set(edge + ($0 == .increment ? 0.005 : -0.005)) }
    }
    private func set(_ e: Double) {
        let new = (min(0.08, max(0.02, e)) * 200).rounded() / 200
        if new != edge { edge = new; tap(); Matter.shared.wake() }
    }

    private func hover(_ what: String, _ inside: Bool) { withAnimation(soft) { room.over = inside ? what : room.over == what ? nil : room.over } }

    // MARK: Speed

    /// A light runs up the bars as fast as the level will follow the finger.
    private var pace: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                title(.sensitivity)
                Spacer()
                SwiftUI.Text(verbatim: "\(speed.formatted(.number.precision(.fractionLength(1))))×").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(tint(.volume))
            }
            GeometryReader { g in
                TimelineView(.animation(minimumInterval: 1 / 60)) { line in
                    Canvas { c, size in
                        let n = 29, share = (speed - 0.6) / 1.4, step = size.width / Double(n)
                        let run = (line.date.timeIntervalSinceReferenceDate * speed * 0.55).truncatingRemainder(dividingBy: 1.35) - 0.15
                        for i in 0..<n {
                            let q = Double(i) / Double(n - 1), lit = q <= share + 0.001, near = exp(-pow((q - run) / 0.07, 2))
                            let h = 12 + (size.height - 24) * q + 12 * near
                            let bar = Path(roundedRect: CGRect(x: (Double(i) + 0.5) * step - 2.25, y: size.height - h, width: 4.5, height: h), cornerRadius: 2.25)
                            c.fill(bar, with: .color(lit ? tint(.volume) : tint.ink.opacity(0.16)))
                            c.fill(bar, with: .color(.white.opacity(0.75 * near)))
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g2 in pace(0.6 + 1.4 * g2.location.x / g.size.width) })
            }
            .accessibilityElement().accessibilityLabel(T.sensitivity.string).accessibilityValue(speed.formatted())
            .accessibilityAdjustableAction { pace(speed + ($0 == .increment ? 0.1 : -0.1)) }
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }
    private func pace(_ v: Double) {
        let new = (min(2, max(0.6, v)) * 10).rounded() / 10
        if new != speed { speed = new; tap() }
    }

    // MARK: Protection

    /// The more rings around the finger, the more it takes to get through.
    private var guarding: some View {
        let levels: [T] = [.weak, .normal, .strong, .fnOnly], (what, how) = levels[min(3, max(0, protection))].parts
        return VStack(alignment: .leading, spacing: 10) {
            title(.protection)
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { i in
                    let on = protection == i
                    Button { withAnimation(soft) { protection = i }; tap() } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? tint(.volume).opacity(0.22) : tint.ink.opacity(0.06))
                            if i == 3 { SwiftUI.Text(verbatim: "fn").font(.system(size: 17, weight: .semibold, design: .rounded)) } else {
                                Circle().frame(width: 9, height: 9)
                                ForEach(0...i, id: \.self) { k in Circle().stroke(lineWidth: 1.75).frame(width: 19 + 11 * CGFloat(k)).opacity(1 - 0.22 * Double(k)) }
                            }
                        }
                        .foregroundStyle(on ? tint(.volume) : .secondary).frame(height: 68).contentShape(Rectangle())
                    }
                    .buttonStyle(Press()).help(levels[i].string).accessibilityLabel(levels[i].string).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                SwiftUI.Text(verbatim: what).font(.system(size: 13, weight: .medium))
                if let how { SwiftUI.Text(verbatim: how).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 18)
    }

    // MARK: Keys

    /// What is on or off is a key, lettered like the ones on the Mac: the sign up in the corner, the word at the bottom.
    private var keys: some View {
        HStack(spacing: 7) {
            key("hand.tap", T.doubleTap.string, tapMute) { tapMute.toggle() }
            key("arrow.down.app", T.pullQuit.string, pullQuit) {
                pullQuit.toggle()
                if pullQuit { Tour.shared.learn() }        // it shows how, and nothing is closed meanwhile
            }
            key("waveform", T.haptics.parts.0, haptics) { haptics.toggle() }
            key("apple.logo", T.applePanel.string, applePanel) {
                applePanel.toggle()
                if applePanel && !NativeKeys.allowed { NativeKeys.requestAccess() }
            }
            key("laptopcomputer", T.login.string, status.login) { status.setLogin(!status.login) }
            key(status.trusted ? "lock.open" : "lock", T.access.string, status.trusted, T.accessWhy.string) { NativeKeys.requestAccess() }
        }
        .padding(16)
    }

    private func key(_ icon: String, _ name: String, _ on: Bool, _ why: String? = nil, _ act: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), lit = tint(.volume)
        return Button { withAnimation(soft) { act() }; tap() } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(maxWidth: .infinity, alignment: .trailing)
                Spacer(minLength: 4)
                SwiftUI.Text(verbatim: name).font(.system(size: 11.5, weight: .medium)).multilineTextAlignment(.leading).lineLimit(name.contains { $0 == " " || $0 == "\u{AD}" } ? 4 : 1).minimumScaleFactor(0.7)
            }
            .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .foregroundStyle(on ? tint.onRose : tint.ink.opacity(0.75))
            .background(shape.fill(on ? lit : tint.ink.opacity(0.08)))
            .contentShape(shape)
        }
        .buttonStyle(Press()).help(why ?? name).accessibilityLabel(name).accessibilityHint(why ?? "")
        .accessibilityValue(on ? T.active.string : T.off.string)
    }

    // MARK: Where it stays quiet

    private var quiet: some View {
        VStack(alignment: .leading, spacing: 8) {
            title(.offApps)
            SwiftUI.Text(verbatim: T.appsWhy.string).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button(action: add) {
                        Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(.secondary).frame(width: 42, height: 42)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(Press()).help(T.addApp.string).accessibilityLabel(T.addApp.string)
                    ForEach(status.blocked, id: \.self) { id in blocked(id) }
                }
                .padding(.top, 5)
            }
            .frame(height: 48)
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private func blocked(_ id: String) -> some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
        return Button { withAnimation(soft) { status.blocked.removeAll { $0 == id } } } label: {
            Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)).resizable().frame(width: 42, height: 42)
                .opacity(room.over == id ? 0.5 : 1)
                .overlay(alignment: .topTrailing) {
                    if room.over == id { Image(systemName: "minus.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .red).font(.system(size: 16)).offset(x: 4, y: -4) }
                }
        }
        .buttonStyle(Press()).onHover { hover(id, $0) }
        .help("\(T.remove.string): \(name)").accessibilityLabel("\(T.remove.string): \(name)")
    }

    private func add() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        withAnimation(soft) { for id in p.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !status.blocked.contains(id) { status.blocked.append(id) } }
    }

    private func tap() { if haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } }
}

/// Everything gives way a little when pressed.
struct Press: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.93 : 1).animation(.spring(response: 0.22, dampingFraction: 0.6), value: c.isPressed)
    }
}
