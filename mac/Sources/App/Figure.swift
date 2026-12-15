import AppKit

/// Linework Figures in AppKit: isometric line drawings built from boxes, which react
/// to the pointer on a spring (stiffness 190, damping 0.72) and rest when it leaves.
/// Nothing moves on a timer of its own: the spring runs only while a pose changes.

private func P(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint {
    CGPoint(x: (x - y) * 0.866, y: (x + y) * 0.5 - z)
}

enum Ink { case face, side, none }
enum Edge { case normal, hot, blue, detail }

struct Shape {
    var points: [CGPoint]
    var fill: Ink
    var edge: Edge
    var closed = true
}

private func box(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat, _ d: CGFloat, _ h: CGFloat, _ edge: Edge = .normal) -> [Shape] {
    let top = [P(x, y, z + h), P(x + w, y, z + h), P(x + w, y + d, z + h), P(x, y + d, z + h)]
    let left = [P(x, y + d, z), P(x + w, y + d, z), P(x + w, y + d, z + h), P(x, y + d, z + h)]
    let right = [P(x + w, y, z), P(x + w, y + d, z), P(x + w, y + d, z + h), P(x + w, y, z + h)]
    return [Shape(points: right, fill: .side, edge: edge), Shape(points: left, fill: .face, edge: edge), Shape(points: top, fill: .face, edge: edge)]
}
private func line(_ a: CGPoint, _ b: CGPoint, _ edge: Edge = .detail) -> Shape { Shape(points: [a, b], fill: .none, edge: edge, closed: false) }
private func quad(_ q: [CGPoint], _ edge: Edge = .normal) -> Shape { Shape(points: q, fill: .face, edge: edge) }

enum FigureKind {
    case drawer, folder, trail, emptyFolder, signpost, padlock

    var viewBox: CGRect {
        switch self {
        // Fitted to what the drawer really draws at rest (x ±8.7, y -18...3), so the
        // figure fills its box and its middle is the box's middle.
        case .drawer: return CGRect(x: -9.5, y: -19, width: 19, height: 23)
        case .folder: return CGRect(x: -15, y: -14, width: 30, height: 26)
        case .trail: return CGRect(x: -15, y: -15, width: 30, height: 27)
        case .emptyFolder: return CGRect(x: -17, y: -16, width: 34, height: 27)
        case .signpost: return CGRect(x: -17, y: -24, width: 34, height: 34)
        case .padlock: return CGRect(x: -12, y: -22, width: 24, height: 30)
        }
    }

    var rest: [CGFloat] {
        switch self {
        case .drawer: return [3, 0]
        case .folder: return [0.5, 0]
        case .trail: return [0, 0, 0]
        case .emptyFolder: return [0.35, 0]
        case .signpost: return [0.6, -0.9, 2.2]
        case .padlock: return [0, 0]
        }
    }

    /// Pose to spring toward. `p` is the pointer in 0...1 over the tracking area (y down).
    func aim(_ p: CGPoint?) -> [CGFloat] {
        guard let p = p else { return rest }
        switch self {
        case .drawer: return [3 + 4 * p.y, (p.x - 0.5) * 2]
        case .folder: return [0.5 + 0.6 * (1 - p.y), (p.x - 0.5) * 3]
        case .trail: return [0.15, 0.5, 0.85].map { c in max(0, 2.8 * (1 - abs(p.x - c) * 2)) }
        case .emptyFolder: return [0.35 + 1.0 * (1 - p.y), p.x - 0.5]
        case .signpost:
            let a = atan2(p.y - 0.5, p.x - 0.5) + 0.8
            return [a, a * 0.7 - 0.3, a * 0.45 + 1.6]
        case .padlock:
            let d = hypot(p.x - 0.5, p.y - 0.45)
            let near = max(0, 1 - d * 2.2)
            return [near * 3, near * (p.x - 0.5) * 1.6]
        }
    }

    func draw(_ v: [CGFloat]) -> [Shape] {
        var s: [Shape] = []
        switch self {
        case .drawer:
            let pull = v[0], lean = v[1]
            s += box(-6, -6, 0, 10, 8, 12)
            s.append(line(P(-6, 2, 8), P(4, 2, 8))); s.append(line(P(-6, 2, 4), P(4, 2, 4)))
            let y = 2 + pull - 6
            s += box(-5, y, 7.6, 8, 6, 3.2)
            for i in 0..<3 {
                let ty = y + 1.2 + CGFloat(i) * 1.7
                let tall: CGFloat = i == 1 ? 3.4 + abs(lean) * 0.4 : 2.3
                let x0: CGFloat = -4 + (i == 1 ? lean * 0.3 : 0)
                s.append(quad([P(x0, ty, 10.8), P(x0 + 6, ty, 10.8), P(x0 + 6, ty, 10.8 + tall), P(x0 + 1.5, ty, 10.8 + tall)], i == 1 ? .blue : .normal))
            }
        case .folder:
            let open = min(1.2, max(0, v[0])), slide = v[1]
            s += box(-7, -5, 0, 12, 9, 1.2)
            s.append(quad([P(-7, -5, 1.2), P(-2.5, -5, 1.2), P(-2.5, -5, 3.2), P(-6, -5, 3.2)]))
            let cy = -5 + 9 * cos(open), cz = 1.2 + 9 * sin(open)
            s.append(quad([P(-7, -5, 1.4), P(5, -5, 1.4), P(5, cy, cz), P(-7, cy, cz)]))
            let cx = 1 + slide, r: CGFloat = 3.2
            s.append(line(P(cx + r * 0.7, -1 + r * 0.7, 7.4), P(cx + r * 1.8, -1 + r * 1.8, 4.9), .normal))
            let ring = (0...24).map { t -> CGPoint in let k = CGFloat(t) / 24 * .pi * 2; return P(cx + r * cos(k), -1 + r * sin(k), 7.4) }
            s.append(Shape(points: ring, fill: .none, edge: .blue))
        case .trail:
            let tiles: [(CGFloat, CGFloat, CGFloat)] = [(-9, 2, 0), (-3, -2, 3), (3, -6, 6)]
            s.append(line(P(-6.5, 4, 0.9 + v[0]), P(-0.5, 0, 3.9 + v[1])))
            s.append(line(P(-0.5, 0, 3.9 + v[1]), P(5.5, -4, 6.9 + v[2])))
            for (i, t) in tiles.enumerated() {
                let z = t.2 + v[i]
                s += box(t.0, t.1, z, 5, 4, 0.9)
                s.append(quad([P(t.0, t.1 + 4, z + 0.9), P(t.0 + 2.2, t.1 + 4, z + 0.9), P(t.0 + 2.2, t.1 + 4, z + 2), P(t.0 + 0.3, t.1 + 4, z + 2)], i == 2 ? .blue : .normal))
            }
        case .emptyFolder:
            let open = min(1.45, max(0.1, v[0])), sx = v[1] * 1.5
            s += box(-8, -6, 0, 14, 11, 1)
            s.append(quad([P(-8, -6, 1), P(-3, -6, 1), P(-3, -6, 3), P(-7, -6, 3)]))
            s.append(line(P(-6, -3, 1), P(4, -3, 1))); s.append(line(P(-6, 0, 1), P(4, 0, 1))); s.append(line(P(-6, 3, 1), P(1, 3, 1)))
            let cy = -6 + 11 * cos(open), cz = 1 + 11 * sin(open)
            s.append(quad([P(-8, -6, 1.2), P(6, -6, 1.2), P(6 + sx, cy, cz), P(-8 + sx, cy, cz)], .hot))
        case .signpost:
            s += box(-4, -4, 0, 8, 8, 0.8)
            s += box(-0.6, -0.6, 0.8, 1.2, 1.2, 20)
            for (i, t) in v.enumerated() {
                let z = 17 - CGFloat(i) * 4.5, L = 8 - CGFloat(i), c = cos(t), n = sin(t)
                s.append(quad([P(c * 0.8, n * 0.8, z), P(c * L, n * L, z), P(c * (L + 1.6), n * (L + 1.6), z - 1.2),
                               P(c * L, n * L, z - 2.4), P(c * 0.8, n * 0.8, z - 2.4)], i == 0 ? .hot : .normal))
            }
        case .padlock:
            let lift = v[0], swing = v[1]
            // Shackle: a U in the x/z plane, rising and swinging about its right leg.
            let base: CGFloat = 10, r: CGFloat = 3.2, leg: CGFloat = 3
            var u: [CGPoint] = []
            let left = -r + swing
            u.append(P(left, 0, base + (swing != 0 ? lift : lift)))
            u.append(P(left, 0, base + leg + lift))
            for k in 0...12 {
                let a = CGFloat.pi - CGFloat(k) / 12 * .pi
                u.append(P(r * cos(a) + (swing * (1 - CGFloat(k) / 12)), 0, base + leg + lift + r * sin(a)))
            }
            u.append(P(r, 0, base + leg + lift))
            u.append(P(r, 0, base))
            s.append(Shape(points: u, fill: .none, edge: .hot, closed: false))
            s += box(-5, -2.5, 0, 10, 5, 10)
            s.append(line(P(0, 2.5, 6), P(0, 2.5, 3.5)))
        }
        return s
    }
}

final class FigureView: NSView {
    var kind: FigureKind { didSet { pose = kind.rest; vel = pose.map { _ in 0 }; target = pose; needsDisplay = true } }
    private var pose: [CGFloat]
    private var vel: [CGFloat]
    private var target: [CGFloat]
    private var timer: Timer?
    private weak var zone: NSView?
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(_ kind: FigureKind) {
        self.kind = kind
        pose = kind.rest; vel = kind.rest.map { _ in 0 }; target = kind.rest
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// The figure listens to the pointer over `view` (its card or empty state).
    func track(_ view: NSView) {
        zone = view
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        guard let z = zone else { return }
        let p = z.convert(event.locationInWindow, from: nil)
        let b = z.bounds
        guard b.width > 0, b.height > 0 else { return }
        let x = (p.x - b.minX) / b.width
        let y = z.isFlipped ? (p.y - b.minY) / b.height : 1 - (p.y - b.minY) / b.height
        aim(kind.aim(CGPoint(x: x, y: y)))
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { aim(kind.aim(nil)) }

    func aim(_ t: [CGFloat]) {
        target = t
        if reduceMotion { pose = t; needsDisplay = true; return }
        if timer == nil {
            let tm = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
            RunLoop.main.add(tm, forMode: .common)
            timer = tm
        }
    }

    private func step() {
        let k: CGFloat = 190, c: CGFloat = 2 * sqrt(k) * 0.72, dt: CGFloat = 1.0 / 60
        var moving = false
        for i in pose.indices {
            vel[i] += (k * (target[i] - pose[i]) - c * vel[i]) * dt
            pose[i] += vel[i] * dt
            if abs(vel[i]) > 0.002 || abs(target[i] - pose[i]) > 0.002 { moving = true }
        }
        needsDisplay = true
        if !moving { timer?.invalidate(); timer = nil }
    }

    override func viewDidMoveToWindow() {
        if window == nil { timer?.invalidate(); timer = nil }
    }

    override func draw(_ dirtyRect: NSRect) {
        let vb = kind.viewBox
        let scale = min(bounds.width / vb.width, bounds.height / vb.height)
        let ox = bounds.midX - vb.midX * scale, oy = bounds.midY - vb.midY * scale
        let stroke = max(0.9, 0.9 * scale / 6)
        for shape in kind.draw(pose) {
            let path = NSBezierPath()
            for (i, pt) in shape.points.enumerated() {
                let q = NSPoint(x: ox + pt.x * scale, y: oy + pt.y * scale)
                if i == 0 { path.move(to: q) } else { path.line(to: q) }
            }
            if shape.closed { path.close() }
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            switch shape.fill {
            case .face: Theme.surface.setFill(); path.fill()
            case .side: Theme.figSoft.setFill(); path.fill()
            case .none: break
            }
            switch shape.edge {
            case .normal: Theme.figStrong.setStroke(); path.lineWidth = stroke
            case .hot: Theme.inkMuted.setStroke(); path.lineWidth = stroke
            case .blue: Theme.focus.setStroke(); path.lineWidth = stroke * 1.25
            case .detail: Theme.fig.setStroke(); path.lineWidth = stroke
            }
            path.stroke()
        }
    }
}
