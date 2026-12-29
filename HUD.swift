import AppKit

enum Glyph { case volume, brightness, keyboard }

/// Laid out like the volume panel of macOS 26, measured from the original: a title, below it a thin line
/// between a low and a high icon, and a row of faint dots under the line.
final class LevelLayer: CALayer {
    static let size = CGSize(width: 292, height: 64), radius: CGFloat = 24
    /// Everything below was measured on Apple's volume, display and keyboard panels; y counts from the top.
    private struct Icon { let name: String, size: CGFloat, weight: NSFont.Weight, x: CGFloat, y: CGFloat }
    private static func layout(_ glyph: Glyph) -> (low: Icon, high: Icon, line: ClosedRange<CGFloat>) {
        switch glyph {
        case .volume:
            return (Icon(name: "speaker.fill", size: 12.5, weight: .regular, x: 20.1, y: 41.8),
                    Icon(name: "speaker.wave.3.fill", size: 12.75, weight: .regular, x: 267.2, y: 42.05), 30.5...253)
        case .brightness:
            return (Icon(name: "sun.min.fill", size: 12.75, weight: .light, x: 21.3, y: 41.7),
                    Icon(name: "sun.max.fill", size: 12.75, weight: .light, x: 269.6, y: 41.55), 32.5...258)
        case .keyboard:
            return (Icon(name: "light.min", size: 13, weight: .light, x: 22.3, y: 42.2),
                    Icon(name: "light.max", size: 13, weight: .light, x: 268.9, y: 41.8), 35...256)
        }
    }
    private static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    private let title = CALayer(), track = CALayer(), fill = CALayer(), low = CALayer(), high = CALayer()
    private var dots: [CALayer] = []
    private var icons = "", shown = ""

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }
    override init() {
        super.init()
        frame = CGRect(origin: .zero, size: Self.size)
        title.contentsScale = 2
        title.frame = CGRect(x: 16, y: 37, width: Self.size.width - 32, height: 16)
        track.backgroundColor = CGColor(gray: 1, alpha: 0.082)
        track.cornerRadius = 2
        track.masksToBounds = true
        fill.backgroundColor = CGColor(gray: 1, alpha: 1)
        fill.anchorPoint = .zero
        fill.cornerRadius = 2
        fill.bounds = CGRect(x: 0, y: 0, width: 0, height: 4)
        track.addSublayer(fill)
        for l in [low, high] { l.bounds = CGRect(x: 0, y: 0, width: 28, height: 28) }
        [title, track, low, high].forEach(addSublayer)
        for _ in 0..<17 {
            let dot = CALayer()
            dot.bounds = CGRect(x: 0, y: 0, width: 2, height: 2)
            dot.cornerRadius = 1
            dot.backgroundColor = CGColor(gray: 1, alpha: 0.082)
            dots.append(dot)
            addSublayer(dot)
        }
    }

    func update(_ glyph: Glyph, title text: String, value: Float?, animated: Bool) {
        let v = CGFloat(min(1, max(0, value ?? 0)))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setTitle(text)
        let changed = arrange(Self.layout(glyph))
        track.opacity = value == nil ? 0.4 : 1
        CATransaction.commit()
        let width = v * track.bounds.width
        guard changed || fill.bounds.width != width else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(!animated || changed)
        CATransaction.setAnimationDuration(0.12)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        fill.bounds.size.width = width
        CATransaction.commit()
    }

    /// Drawn by AppKit, not by a text layer: that is what gives Apple's text its weight.
    private func setTitle(_ text: String) {
        guard text != shown else { return }
        shown = text
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let image = NSImage(size: title.bounds.size, flipped: false) { r in
            (text as NSString).draw(in: r, withAttributes: [.font: Self.font, .foregroundColor: NSColor(white: 1, alpha: 0.96), .paragraphStyle: style])
            return true
        }
        title.contents = image.layerContents(forContentsScale: 2)
    }

    /// True when the panel turned into another one.
    private func arrange(_ l: (low: Icon, high: Icon, line: ClosedRange<CGFloat>)) -> Bool {
        guard icons != l.low.name + l.high.name else { return false }
        icons = l.low.name + l.high.name
        let width = l.line.upperBound - l.line.lowerBound
        track.frame = CGRect(x: l.line.lowerBound, y: 21, width: width, height: 4)
        for (i, dot) in dots.enumerated() {
            dot.position = CGPoint(x: l.line.lowerBound + 5 + (width - 10) * CGFloat(i) / 16, y: 17)
        }
        for (layer, icon) in [(low, l.low), (high, l.high)] {
            let symbol = NSImage(systemSymbolName: icon.name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: icon.size, weight: icon.weight).applying(.init(paletteColors: [.white])))
            let image = NSImage(size: layer.bounds.size, flipped: false) { r in
                guard let symbol else { return true }
                symbol.draw(in: CGRect(x: r.midX - symbol.size.width / 2, y: r.midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height))
                return true
            }
            layer.contentsScale = 2
            layer.contents = image.layerContents(forContentsScale: 2)
            layer.position = CGPoint(x: icon.x, y: Self.size.height - icon.y)
        }
        return true
    }
}

