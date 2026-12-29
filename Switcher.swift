import AppKit

/// Built like the Cmd+Tab panel of macOS 26, at 3/8 of its icon size: an even margin all round,
/// a flat fill (never glass on glass) behind the chosen icon, and its name in the margin below it.
final class SwitcherLayer: CALayer {
    static let icon: CGFloat = 48, gap: CGFloat = 6, margin: CGFloat = 22, radius: CGFloat = 34
    static func size(_ count: Int) -> CGSize {
        CGSize(width: CGFloat(count) * (icon + gap) - gap + margin * 2, height: icon + margin * 2)
    }
    private static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private let plate = CALayer(), label = CATextLayer()
    private var icons: [CALayer] = [], names: [String] = []
    private var drawn: [pid_t: Any] = [:]

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
    override init() {
        super.init()
        let inset: CGFloat = -1
        plate.bounds = CGRect(x: 0, y: 0, width: Self.icon - inset * 2, height: Self.icon - inset * 2)
        plate.backgroundColor = CGColor(gray: 1, alpha: 0.26)
        plate.cornerRadius = 14
        plate.cornerCurve = .continuous
        label.font = Self.font
        label.fontSize = Self.font.pointSize
        label.alignmentMode = .center
        label.truncationMode = .end
        label.contentsScale = 2
        label.foregroundColor = CGColor(gray: 1, alpha: 1)
        label.shadowOpacity = 0.5
        label.shadowRadius = 2
        label.shadowOffset = .zero
    }

    private func middle(_ i: Int) -> CGFloat { Self.margin + CGFloat(i) * (Self.icon + Self.gap) + Self.icon / 2 }

    func fill(_ apps: [(id: pid_t, name: String, icon: () -> NSImage)]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = CGRect(origin: .zero, size: Self.size(apps.count))
        names = apps.map(\.name)
        drawn = drawn.filter { d in apps.contains { $0.id == d.key } }
        icons = apps.enumerated().map { i, app in
            let l = CALayer()
            l.bounds = CGRect(x: 0, y: 0, width: Self.icon, height: Self.icon)
            l.position = CGPoint(x: middle(i), y: bounds.midY)
            l.contentsScale = 2
            if drawn[app.id] == nil {
                // Drawn once, and not again each time the panel opens.
                let icon = app.icon()
                drawn[app.id] = Crisp.draw(icon, Int(Self.icon) * 2)?.makeImage() ?? icon.layerContents(forContentsScale: 2)
            }
            l.contents = drawn[app.id]
            l.contentsGravity = .resizeAspect
            return l
        }
        plate.position.y = bounds.midY; plate.opacity = 1; label.opacity = 1
        sublayers = [plate, label] + icons
        CATransaction.commit()
        select(0, animated: false)
    }

    func picture(_ i: Int) -> Any? { icons.indices.contains(i) ? icons[i].contents : nil }
    /// The middle of an icon, from the lower left of the glass.
    func place(_ i: Int) -> CGPoint { CGPoint(x: middle(i), y: bounds.midY) }
    func show(_ i: Int, _ on: Bool) {
        guard icons.indices.contains(i) else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        icons[i].opacity = on ? 1 : 0
        CATransaction.commit()
    }
    /// The others close ranks where one has gone.
    func close(_ gone: Int) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.34); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1))
        for (i, l) in icons.enumerated() where i != gone { l.position.x += (Self.icon + Self.gap) / 2 * (i < gone ? 1 : -1) }
        plate.opacity = 0; label.opacity = 0
        CATransaction.commit()
    }

    func select(_ i: Int, animated: Bool) {
        guard icons.indices.contains(i) else { return }
        let from = plate.presentation()?.position.x ?? plate.position.x
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        plate.position.x = middle(i)
        // Under its icon, but always inside the panel.
        let width = min(ceil((names[i] as NSString).size(withAttributes: [.font: Self.font]).width) + 6, bounds.width - 28)
        let x = min(max(middle(i) - width / 2, 14), bounds.width - 14 - width)
        label.string = names[i]
        label.frame = CGRect(x: x, y: 5, width: width, height: 16)
        CATransaction.commit()
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { plate.removeAllAnimations(); return }
        let glide = CASpringAnimation(keyPath: "position.x")     // critically damped: quick, no bounce
        glide.mass = 1
        glide.stiffness = 700
        glide.damping = 53
        glide.fromValue = from
        glide.duration = glide.settlingDuration
        plate.add(glide, forKey: "glide")
    }
}

