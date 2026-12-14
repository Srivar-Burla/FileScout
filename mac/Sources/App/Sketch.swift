import AppKit
import QuartzCore

// File Scout's line figures: small isometric drawings for empty states that
// answer the pointer. They follow Linework's figure rules (rounded corners, a
// bright outline with one dim crease inside, no words in the drawing, motion
// only while the pointer moves something, rest pose is the picture).
//
// A figure is drawn in a 400 x 320 box, y down, and scaled to its view. Solids
// are filled with the page colour and painted back to front, so nearer ones
// cover farther ones without any hidden-line work.

/// A point on a rounded outline in a plane, with its outward normal.
struct Edge2 { var x: Double; var y: Double; var nx: Double; var ny: Double }

@inline(__always) func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

/// The 2:1 isometric view: the ground turned 45 degrees, z up.
struct Iso {
    var S = 1.0, ox = 0.0, oy = 0.0
    static let c = 0.5.squareRoot()          // cos 45
    static let lean = 0.5                     // how much the ground is squashed
    static let rise = 0.75.squareRoot()       // how much a unit of height lifts

    func p(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        let a = (x - y) * Iso.c
        let b = (x + y) * Iso.c * Iso.lean - z * Iso.rise
        return pt(ox + S * a, oy + S * b)
    }

    /// The point of the plane at height z under a screen point.
    func ground(_ sx: Double, _ sy: Double, z: Double = 0) -> (Double, Double) {
        let a = (sx - ox) / S / Iso.c
        let b = ((sy - oy) / S + z * Iso.rise) / (Iso.c * Iso.lean)
        return ((a + b) / 2, (b - a) / 2)
    }

    /// Picks the scale and offset so that every point fits a 300 x 236 frame
    /// centred a little above the middle of the box.
    mutating func frame(_ pts: [(Double, Double, Double)]) {
        S = 1; ox = 0; oy = 0
        var x0 = Double.infinity, x1 = -Double.infinity, y0 = Double.infinity, y1 = -Double.infinity
        for q in pts {
            let s = p(q.0, q.1, q.2)
            x0 = min(x0, Double(s.x)); x1 = max(x1, Double(s.x)); y0 = min(y0, Double(s.y)); y1 = max(y1, Double(s.y))
        }
        S = min(300 / max(1, x1 - x0), 236 / max(1, y1 - y0))
        ox = 200 - S * (x0 + x1) / 2
        oy = 166 - S * (y0 + y1) / 2
    }
}

