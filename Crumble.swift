import MetalKit

/// The icon that is pulled out of the row of apps. Far enough down it trembles; let go there, it falls to dust.
final class Crumble: NSObject, MTKViewDelegate {
    private static let size = CGSize(width: 280, height: 400), top: CGFloat = 70, side: CGFloat = 65, n = 64
    private let panel = Glass.panel(), icon = CALayer(), pill = CALayer(), word = CATextLayer()
    private var dust: MTKView?, queue: MTLCommandQueue?, pipe: MTLRenderPipelineState?, colours: MTLBuffer?
    private var began: Double?, center = CGPoint.zero, armed = false, away: DispatchWorkItem?

    private struct View { var size: SIMD2<Float>, center: SIMD2<Float>, side: Float, time: Float, scale: Float, count: Float }
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct View { float2 size; float2 center; float side; float time; float scale; float count; };
    struct Out { float4 at [[position]]; float size [[point_size]]; float4 color; };
    float chance(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
    vertex Out v(uint i [[vertex_id]], const device uchar4 *colours [[buffer(0)]], constant View &w [[buffer(1)]]) {
        float n = w.count; float2 g = float2(i % uint(n), i / uint(n)) + 0.5;
        float a = chance(g), b = chance(g + 7.3), c = chance(g + 19.1);
        // It gives way from below, grain by grain.
        float t = max(0.0, w.time - 0.20 * (1 - g.y / n) - 0.10 * a);
        float2 p = w.center + (g / n - 0.5) * w.side;
        p.x += (b - 0.5) * 120 * t + sin(t * 9 + c * 6.3) * 7 * t;
        p.y += (a - 0.75) * 90 * t + (300 + 420 * c) * t * t;
        float seen = 1 - smoothstep(0.12, 0.34 + 0.32 * b, t);
        Out o; o.at = float4(p.x / w.size.x * 2 - 1, 1 - p.y / w.size.y * 2, 0, 1);
        o.size = (w.side / n + 0.25) * w.scale * (1 - 0.45 * smoothstep(0.0, 0.5, t));
        o.color = float4(colours[i]) / 255 * seen;
        return o;
    }
    fragment float4 f(Out in [[stage_in]]) { return in.color; }
    """

    override init() {
        super.init()
        let root = NSView(frame: NSRect(origin: .zero, size: Self.size)), v = MTKView(frame: root.bounds, device: MTLCreateSystemDefaultDevice())
        root.wantsLayer = true
        panel.setContentSize(Self.size)
        v.colorPixelFormat = .bgra8Unorm; v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); v.layer?.isOpaque = false
        (v.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        v.preferredFramesPerSecond = 120; v.isPaused = true; v.isHidden = true; v.delegate = self
        root.addSubview(v); dust = v
        if let device = v.device {
            queue = device.makeCommandQueue()
            let format = v.colorPixelFormat
            // Compiling takes a while, and nobody is to wait for it.
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in do {
                let lib = try device.makeLibrary(source: Self.shader, options: nil), d = MTLRenderPipelineDescriptor(), c = d.colorAttachments[0]!
                d.vertexFunction = lib.makeFunction(name: "v"); d.fragmentFunction = lib.makeFunction(name: "f")
                c.pixelFormat = format; c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                let made = try device.makeRenderPipelineState(descriptor: d)
                DispatchQueue.main.async { self?.pipe = made }
            } catch { NSLog("Padjust: \(error)") } }
        }
        icon.contentsGravity = .resizeAspect; icon.contentsScale = 2
        icon.shadowOpacity = 0.35; icon.shadowRadius = 10; icon.shadowOffset = CGSize(width: 0, height: -5)
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold), wide = ceil((Text.letGo.string as NSString).size(withAttributes: [.font: font]).width)
        pill.bounds = CGRect(x: 0, y: 0, width: wide + 26, height: 26); pill.cornerRadius = 13; pill.backgroundColor = CGColor(gray: 0, alpha: 0.62); pill.opacity = 0
        word.string = Text.letGo.string; word.font = font; word.fontSize = 12; word.contentsScale = 2; word.alignmentMode = .center
        word.foregroundColor = CGColor(gray: 1, alpha: 1); word.frame = CGRect(x: 0, y: 5, width: pill.bounds.width, height: 16)
        pill.addSublayer(word)
        root.layer?.addSublayer(icon); root.layer?.addSublayer(pill)
        panel.contentView = root
    }

    /// `at` is the middle of the icon in the row, on the screen.
    func take(_ picture: Any?, at: CGPoint) {
        away?.cancel(); began = nil; armed = false
        dust?.isPaused = true; dust?.isHidden = true
        CATransaction.begin(); CATransaction.setDisableActions(true)
        icon.removeAllAnimations(); icon.contents = picture; icon.isHidden = false; pill.opacity = 0
        CATransaction.commit()
        panel.setFrame(NSRect(x: at.x - Self.size.width / 2, y: at.y + Self.top - Self.size.height, width: Self.size.width, height: Self.size.height), display: false)
        pull(0)
        panel.alphaValue = 1
        Above.show(panel)
    }

    /// 0 in the row, 1 far enough.
    func pull(_ p: CGFloat) {
        let far = p < 1 ? p : 1 + 0.16 * (1 - exp(-(p - 1) * 2)), side = SwitcherLayer.icon + (Self.side - SwitcherLayer.icon) * min(1, far)
        center = CGPoint(x: Self.size.width / 2, y: Self.top + 104 * far)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        icon.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        icon.position = CGPoint(x: center.x, y: Self.size.height - center.y)
        pill.position = CGPoint(x: center.x, y: Self.size.height - center.y - Self.side / 2 - 26)
        CATransaction.commit()
        guard armed != (p >= 1) else { return }
        armed = p >= 1
        pill.opacity = armed ? 1 : 0
        if armed, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let shake = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            shake.values = [0, 0.045, 0, -0.045, 0]; shake.duration = 0.22; shake.repeatCount = .infinity
            icon.add(shake, forKey: "shake")
        } else { icon.removeAnimation(forKey: "shake") }
    }

    /// The finger has brought it back itself.
    func rest() { pull(0); away?.cancel(); panel.orderOut(nil) }

    /// Let go too early: it springs back into the row.
    func back(_ there: @escaping () -> Void) {
        let from = (icon.position, icon.bounds)
        pull(0)
        for (key, old) in [("position", from.0 as Any), ("bounds", from.1 as Any)] {
            let a = CASpringAnimation(keyPath: key)
            a.mass = 1; a.stiffness = 420; a.damping = 32; a.fromValue = old; a.duration = 0.32
            icon.add(a, forKey: key)
        }
        away?.cancel()
        let w = DispatchWorkItem { [self] in there(); panel.orderOut(nil) }
        away = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func fall(_ picture: NSImage) {
        icon.removeAnimation(forKey: "shake"); pill.opacity = 0; armed = false
        let n = Self.n
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, pipe != nil, let dust, let c = Crisp.draw(picture, n), let data = c.data else { return leave(after: 0) }
        var rows = Data()
        for y in 0..<n { rows.append(Data(bytes: data + y * c.bytesPerRow, count: n * 4)) }
        colours = rows.withUnsafeBytes { dust.device?.makeBuffer(bytes: $0.baseAddress!, length: n * n * 4, options: .storageModeShared) }
        began = CACurrentMediaTime()
        dust.isHidden = false; dust.isPaused = false
        leave(after: 1.05)
    }

    private func leave(after t: Double) {
        let w = DispatchWorkItem { [self] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.14; panel.animator().alphaValue = 0 }, completionHandler: { [self] in
                guard panel.alphaValue == 0 else { return }
                panel.orderOut(nil); dust?.isPaused = true; dust?.isHidden = true; colours = nil; began = nil
            })
        }
        away = w
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in v: MTKView) {
        guard let began, let pipe, let colours, let pass = v.currentRenderPassDescriptor, let d = v.currentDrawable, let b = queue?.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: pass) else { return }
        var w = View(size: SIMD2(Float(Self.size.width), Float(Self.size.height)), center: SIMD2(Float(center.x), Float(center.y)), side: Float(Self.side),
                     time: Float(CACurrentMediaTime() - began), scale: Float(v.drawableSize.width / Self.size.width), count: Float(Self.n))
        e.setRenderPipelineState(pipe)
        e.setVertexBuffer(colours, offset: 0, index: 0)
        e.setVertexBytes(&w, length: MemoryLayout<View>.stride, index: 1)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.n * Self.n)
        e.endEncoding()
        b.present(d); b.commit()
        // The dust lies exactly over it by now.
        if !icon.isHidden { DispatchQueue.main.async { [self] in CATransaction.begin(); CATransaction.setDisableActions(true); icon.isHidden = self.began != nil; CATransaction.commit() } }
    }
}