/// Slide to pick an open app, lift to switch to it. Needs no permission.
final class Switcher {
    private var recent: [pid_t] = []       // most recently used first
    private var apps: [NSRunningApplication] = []
    private var picker = Picker(count: 0)
    private let layer = SwitcherLayer()
    private let panel = Glass.panel()
    private var crumble: Crumble?, away: DispatchWorkItem?
    private(set) var pulled: CGFloat = 0           // how far the chosen app is on its way out
    private var held: Int?
    var chosen: Int { held ?? picker.chosen }
    var picture: NSImage? { apps.indices.contains(chosen) ? Self.icon(apps[chosen]) : nil }
    var shown: [OpenApp] { apps.map(Self.entry) }
    /// Its own icon comes from its bundle: right after an update the system only has a blank one.
    private static func icon(_ a: NSRunningApplication) -> NSImage {
        (a == .current ? Bundle.main.image(forResource: "AppIcon") : nil) ?? a.icon ?? NSImage()
    }
    /// Kept as long as the app runs; asking the system for ten icons again and again is slow.
    private static var known: [pid_t: OpenApp] = [:]
    private static func entry(_ a: NSRunningApplication) -> OpenApp {
        if let k = known[a.processIdentifier], k.url == a.bundleURL { return k }
        let e = OpenApp(id: a.processIdentifier, name: a.localizedName ?? "", icon: icon(a), url: a.bundleURL)
        if a.isFinishedLaunching { known[a.processIdentifier] = e }
        return e
    }