enum Outline {
    /// A rounded rectangle, `n` steps per corner, counter-clockwise from the +x side.
    static func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ r0: Double, _ n: Int = 5) -> [Edge2] {
        let r = max(0, min(r0, (x1 - x0) / 2, (y1 - y0) / 2))
        let corners = [(x1 - r, y1 - r, 0.0), (x0 + r, y1 - r, 0.5), (x0 + r, y0 + r, 1.0), (x1 - r, y0 + r, 1.5)]
        var out = [Edge2]()
        for (cx, cy, start) in corners {
            for i in 0...n {
                let a = (start + 0.5 * Double(i) / Double(n)) * .pi
                out.append(Edge2(x: cx + r * cos(a), y: cy + r * sin(a), nx: cos(a), ny: sin(a)))
            }
        }
        return out
    }

    static func circle(_ r: Double, _ n: Int = 48, cx: Double = 0, cy: Double = 0) -> [Edge2] {
        (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            return Edge2(x: cx + r * cos(a), y: cy + r * sin(a), nx: cos(a), ny: sin(a))
        }
    }

    /// Rounds each corner of a polygon by `r` (or less where an edge is short).
    static func rounded(_ poly: [(Double, Double)], _ r: Double, _ n: Int = 5) -> [Edge2] {
        let m = poly.count
        var out = [Edge2]()
        for i in 0..<m {
            let a = poly[(i + m - 1) % m], b = poly[i], c = poly[(i + 1) % m]
            let la = hypot(a.0 - b.0, a.1 - b.1), lc = hypot(c.0 - b.0, c.1 - b.1)
            let t = min(r, la / 2, lc / 2)
            let s = (b.0 + (a.0 - b.0) / la * t, b.1 + (a.1 - b.1) / la * t)
            let e = (b.0 + (c.0 - b.0) / lc * t, b.1 + (c.1 - b.1) / lc * t)
            for k in 0...n {
                let u = Double(k) / Double(n), w = 1 - u
                let x = w * w * s.0 + 2 * w * u * b.0 + u * u * e.0
                let y = w * w * s.1 + 2 * w * u * b.1 + u * u * e.1
                out.append(Edge2(x: x, y: y, nx: 0, ny: 0))
            }
        }
        // Normals from the neighbours, pointing out of a counter-clockwise outline.
        let k = out.count
        for i in 0..<k {
            let p = out[(i + k - 1) % k], q = out[(i + 1) % k]
            let dx = q.x - p.x, dy = q.y - p.y, l = max(1e-9, hypot(dx, dy))
            out[i].nx = dy / l; out[i].ny = -dx / l
        }
        return out
    }

    static func inset(_ e: [Edge2], _ d: Double) -> [Edge2] {
        e.map { Edge2(x: $0.x - $0.nx * d, y: $0.y - $0.ny * d, nx: $0.nx, ny: $0.ny) }
    }

    /// The longest unbroken stretch of the outline that passes `keep`, in order.
    static func stretch(_ e: [Edge2], _ keep: (Edge2) -> Bool) -> [Edge2] {
        let n = e.count
        guard let start = (0..<n).first(where: { keep(e[$0]) && !keep(e[($0 + n - 1) % n]) }) else {
            return e.allSatisfy(keep) ? e : []
        }
        var out = [Edge2](), i = start
        while out.count < n && keep(e[i % n]) { out.append(e[i % n]); i += 1 }
        return out
    }
}