/// Glass turns dull in windows that are not active, and these panels never are.
private final class GlassPanel: NSPanel {
    @objc(hasKeyAppearance) var looksKey: Bool { true }
    @objc(hasMainAppearance) var looksMain: Bool { true }
    @objc(_hasActiveAppearance) var looksActive: Bool { true }
    @objc(_hasActiveAppearanceIgnoringKeyFocus) var looksActiveAnyway: Bool { true }
}

/// A layer of its own above everything: other windows of any level, full screen apps, Mission Control and Launchpad.
/// The system keeps it private; where it is missing, the panels are ordinary windows at the highest level.
enum Above {
    private typealias Main = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Level = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Move = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }

    /// Everything the user opens is at 0, password dialogs at 200 and the lock screen at 300: those two stay in front.
    private static let place: (link: Int32, space: Int32, move: Move)? = {
        guard let main = symbol("SLSMainConnectionID", Main.self), let create = symbol("SLSSpaceCreate", Create.self), let level = symbol("SLSSpaceSetAbsoluteLevel", Level.self),
              let show = symbol("SLSShowSpaces", Show.self), let move = symbol("SLSSpaceAddWindowsAndRemoveFromSpaces", Move.self) else { return nil }
        let link = main(), space = create(link, 1, 0)
        guard space != 0, level(link, space, 100) == 0, show(link, [space] as CFArray) == 0 else { return nil }
        return (link, space, move)
    }()

    static func show(_ p: NSPanel) {
        p.orderFrontRegardless()
        // Each time: a window that was away comes back among the others.
        if let place { _ = place.move(place.link, place.space, [p.windowNumber] as CFArray, 7) }
    }
}

/// The glass of Apple's own volume panel, which Control Center draws. AppKit keeps that kind private,
/// so where it is missing the public clear glass with a dark layer takes its place.
enum Glass {
    static func round(_ v: NSView, _ radius: CGFloat) {
        if #available(macOS 26.0, *), let g = v as? NSGlassEffectView { if g.cornerRadius != radius { g.cornerRadius = radius } } else { v.layer?.cornerRadius = radius }
    }
    /// The same for a place in a window.
    static func view(radius: CGFloat) -> NSView {
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = radius
            if !useSystemKind(g) { g.style = .regular }
            return g
        }
        let v = NSVisualEffectView()
        v.material = .hudWindow; v.blendingMode = .withinWindow; v.state = .active
        v.wantsLayer = true; v.layer?.cornerRadius = radius; v.layer?.masksToBounds = true
        return v
    }
    static let margin: CGFloat = 28      // room around the glass for its shadow
    static func window(_ glass: NSRect) -> NSRect { glass.insetBy(dx: -margin, dy: -margin) }

    static func panel() -> NSPanel {
        let p = GlassPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        p.isOpaque = false
        p.hasShadow = false        // the system's own has a hard dark outline
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.alphaValue = 0
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.appearance = NSAppearance(named: .darkAqua)
        return p
    }

    @available(macOS 26.0, *)
    private static func useSystemKind(_ glass: NSGlassEffectView) -> Bool {
        let options = [("set_variant:", 9), ("set_adaptiveAppearance:", 1)]      // 9 = Control Center
        guard options.allSatisfy({ glass.responds(to: NSSelectorFromString($0.0)) }) else { return false }
        for (name, value) in options {
            let s = NSSelectorFromString(name)
            unsafeBitCast(glass.method(for: s), to: (@convention(c) (NSObject, Selector, Int) -> Void).self)(glass, s, value)
        }
        return true
    }

    static func fill(_ panel: NSPanel, with layer: CALayer, size: CGSize, radius: CGFloat, dim: CGFloat = 0.08, shadowed: Bool = true) {
        let rect = NSRect(origin: .zero, size: size)
        panel.setContentSize(window(rect).size)
        let root = NSView(frame: NSRect(origin: .zero, size: window(rect).size))
        root.layer = CALayer()
        root.wantsLayer = true
        if shadowed { root.layer?.addSublayer(shadow(in: root.bounds, radius: radius)) }
        let place = rect.offsetBy(dx: margin, dy: margin)
        let content = NSView(frame: rect)
        content.layer = CALayer()
        content.wantsLayer = true
        let shade = CALayer()
        shade.frame = rect
        shade.backgroundColor = CGColor(gray: 0, alpha: dim)
        shade.cornerRadius = radius
        content.layer?.addSublayer(shade)
        content.layer?.addSublayer(layer)
        let edge = rim(rect, radius: radius)
        content.layer?.addSublayer(edge)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: place)
            glass.cornerRadius = radius
            glass.style = .clear
            if useSystemKind(glass) { shade.isHidden = true; edge.isHidden = true }     // it brings its own
            glass.contentView = content
            root.addSubview(glass)
        } else {
            let blur = NSVisualEffectView(frame: place)
            blur.material = .hudWindow
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = radius
            blur.layer?.masksToBounds = true
            blur.addSubview(content)
            root.addSubview(blur)
        }
        panel.contentView = root
    }

    /// Only outside the glass, so that it stays clear.
    private static func shadow(in bounds: CGRect, radius: CGFloat) -> CALayer {
        let shape = CGPath(roundedRect: bounds.insetBy(dx: margin, dy: margin), cornerWidth: radius, cornerHeight: radius, transform: nil)
        let l = CALayer(), hole = CAShapeLayer(), outside = CGMutablePath()
        l.frame = bounds
        l.shadowPath = shape
        l.shadowOpacity = 0.32
        l.shadowRadius = 9
        l.shadowOffset = CGSize(width: 0, height: -3)
        outside.addRect(bounds)
        outside.addPath(shape)
        hole.path = outside
        hole.fillRule = .evenOdd
        l.mask = hole
        return l
    }

    /// Light caught by the edge: bright at the top left and bottom right.
    private static func rim(_ rect: CGRect, radius: CGFloat) -> CALayer {
        let g = CAGradientLayer(), line = CAShapeLayer()
        g.frame = rect
        g.colors = [0.95, 0.25, 0.15, 0.7].map { CGColor(gray: 1, alpha: $0) }
        g.startPoint = CGPoint(x: 0.15, y: 1)
        g.endPoint = CGPoint(x: 0.85, y: 0)
        line.path = CGPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerWidth: radius - 0.75, cornerHeight: radius - 0.75, transform: nil)
        line.fillColor = nil
        line.strokeColor = CGColor(gray: 1, alpha: 1)
        line.lineWidth = 1.5
        g.mask = line
        return g
    }
}