    /// Open apps, most recently used first.
    private func sorted() -> [NSRunningApplication] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        Self.known = Self.known.filter { k in running.contains { $0.processIdentifier == k.key } }
        recent = recent.filter { p in running.contains { $0.processIdentifier == p } }
        return recent.compactMap { p in running.first { $0.processIdentifier == p } } + running.filter { !recent.contains($0.processIdentifier) }
    }
    func running() -> [OpenApp] { sorted().map(Self.entry) }

    init() {
        // Until apps have been used, the window order is the best guess.
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in windows { if let p = w[kCGWindowOwnerPID as String] as? pid_t, !recent.contains(p) { recent.append(p) } }
        if let front = NSWorkspace.shared.frontmostApplication { used(front) }
    }

    func used(_ app: NSRunningApplication) {
        recent.removeAll { $0 == app.processIdentifier }
        recent.insert(app.processIdentifier, at: 0)
    }

    private func row(_ width: CGFloat) -> [NSRunningApplication] { Array(sorted().prefix(max(1, Int((width - 60) / (SwitcherLayer.icon + SwitcherLayer.gap))))) }
    private var built = 0
    /// The glass stays; it is only made anew when the number of apps has changed.
    private func build(_ apps: [NSRunningApplication]) -> CGSize {
        layer.fill(apps.map { a in (a.processIdentifier, a.localizedName ?? "", { Self.icon(a) }) })
        let size = SwitcherLayer.size(apps.count)
        if built != apps.count { built = apps.count; Glass.fill(panel, with: layer, size: size, radius: SwitcherLayer.radius, dim: 0.26) }
        return size
    }
    /// Has everything ready before a finger comes.
    func prepare() {
        if crumble == nil, UserDefaults.standard.bool(forKey: "pullQuit") { crumble = Crumble() }
        guard apps.isEmpty, !panel.isVisible, let s = NSScreen.main?.visibleFrame else { return }
        _ = build(row(s.width))
    }

    func begin(at x: Float) {
        let mouse = NSEvent.mouseLocation
        guard let s = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame else { return }
        away?.cancel(); held = nil; pulled = 0
        apps = row(s.width)
        picker = Picker(count: apps.count, from: x)
        let size = build(apps)
        panel.setFrame(Glass.window(NSRect(x: s.midX - size.width / 2, y: s.maxY - size.height - 8, width: size.width, height: size.height)), display: false)
        Above.show(panel)
        fade(to: 1, 0.07)
    }

    /// Returns true when another app got chosen.
    func move(_ dx: Float) -> Bool {
        guard picker.move(dx, time: ProcessInfo.processInfo.systemUptime) else { return false }
        layer.select(picker.chosen, animated: true)
        return true
    }

    /// Finder is always there, and Padjust is the hand that pulls.
    private func stays(_ a: NSRunningApplication) -> Bool { a == .current || a.bundleIdentifier == "com.apple.finder" }

    /// The chosen icon leaves the row with the finger.
    /// In practice nothing is closed, so there everything can be pulled out.
    func pull(_ p: CGFloat, practice: Bool = false) {
        guard !apps.isEmpty else { return }
        if held == nil {
            guard p > 0 else { return }
            let i = picker.final(at: ProcessInfo.processInfo.systemUptime)
            held = i
            layer.select(i, animated: true); layer.show(i, false)
            if crumble == nil { crumble = Crumble() }
            let at = layer.place(i), f = panel.frame
            crumble?.take(layer.picture(i), at: CGPoint(x: f.minX + Glass.margin + at.x, y: f.minY + Glass.margin + at.y))
        }
        guard let i = held else { return }
        // What cannot be quit only gives a little.
        pulled = stays(apps[i]) && !practice ? 0.3 * (1 - exp(-p * 2)) : p
        crumble?.pull(pulled)
        if p <= 0 { crumble?.rest(); layer.show(i, true); picker.stay(i); held = nil; pulled = 0 }
    }

    private func quit(_ app: NSRunningApplication) {
        app.terminate()
        // Still there: it has a question, such as whether to save. That must be seen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if !app.isTerminated { app.activate(options: []) } }
    }

    /// In practice nothing is closed.
    func end(open: Bool, practice: Bool = false) {
        defer { apps = []; held = nil; pulled = 0 }
        if let i = held {
            let gone = open && pulled >= 1
            if gone, apps.indices.contains(i) {
                crumble?.fall(Self.icon(apps[i]))
                if !practice { quit(apps[i]); layer.close(i) }
            } else { crumble?.back { [layer] in layer.show(i, true) } }
            let w = DispatchWorkItem { [weak self] in self?.fade(to: 0, 0.2) }
            away = w
            DispatchQueue.main.asyncAfter(deadline: .now() + (gone ? 0.6 : 0.34), execute: w)
            return
        }
        fade(to: 0, 0.16)
        let chosen = picker.final(at: ProcessInfo.processInfo.systemUptime)
        guard open, !practice, chosen > 0, apps.indices.contains(chosen), !apps[chosen].isTerminated else { return }
        let app = apps[chosen]
        if app.isHidden { app.unhide() }
        // Same as a click in the Dock; plain activate() is ignored for background apps since macOS 14.
        guard let url = app.bundleURL else { app.activate(options: []); return }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: c)
    }

    private func fade(to alpha: CGFloat, _ time: Double) {
        NSAnimationContext.runAnimationGroup({
            $0.duration = time
            panel.animator().alphaValue = alpha
        }, completionHandler: { [weak self] in
            if alpha == 0, let self, self.apps.isEmpty { self.panel.orderOut(nil) }
        })
    }
}
