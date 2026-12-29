import AppKit
// The page the disk image opens on: the name and a line from the app to where it goes. background.swift <Lettering.swift> <out> <scale>
let a = CommandLine.arguments, scale = CGFloat(Double(a[3])!), W = 640.0, H = 420.0
let c = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
c.scaleBy(x: scale, y: scale)
c.setFillColor(rgb(0.965, 0.945, 0.935)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
// The app's grains, brighter where its surface swells.
for i in 0...53 { for j in 0...35 {
    let x = Double(i) * 12 + 2, y = Double(j) * 12, s = sin(x * 0.014 + 1.1 + y * 0.006) + cos(y * 0.02 - 0.8 + x * 0.007)
    let q = pow(abs(x - W / 2) / 330, 3) + pow(abs(y - H / 2) / 215, 3), k = max(0, min(1, (q - 0.35) * 1.3)) * (0.55 + 0.25 * s)
    if k > 0.02 { let r = 1.1 + 0.3 * s; c.setFillColor(rgb(0.83, 0.56, 0.47, k * 0.75)); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
} }
let text = try! String(contentsOfFile: a[1], encoding: .utf8), body = text[text.range(of: "lines: [[Double]] = [")!.upperBound..<text.range(of: "// MARK: The hand")!.lowerBound]
let lines = body.split(separator: "]").map { $0.split(whereSeparator: { !"-0123456789.".contains($0) }).compactMap { Double($0) } }.filter { $0.count > 8 }
let k = 0.2; func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: W / 2 + (x - 478) * k, y: H - 78 - (y + 46) * k) }
c.setStrokeColor(rgb(0.16, 0.14, 0.14)); c.setFillColor(rgb(0.16, 0.14, 0.14)); c.setLineWidth(24 * k); c.setLineCap(.round); c.setLineJoin(.round)
for l in lines { c.beginPath(); for i in stride(from: 0, to: l.count - 1, by: 2) { i == 0 ? c.move(to: at(l[0], l[1])) : c.addLine(to: at(l[i], l[i + 1])) }; c.strokePath() }
let d = at(611.8, -166), r = 15 * k; c.fillEllipse(in: CGRect(x: d.x - r, y: d.y - r, width: 2 * r, height: 2 * r))
// The way: a stroke by the same hand.
c.setStrokeColor(rgb(0.80, 0.50, 0.41)); c.setLineWidth(5); let y = H - 232.0
c.beginPath(); c.move(to: CGPoint(x: 272, y: y - 4)); c.addCurve(to: CGPoint(x: 366, y: y), control1: CGPoint(x: 300, y: y + 12), control2: CGPoint(x: 335, y: y + 10))
c.move(to: CGPoint(x: 352, y: y + 14)); c.addLine(to: CGPoint(x: 367, y: y)); c.addLine(to: CGPoint(x: 350, y: y - 11)); c.strokePath()
let rep = NSBitmapImageRep(cgImage: c.makeImage()!); rep.size = NSSize(width: W, height: H)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
