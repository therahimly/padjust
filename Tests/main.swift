import Foundation
var fails = 0
func run(_ p: Protection, _ pts: [(Float, Float, Double)], major: Float = 9, second: Int? = nil) -> [EdgeGesture.Event] {
    let g = EdgeGesture(); g.protection = p; var e: [EdgeGesture.Event] = []
    for (i, q) in pts.enumerated() { var t = [Touch(id: 1, x: q.0, y: q.1, major: major)]; if let s = second, i >= s { t.append(Touch(id: 2, x: 0.6, y: 0.5)) }
        if let v = g.update(t, time: q.2) { e.append(v) } }
    if let v = g.update([], time: 99) { e.append(v) }; return e }
func check(_ n: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", n); if !ok { fails += 1 } }
func slide(_ x: Float, hold: Double = 0, to: Float = 0.8, drift: Float = 0) -> [(Float, Float, Double)] {
    var r: [(Float, Float, Double)] = [(x, 0.3, 0)]; if hold > 0 { for i in 1...20 { r.append((x, 0.3, hold * Double(i) / 20)) } }
    for i in 1...50 { let k = Float(i) / 50; r.append((x - drift * k, 0.3 + (to - 0.3) * k, hold + Double(i) * 0.01)) }; return r }
for p in [Protection.light, .normal, .fnKey] { let e = run(p, slide(0.98)); check("\(p): straight slide works", e.first == .began(.right) && e.last == .ended) }
check("left edge works", run(.normal, slide(0.02)).first == .began(.left))
check("natural drift still works", run(.normal, slide(0.98, drift: 0.03)).first == .began(.right))
check("normal: starts 5% in, ignored", run(.normal, slide(0.95)).isEmpty)
check("normal: small 5% twitch ignored", run(.normal, slide(0.98, to: 0.35)).isEmpty)
check("diagonal pointer move ignored", run(.normal, slide(0.98, drift: 0.4)).isEmpty)
check("palm ignored", run(.normal, slide(0.98), major: 20).isEmpty)
check("two-finger scroll from the edge ignored", run(.normal, slide(0.98), second: 3).isEmpty)
check("strong: quick swipe ignored", run(.strong, slide(0.98)).isEmpty)
check("strong: rest then slide works", run(.strong, slide(0.98, hold: 0.25)).first == .began(.right))
let w = run(.normal, slide(0.98) + [(0.7, 0.8, 1), (0.7, 0.2, 1.1)]); check("wandering inward stops it", w.filter { $0 == .ended }.count == 1 && w.last == .ended)

func hasDouble(_ e: [EdgeGesture.Event]) -> Bool { e.contains { if case .doubleTap = $0 { return true }; return false } }
// (edge x, down time, length, movement)
func taps(_ p: Protection, _ list: [(Float, Double, Double, Float)]) -> [EdgeGesture.Event] {
    let g = EdgeGesture(); g.protection = p; var e: [EdgeGesture.Event] = []
    for (x, at, len, move) in list { for i in 0...4 { let k = Double(i) / 4; if let v = g.update([Touch(id: 1, x: x, y: 0.5 + move * Float(k), major: 9)], time: at + len * k) { e.append(v) } }
        if let v = g.update([], time: at + len + 0.008) { e.append(v) } }
    return e }
for p in [Protection.normal, .strong] { check("\(p): double tap on right edge", taps(p, [(0.98, 0, 0.08, 0), (0.98, 0.2, 0.08, 0)]) == [.doubleTap(.right)]) }
check("single tap does nothing", !hasDouble(taps(.normal, [(0.98, 0, 0.08, 0)])))
check("two slow taps do nothing", !hasDouble(taps(.normal, [(0.98, 0, 0.08, 0), (0.98, 0.8, 0.08, 0)])))
check("two long presses do nothing", !hasDouble(taps(.normal, [(0.98, 0, 0.4, 0), (0.98, 0.5, 0.4, 0)])))
check("taps on different edges do nothing", !hasDouble(taps(.normal, [(0.98, 0, 0.08, 0), (0.02, 0.2, 0.08, 0)])))
check("double tap in the middle does nothing", !hasDouble(taps(.normal, [(0.5, 0, 0.08, 0), (0.5, 0.2, 0.08, 0)])))
check("three taps toggle once", taps(.normal, [(0.98, 0, 0.06, 0), (0.98, 0.15, 0.06, 0), (0.98, 0.3, 0.06, 0)]).filter { $0 == .doubleTap(.right) }.count == 1)
check("quick slides are not taps", !taps(.normal, [(0.98, 0, 0.1, 0.2), (0.98, 0.2, 0.1, 0.2)]).contains(.doubleTap(.right)))

// top and bottom
func pad(_ pts: [(Float, Float, Double)], top: Bool = true, major: Float = 9) -> [EdgeGesture.Event] {     // y < 0 lifts the finger
    let g = EdgeGesture(); g.topEnabled = top; g.bottomEnabled = true; var e: [EdgeGesture.Event] = []
    for q in pts { if let v = g.update(q.1 < 0 ? [] : [Touch(id: 1, x: q.0, y: q.1, major: major)], time: q.2) { e.append(v) } }
    if let v = g.update([], time: 99) { e.append(v) }; return e }
func across(_ y: Float, from a: Float, to b: Float, hold: Double = 0) -> [(Float, Float, Double)] {
    (hold > 0 ? (0...10).map { (a, y, hold * Double($0) / 10) } : []) + (0...50).map { (a + (b - a) * Float($0) / 50, y, hold + 0.001 + Double($0) * 0.01) } }
func tapAt(_ x: Float, _ t: Double) -> [(Float, Float, Double)] { [(x, 0.98, t), (x, 0.98, t + 0.07), (x, -1, t + 0.08)] }
func total(_ e: [EdgeGesture.Event]) -> Float { e.reduce(0) { if case .moved(_, let d) = $1 { return $0 + d }; return $0 } }
let fwd = pad(across(0.98, from: 0.3, to: 0.8)), bwd = pad(across(0.98, from: 0.8, to: 0.3))
check("top: slide right goes forward", fwd.first == .began(.top) && total(fwd) > 0.4)
check("top: slide left goes back", bwd.first == .began(.top) && total(bwd) < -0.4)
check("top: taps do nothing", pad(tapAt(0.8, 0) + tapAt(0.8, 0.2)).isEmpty)
check("slow double tap on the side", taps(.normal, [(0.98, 0, 0.24, 0), (0.98, 0.4, 0.24, 0)]) == [.doubleTap(.right)])
check("top: switched off in the menu", pad(across(0.98, from: 0.3, to: 0.8), top: false).isEmpty)
check("top: moving down from it is ignored", pad((0...30).map { (0.5, 0.98 - Float($0) * 0.02, Double($0) * 0.01) }).isEmpty)
check("bottom: plain swipe works", pad(across(0.02, from: 0.3, to: 0.8)).first == .began(.bottom))
check("bottom: flat thumb works", pad(across(0.08, from: 0.3, to: 0.6), major: 19).first == .began(.bottom))
check("bottom: palm ignored", pad(across(0.02, from: 0.3, to: 0.8), major: 30).isEmpty)
check("bottom: resting thumb shifting a little ignored", pad(across(0.02, from: 0.5, to: 0.55)).isEmpty)
func line(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ d: Double) -> [(Float, Float, Double)] {
    var r: [(Float, Float, Double)] = []
    for i in 0...40 { let k = Float(i) / 40; r.append((x0 + (x1 - x0) * k, y0 + (y1 - y0) * k, d * Double(k))) }
    return r }
check("bottom: moving up into the pad ignored", pad(line(0.5, 0.02, 0.6, 0.6, 0.3)).isEmpty)
// measured on the real trackpad; both used to be missed
check("measured: slanted top slide", pad(line(0.475, 0.951, 0.626, 0.994, 0.57)).first == .began(.top))
check("bottom: hold, then slide works", pad(across(0.02, from: 0.3, to: 0.8, hold: 0.25)).first == .began(.bottom))
check("bottom: taps do nothing", pad([(0.5, 0.02, 0), (0.5, 0.02, 0.07), (0.5, -1, 0.08)]).isEmpty)
check("corner belongs to the side", pad([(0.98, 0.98, 0)] + (1...40).map { (0.98, 0.98 - Float($0) * 0.02, Double($0) * 0.01) }).first == .began(.right))

// pulling an app out of the row
func pulls(_ on: Bool, _ pts: [(Float, Float, Double)]) -> [EdgeGesture.Event] {
    let g = EdgeGesture(); g.topEnabled = true; g.pullEnabled = on; var e: [EdgeGesture.Event] = []
    for q in pts { if let v = g.update([Touch(id: 1, x: q.0, y: q.1, major: 9)], time: q.2) { e.append(v) } }
    if let v = g.update([], time: 99) { e.append(v) }; return e }
func most(_ e: [EdgeGesture.Event]) -> Float { e.reduce(0) { if case .pulled(let p) = $1 { return max($0, p) }; return $0 } }
let along = line(0.3, 0.98, 0.5, 0.98, 0.4), down = line(0.5, 0.98, 0.52, 0.5, 0.4).map { ($0.0, $0.1, $0.2 + 0.41) }, up = line(0.52, 0.5, 0.5, 0.98, 0.4).map { ($0.0, $0.1, $0.2 + 0.82) }
let went = pulls(true, along + down), back = pulls(true, along + down + up)
check("pull: down from the row reaches the end", most(went) >= 1 && went.last == .ended)
check("pull: the choice does not move on the way down", abs(total(went) - total(pulls(true, along))) < 0.02)
check("pull: back up returns to the row", back.dropLast().last == .pulled(0) || { if case .moved = back.dropLast().last { return true }; return false }())
check("pull: off, leaving the edge stops the choice", most(pulls(false, along + down)) == 0 && pulls(false, along + down).filter { $0 == .ended }.count == 1)
check("pull: a sloppy slide along the edge does not pull", most(pulls(true, line(0.3, 0.98, 0.8, 0.89, 0.5))) == 0)

// choosing an app
/// Slides `d` at `speed` widths a second in 8 ms frames, like the trackpad, then lifts.
func slide(_ p: inout Picker, _ d: Float, _ speed: Float, _ now: inout Double) {
    let frames = max(1, Int(abs(d) / speed / 0.008))
    for _ in 0..<frames { now += 0.008; _ = p.move(d / Float(frames), time: now) } }
func pick(_ count: Int, from x: Float = 0.3, _ moves: [(Float, Float)], hold: Double = 0.2) -> Int {
    var p = Picker(count: count, from: x), now = 0.0
    for (d, s) in moves { slide(&p, d, s, &now); now += 0.05 }
    return p.final(at: now - 0.05 + hold) }
check("picker: tiny wobble changes nothing", pick(6, [(0.015, 0.2), (-0.025, 0.2), (0.02, 0.2)]) == 0)
check("picker: short slide picks the next app", pick(6, [(0.04, 0.3)]) == 1)
check("picker: quick flick with immediate lift counts", pick(6, [(0.05, 1)], hold: 0.008) >= 1)
check("picker: wobble after a step keeps it", pick(6, [(0.04, 0.3), (-0.03, 0.2), (0.03, 0.2)]) == 1)
check("picker: left of the first stays there", pick(6, [(-0.3, 0.5)]) == 0)
check("picker: right of the last stays there", pick(4, [(0.6, 0.5)]) == 3)
check("picker: turning back at the end responds at once", pick(4, [(0.6, 0.5), (-0.06, 0.3)]) == 2)
for (n, x) in [(6, Float(0.5)), (10, 0.5), (14, 0.4), (6, 0.75), (8, 0.7)] {
    check("picker: last of \(n) reached in one slide from \(x)", pick(n, from: x, [(0.96 - x, 0.4)]) == n - 1) }
check("picker: every app can be picked by a slow slide", (1..<8).allSatisfy { k in pick(8, [(0.0275 + Float(k - 1) * 0.055 + 0.02, 0.3)]) == k })
var roll = Picker(count: 6), clock = 0.0
slide(&roll, 0.0275 + 0.053, 0.3, &clock); clock += 0.3
let held = roll.chosen; _ = roll.move(0.006, time: clock)
check("picker: roll while lifting is ignored", held == 1 && roll.chosen == 2 && roll.final(at: clock + 0.02) == 1)
// languages
for (code, words) in Text.table { check("\(code): every text is there", words.count == Text.allCases.count && !words.contains("") && words[Text.offIn.rawValue].contains("%@")) }
for (mac, menu, shown) in [("en-AZ", "en", "Display"), ("az-AZ", "az", "Parlaqlıq"), ("tr-TR", "tr", "Ekran"), ("de-DE", "de", "Display"), ("ru-RU", "ru", "Дисплей"), ("ja-JP", "ja", "ディスプレイ"),
    ("pt-BR", "pt", "Tela"), ("zh-Hans-CN", "zh-Hans", "显示器"), ("sv-SE", "en", "Skärm")] {
    let title = Text.apple("Display", "Display", .display, wanted: [mac, "az-AZ"]), key = Text.apple("KeyboardBrightness", "Keyboard Brightness", .keyboard, wanted: [mac, "az-AZ"])
    print("    ", mac, "|", title, "|", key)
    check("\(mac): menu in \(menu), panel says \(shown)", Text.pick(Array(Text.table.keys), [mac, "az-AZ"]) == menu && title == shown) }
print("failures:", fails)
exit(fails == 0 ? 0 : 1)