/// The convex hull of screen points (monotone chain).
func convexHull(_ input: [CGPoint]) -> [CGPoint] {
    let p = input.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    guard p.count > 2 else { return p }
    func turn(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
    var lower = [CGPoint](), upper = [CGPoint]()
    for q in p {
        while lower.count >= 2 && turn(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }
        lower.append(q)
    }
    for q in p.reversed() {
        while upper.count >= 2 && turn(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }
        upper.append(q)
    }
    return Array(lower.dropLast() + upper.dropLast())
}

/// A stroke or a plate in a figure.
final class Mark {
    enum Tone { case faint, mid, strong, ink }
    var lines: [[CGPoint]] = []
    var closed: [Bool] = []
    var tone: Tone
    var fill: Bool
    var dash = false
    /// Drawn in ink whatever its tone: the part that answers.
    var hot = false
    /// A filled dot instead of a stroke.
    var dot = false

    init(_ tone: Tone, fill: Bool = false, dash: Bool = false) { self.tone = tone; self.fill = fill; self.dash = dash }

    func set(_ pts: [CGPoint], closed c: Bool = true) { lines = pts.count > 1 ? [pts] : []; closed = [c] }
    func clear() { lines = []; closed = [] }
    func add(_ pts: [CGPoint], closed c: Bool = false) { guard pts.count > 1 else { return }; lines.append(pts); closed.append(c) }
}

/// A solid: its outline (filled, so it covers what is behind) and its crease.
struct Solid {
    let outline = Mark(.strong, fill: true)
    let crease = Mark(.faint)
    var marks: [Mark] { [outline, crease] }
    var hot: Bool { get { outline.hot } nonmutating set { outline.hot = newValue } }
}

/// A spring toward `target`, stepped at 240 Hz so a slow frame can't overshoot.
final class Spring {
    var x: Double, v = 0.0, target: Double
    let k: Double, c: Double
    init(_ x: Double, k: Double = 110, c: Double = 18) { self.x = x; self.target = x; self.k = k; self.c = c }
    func step(_ dt: Double) -> Bool {
        if Sketch.reduceMotion { x = target; v = 0; return false }
        let n = max(1, Int(ceil(dt * 240))), h = dt / Double(n)
        for _ in 0..<n { v += (-k * (x - target) - c * v) * h; x += v * h }
        if abs(x - target) < 0.005 && abs(v) < 0.05 { x = target; v = 0; return false }
        return true
    }
}

/// A figure: marks in paint order, its clocks, and the pointer.
class Sketch {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var iso = Iso()
    /// Back to front. A figure may reorder it as parts turn.
    var paint: [Mark] = []
    var caption = "rest" { didSet { if caption != oldValue { onCaption?(caption) } } }
    var onCaption: ((String) -> Void)?
    var label: String { "" }
    var springs: [Spring] = []

    /// Lays the marks out for the springs' current values.
    func layout() {}
    func point(_ p: CGPoint) {}
    func leave() {}

    func tick(_ dt: Double) -> Bool {
        var moving = false
        for s in springs where s.step(dt) { moving = true }
        layout()
        return moving
    }

    func mark(_ tone: Mark.Tone, fill: Bool = false, dash: Bool = false) -> Mark {
        let m = Mark(tone, fill: fill, dash: dash); paint.append(m); return m
    }
    func solid() -> Solid { let s = Solid(); paint += s.marks; return s }
    func spring(_ x: Double, k: Double = 110, c: Double = 18) -> Spring {
        let s = Spring(x, k: k, c: c); springs.append(s); return s
    }

    /// 0 far away, 1 close: how near a screen point is to `c`, between radii r0 and r1.
    func nearness(_ p: CGPoint, to c: CGPoint, r0: Double = 50, r1: Double = 200) -> Double {
        let d = hypot(Double(p.x - c.x), Double(p.y - c.y))
        return max(0, min(1, (r1 - d) / (r1 - r0)))
    }

    /// A block standing from z0 to z1 on a ground outline: hull outline, crease
    /// along the front of the inset lid.
    func block(_ s: Solid, _ e: [Edge2], z0: Double, z1: Double, lip: Double = 1.4) {
        let pts = e.map { iso.p($0.x, $0.y, z0) } + e.map { iso.p($0.x, $0.y, z1) }
        s.outline.set(convexHull(pts))
        let front = Outline.stretch(Outline.inset(e, lip)) { $0.nx + $0.ny > 0.05 }
        s.crease.set(front.map { iso.p($0.x, $0.y, z1) }, closed: false)
    }

    /// A plate standing upright: `at(u, v, w)` maps the plate's outline point (u, v)
    /// and the offset w across its thickness to the world. The crease is the lip
    /// of whichever face looks at the viewer.
    func plate(_ s: Solid, _ e: [Edge2], thick: Double, frontFacing: Bool, lip: Double = 1.2,
               at: (Double, Double, Double) -> (Double, Double, Double)) {
        func q(_ u: Double, _ v: Double, _ w: Double) -> CGPoint { let p = at(u, v, w); return iso.p(p.0, p.1, p.2) }
        s.outline.set(convexHull(e.map { q($0.x, $0.y, 0) } + e.map { q($0.x, $0.y, thick) }))
        let w = frontFacing ? thick : 0
        s.crease.set(Outline.inset(e, lip).map { q($0.x, $0.y, w) }, closed: true)
    }

    /// A round bar along a screen centre line: both sides offset by `r`, a round
    /// end at the start, open at the other end (it runs out of the picture).
    func bar(_ m: Mark, _ line: [CGPoint], r: Double) {
        let n = line.count
        guard n > 1 else { m.clear(); return }
        var left = [CGPoint](), right = [CGPoint]()
        for i in 0..<n {
            let a = line[max(0, i - 1)], b = line[min(n - 1, i + 1)]
            let dx = Double(b.x - a.x), dy = Double(b.y - a.y), l = max(1e-9, hypot(dx, dy))
            let nx = -dy / l * r, ny = dx / l * r
            left.append(pt(Double(line[i].x) + nx, Double(line[i].y) + ny))
            right.append(pt(Double(line[i].x) - nx, Double(line[i].y) - ny))
        }
        let d0x = Double(line[1].x - line[0].x), d0y = Double(line[1].y - line[0].y), l0 = max(1e-9, hypot(d0x, d0y))
        let tx = d0x / l0, ty = d0y / l0
        var cap = [CGPoint]()
        for k in 1..<8 {
            let a = Double.pi * Double(k) / 8
            let cx = Double(line[0].x) - tx * sin(a) * r + (-ty) * cos(a) * r
            let cy = Double(line[0].y) - ty * sin(a) * r + tx * cos(a) * r
            cap.append(pt(cx, cy))
        }
        m.set(Array(right.reversed()) + cap + left, closed: false)
    }
}

/// Hosts a figure: draws its rest pose at once, runs its springs only while
/// they move, and reads the pointer anywhere over the view it tracks.
final class SketchView: NSView {
    var sketch: Sketch? {
        didSet {
            sketch?.onCaption = { [weak self] c in self?.onCaption?(c) }
            setAccessibilityLabel(sketch?.label)
            sketch?.layout()
            if let s = sketch { onCaption?(s.caption) }
            needsDisplay = true
        }
    }
    var onCaption: ((String) -> Void)?
    private var timer: Timer?
    private var last = 0.0
    private var area: NSTrackingArea?
    private weak var tracked: NSView?

    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }

    var box: CGRect {
        let s = min(bounds.width / 400, bounds.height / 320)
        return CGRect(x: (bounds.width - 400 * s) / 2, y: (bounds.height - 320 * s) / 2, width: 400 * s, height: 320 * s)
    }

    func track(_ v: NSView) {
        if let a = area, let t = tracked { t.removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        v.addTrackingArea(a)
        area = a; tracked = v
    }

    override func mouseMoved(with event: NSEvent) { pointer(event) }
    override func mouseEntered(with event: NSEvent) { pointer(event) }
    override func mouseExited(with event: NSEvent) {
        guard !isHidden, let s = sketch else { return }
        s.leave(); wake()
    }

    private func pointer(_ event: NSEvent) {
        guard !isHidden, window != nil, let s = sketch else { return }
        let p = convert(event.locationInWindow, from: nil), b = box
        guard b.width > 0 else { return }
        s.point(pt(Double((p.x - b.minX) / b.width * 400), Double((p.y - b.minY) / b.height * 320)))
        wake()
    }

    func wake() {
        needsDisplay = true
        guard timer == nil, window != nil, !isHidden else { return }
        last = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.frame() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func frame() {
        let now = CACurrentMediaTime(), dt = min(0.05, max(0, now - last))
        last = now
        let moving = sketch?.tick(dt) ?? false
        needsDisplay = true
        if !moving || isHidden { stop() }
    }
    private func stop() { timer?.invalidate(); timer = nil }

    override func viewDidMoveToWindow() { if window == nil { stop() } }
    override var isHidden: Bool { didSet { if isHidden { stop() } } }

    override func draw(_ dirtyRect: NSRect) {
        guard let s = sketch, let ctx = NSGraphicsContext.current?.cgContext else { return }
        SketchView.render(s, in: ctx, box: box)
    }

    /// Draws a figure into any context: the view, or an offscreen bitmap for checks.
    static func render(_ s: Sketch, in ctx: CGContext, box: CGRect) {
        let k = box.width / 400
        ctx.saveGState()
        ctx.clip(to: box)
        ctx.translateBy(x: box.minX, y: box.minY)
        ctx.scaleBy(x: k, y: k)
        let width = 0.9 / k   // the same hairline at any size
        for m in s.paint where !m.lines.isEmpty {
            let path = CGMutablePath()
            for (i, line) in m.lines.enumerated() {
                path.addLines(between: line)
                if i < m.closed.count && m.closed[i] { path.closeSubpath() }
            }
            if m.dot {
                ctx.setFillColor((m.hot ? Theme.ink : Theme.figSoft).cgColor)
                ctx.addPath(path); ctx.fillPath()
                continue
            }
            if m.fill {
                ctx.setFillColor(Theme.bg.cgColor)
                ctx.addPath(path); ctx.fillPath()
            }
            let tone = m.hot ? Mark.Tone.ink : m.tone
            let color: NSColor
            switch tone {
            case .ink: color = Theme.ink
            case .strong: color = Theme.figStrong
            case .mid: color = Theme.fig
            case .faint: color = Theme.figSoft
            }
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: m.dash ? [1.5 / k, 3 / k] : [])
            ctx.addPath(path); ctx.strokePath()
        }
        ctx.restoreGState()
    }
}