final class HUD {
    private let panel = Glass.panel()
    private let level = LevelLayer()
    private var hideTimer: Timer?
    private var visible = false
    private var motion = PanelMotion(), clock: Timer?, pivot: CGFloat = 43

    init() { Glass.fill(panel, with: level, size: LevelLayer.size, radius: LevelLayer.radius, shadowed: false) }

    /// Exactly where Apple's volume panel is, and like it, it grows out of the top edge of the screen and shrinks back.
    func show(_ glyph: Glyph, title: String, value: Float?, sliding: Bool = false) {
        level.update(glyph, title: title, value: value, animated: visible && !sliding)      // under a finger it is simply there
        if !visible {
            let mouse = NSEvent.mouseLocation
            guard let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main) else { return }
            let s = screen.visibleFrame
            visible = true
            let size = LevelLayer.size
            panel.setFrame(Glass.window(NSRect(x: s.midX - size.width / 2, y: s.maxY - size.height - 10,
                                               width: size.width, height: size.height)), display: true)
            pivot = screen.frame.maxY - (s.maxY - 10)
            motion.go(to: 1)
            apply()
            Above.show(panel)
            run()
        }
        hide(after: 1.1)
    }

    /// Finger lifted: leave shortly after.
    func release() { if visible { hide(after: 1) } }

    private func hide(after delay: Double) {
        hideTimer?.invalidate()
        hideTimer = .scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.visible = false
            self?.motion.go(to: 0)
            self?.run()
        }
    }

    private func run() {
        guard clock == nil else { return }
        let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            self.apply()
            guard self.motion.settled else { return }
            t.invalidate()
            self.clock = nil
            if !self.visible { self.panel.orderOut(nil) }
        }
        clock = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func apply() {
        let (scale, alpha) = motion.now()
        panel.alphaValue = alpha
        guard let layer = panel.contentView?.layer else { return }
        // Scaling is around the middle of the screen's top edge, `pivot` above the glass.
        let up = Glass.margin + LevelLayer.size.height + pivot - layer.bounds.height * layer.anchorPoint.y
        let side = layer.bounds.width * (0.5 - layer.anchorPoint.x)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(side, up, 0), scale, scale, 1), -side, -up, 0)
        CATransaction.commit()
    }
}

/// How Apple's panel comes and goes, measured frame by frame: springs without bounce, the opacity slightly behind the size.
struct PanelMotion {
    private struct Spring {
        var target = 0.0, value = 0.0, speed = 0.0
        mutating func step(_ dt: Double, _ w: Double) {
            let x = value - target, b = speed + w * x, e = exp(-w * dt)
            value = target + (x + b * dt) * e
            speed = (b - w * (x + b * dt)) * e
        }
    }
    private var size = Spring(), light = Spring(), next = 0.0, changed = 0.0, last = 0.0

    mutating func go(to target: Double, at t: Double = CACurrentMediaTime()) {
        if settled { last = t }
        next = target
        size.target = target
        changed = t
    }

    var settled: Bool {
        light.target == next && [size, light].allSatisfy { abs($0.value - $0.target) < 0.002 && abs($0.speed) < 0.02 }
    }

    mutating func now(_ t: Double = CACurrentMediaTime()) -> (scale: CGFloat, alpha: CGFloat) {
        let dt = max(0, t - last)
        last = t
        size.step(dt, 12.6)
        if light.target != next, t - changed >= (next == 1 ? 0.033 : 0.045) { light.target = next }
        light.step(dt, light.target == 1 ? 16 : 11.7)
        if settled { size.value = next; light.value = next; size.speed = 0; light.speed = 0 }
        return (0.9 + 0.1 * size.value, min(1, max(0, light.value)))
    }
}
