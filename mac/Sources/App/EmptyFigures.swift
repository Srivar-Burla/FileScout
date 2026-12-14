import AppKit

// File Scout's own figures for its six empty states. Each one rests in a pose
// that already says what happened, and gives one small answer to the pointer.

enum EmptyKind: CaseIterable {
    case noMatches, empty, denied, missing, unplugged, allHidden, noFavorites

    func make() -> Sketch {
        switch self {
        case .noMatches: return LampSketch()
        case .empty: return FolderSketch()
        case .denied: return CrateSketch()
        case .missing: return SignpostSketch()
        case .unplugged: return DriveSketch()
        case .allHidden: return ScreenSketch()
        case .noFavorites: return ShelfSketch()
        }
    }
}

private func smooth(_ t: Double) -> Double { let u = max(0, min(1, t)); return u * u * (3 - 2 * u) }
private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// A screen circle of radius r around c.
private func screenCircle(_ c: CGPoint, _ r: Double, _ n: Int = 32) -> [CGPoint] {
    (0..<n).map { i in
        let a = Double(i) / Double(n) * 2 * .pi
        return pt(Double(c.x) + r * cos(a), Double(c.y) + r * sin(a))
    }
}

// MARK: No matches: a lamp whose beam searches an empty floor.

final class LampSketch: Sketch {
    override var label: String { "A desk lamp lighting an empty floor" }
    private let lamp = (-30.0, -26.0), headZ = 66.0, spotR = 14.0, reach = 40.0
    private let floor: Solid, beam: Mark, spot: Mark, base: Solid, post: Solid, head: Solid, mouth: Mark
    private var sx: Spring!, sy: Spring!
    private let rest = (14.0, 16.0)

    override init() {
        floor = Solid(); beam = Mark(.faint); spot = Mark(.strong); base = Solid(); post = Solid(); head = Solid(); mouth = Mark(.mid, fill: true)
        super.init()
        paint = floor.marks + [beam, spot] + base.marks + post.marks + head.marks + [mouth]
        sx = spring(rest.0); sy = spring(rest.1)
        var ext: [(Double, Double, Double)] = [(-52, -46, -3), (52, -46, -3), (-52, 46, -3), (52, 46, -3)]
        ext.append((lamp.0, lamp.1, headZ + 8))
        iso.frame(ext)
        block(floor, Outline.rect(-52, -46, 52, 46, 9), z0: -3, z1: 0)
        block(base, Outline.circle(13, cx: lamp.0, cy: lamp.1), z0: 0, z1: 4)
        block(post, Outline.circle(2, 16, cx: lamp.0, cy: lamp.1), z0: 4, z1: headZ - 4, lip: 0.6)
        post.crease.clear()
        layout()
    }

    override func layout() {
        let spotRing = Outline.circle(spotR, 40, cx: sx.x, cy: sy.x).map { iso.p($0.x, $0.y, 0) }
        spot.set(spotRing)
        let h = (lamp.0, lamp.1, headZ)
        var d = (sx.x - h.0, sy.x - h.1, 0 - h.2)
        let l = max(1e-9, (d.0 * d.0 + d.1 * d.1 + d.2 * d.2).squareRoot())
        d = (d.0 / l, d.1 / l, d.2 / l)
        let hc = iso.p(h.0, h.1, h.2)
        let m = iso.p(h.0 + d.0 * 9, h.1 + d.1 * 9, h.2 + d.2 * 9)
        // The shade: a short cone from the joint to its mouth, the mouth's rim as the crease.
        head.outline.set(convexHull(screenCircle(hc, 2.6 * iso.S) + screenCircle(m, 6.5 * iso.S)))
        head.crease.clear()
        mouth.set(screenCircle(m, 6.5 * iso.S, 28))
        beam.set(convexHull([m] + spotRing))
    }

    override func point(_ p: CGPoint) {
        var (x, y) = iso.ground(Double(p.x), Double(p.y))
        let r = hypot(x, y)
        if r > reach { x *= reach / r; y *= reach / r }
        sx.target = x; sy.target = y
        mouth.hot = true; spot.hot = true
        caption = "searching · 0 found"
    }
    override func leave() {
        sx.target = rest.0; sy.target = rest.1
        mouth.hot = false; spot.hot = false
        caption = "rest"
    }
}

// MARK: Empty folder: a folder whose front opens on an empty floor.

final class FolderSketch: Sketch {
    override var label: String { "An open folder with nothing inside" }
    private let W = 70.0, D = 46.0, H = 44.0, flapH = 34.0, t = 2.4
    private let floor = Solid(), tab = Solid(), back = Solid(), flap = Solid()
    private let ghosts = Mark(.faint, dash: true)
    private var swing: Spring!
    private let restAngle = 26.0, wideAngle = 74.0

    override init() {
        super.init()
        paint = floor.marks + [ghosts] + tab.marks + back.marks + flap.marks
        swing = spring(restAngle)
        iso.frame([(0, 0, 0), (W, 0, 0), (0, D, 0), (W, D + flapH, 0), (0, D + flapH, 0), (0, 0, H + 8), (W, 0, H), (W, D, flapH)])
        block(floor, Outline.rect(0, 0, W, D, 4), z0: 0, z1: t)
        for r in [(8.0, 10.0, 30.0, 26.0), (36.0, 14.0, 60.0, 34.0)] {
            ghosts.add(Outline.rect(r.0, r.1, r.2, r.3, 3).map { iso.p($0.x, $0.y, t) }, closed: true)
        }
        plate(tab, Outline.rect(5, H - 3, 30, H + 7, 3), thick: t, frontFacing: true) { u, v, w in (u, w, v) }
        plate(back, Outline.rect(0, 0, W, H, 4), thick: t, frontFacing: true) { u, v, w in (u, w, v) }
        flap.hot = true
        layout()
    }

    override func layout() {
        let a = swing.x * .pi / 180, sa = sin(a), ca = cos(a)
        let seen = 0.612 * ca - 0.5 * sa > 0
        let D = self.D, t = self.t
        plate(flap, Outline.rect(0, 0, W, flapH, 4), thick: t, frontFacing: seen) { u, v, w in
            (u, D + v * sa + w * ca, t + v * ca - w * sa)
        }
    }

    override func point(_ p: CGPoint) {
        let o = nearness(p, to: iso.p(W / 2, D / 2, H / 2))
        swing.target = mix(restAngle, wideAngle, smooth(o))
        caption = "open \(Int(swing.target.rounded()))° · 0 items"
    }
    override func leave() { swing.target = restAngle; caption = "rest" }
}

// MARK: No permission: a crate held shut by a strap.

final class CrateSketch: Sketch {
    override var label: String { "A crate strapped shut" }
    private let W = 64.0, D = 44.0, H = 34.0, lidT = 6.0
    private let body = Solid(), lid = Solid()
    private let strapBody = Mark(.mid), buckle = Mark(.strong, fill: true), strapLid = Mark(.mid)
    private var tug: Spring!
    private let restAngle = 2.0, maxAngle = 8.0

    override init() {
        super.init()
        paint = body.marks + [strapBody, buckle] + lid.marks + [strapLid]
        tug = spring(restAngle, k: 160, c: 14)
        iso.frame([(0, 0, 0), (W, 0, 0), (0, D, 0), (W, D, 0), (0, 0, H + 12), (W, 0, H + 12), (0, D, H + 6)])
        let zh = H - lidT
        block(body, Outline.rect(0, 0, W, D, 5), z0: 0, z1: zh)
        body.crease.clear()
        let s0 = W / 2 - 5, s1 = W / 2 + 5
        strapBody.set([iso.p(s0, D, 6), iso.p(s1, D, 6), iso.p(s1, D, zh), iso.p(s0, D, zh)])
        buckle.set(Outline.rect(s0 - 2, zh - 10, s1 + 2, zh - 4, 1.5).map { iso.p($0.x, D, $0.y) })
        layout()
    }

    private func onLid(_ x: Double, _ y: Double, _ z: Double, _ a: Double) -> CGPoint {
        let zh = H - lidT
        return iso.p(x, y * cos(a) - z * sin(a), zh + y * sin(a) + z * cos(a))
    }

    override func layout() {
        let a = tug.x * .pi / 180
        let ring = Outline.rect(0, 0, W, D, 5)
        lid.outline.set(convexHull(ring.map { onLid($0.x, $0.y, 0, a) } + ring.map { onLid($0.x, $0.y, lidT, a) }))
        let front = Outline.stretch(Outline.inset(ring, 1.4)) { $0.nx + $0.ny > 0.05 }
        lid.crease.set(front.map { onLid($0.x, $0.y, lidT, a) }, closed: false)
        strapLid.clear()
        let zh = H - lidT
        for x in [W / 2 - 5, W / 2 + 5] {
            strapLid.add([iso.p(x, D, zh - 4), onLid(x, D, 0, a), onLid(x, D, lidT, a), onLid(x, D - 12, lidT, a)])
        }
    }

    override func point(_ p: CGPoint) {
        let o = nearness(p, to: iso.p(W / 2, D / 2, H / 2), r0: 40, r1: 180)
        tug.target = mix(restAngle, maxAngle, smooth(o))
        strapLid.hot = o > 0.3; buckle.hot = o > 0.3
        caption = o > 0.3 ? "locked" : "strapped"
    }
    override func leave() { tug.target = restAngle; strapLid.hot = false; buckle.hot = false; caption = "rest" }
}

// MARK: Path not found: a signpost whose arms turn to look for it.

final class SignpostSketch: Sketch {
    override var label: String { "A signpost with two arms pointing different ways" }
    private let L = 50.0, boardH = 12.0, t = 2.4, top = 88.0
    private let base = Solid(), post = Solid(), upper = Solid(), lower = Solid()
    private var yawUp: Spring!, yawLow: Spring!
    private let restUp = -30.0, restLow = 150.0, turn = 50.0

    override init() {
        super.init()
        yawUp = spring(restUp); yawLow = spring(restLow, k: 50, c: 9)
        var ext: [(Double, Double, Double)] = [(-16, -16, 0), (16, 16, 0), (16, -16, 0), (-16, 16, 0), (0, 0, top)]
        for a in stride(from: 0.0, to: 360, by: 30) {
            let r = a * .pi / 180
            ext.append((L * cos(r), L * sin(r), 50)); ext.append((L * cos(r), L * sin(r), 80))
        }
        iso.frame(ext)
        block(base, Outline.circle(14), z0: 0, z1: 4)
        block(post, Outline.circle(2.6, 16), z0: 4, z1: top, lip: 0.8)
        post.crease.clear()
        upper.hot = true
        layout()
    }

    private func arm(_ s: Solid, yaw: Double, z0: Double) -> Double {
        let r = yaw * .pi / 180, c = cos(r), sn = sin(r)
        let shape = Outline.rounded([(3, 0), (L - 7, 0), (L, boardH / 2), (L - 7, boardH), (3, boardH)], 2.2)
        let seen = c - sn > 0
        let t = self.t
        plate(s, shape, thick: t, frontFacing: seen) { u, v, w in
            (u * c - (w - t / 2) * sn, u * sn + (w - t / 2) * c, z0 + v)
        }
        return c + sn   // depth of the arm's middle: below 0 it is behind the post
    }

    override func layout() {
        let du = arm(upper, yaw: yawUp.x, z0: 70)
        let dl = arm(lower, yaw: yawLow.x, z0: 50)
        var back: [Mark] = [], front: [Mark] = []
        if du < 0 { back += upper.marks } else { front += upper.marks }
        if dl < 0 { back += lower.marks } else { front += lower.marks }
        paint = base.marks + back + post.marks + front
    }

    override func point(_ p: CGPoint) {
        let cx = Double(iso.p(0, 0, 0).x)
        let f = max(-1, min(1, (Double(p.x) - cx) / 150))
        yawUp.target = restUp - turn * f
        yawLow.target = restLow + turn * 0.5 * f
        caption = "turn \(Int(abs(turn * f).rounded()))° · no way"
    }
    override func leave() { yawUp.target = restUp; yawLow.target = restLow; caption = "rest" }
}

// MARK: Drive not connected: a drive and a cable that comes up short.

final class DriveSketch: Sketch {
    override var label: String { "A drive with its cable lying unplugged" }
    private let W = 60.0, D = 40.0, H = 14.0
    private let body = Solid(), port = Mark(.strong), led = Mark(.faint), cable = Mark(.strong), plug = Solid()
    private var pull: Spring!
    private let tip0 = (96.0, 70.0, 2.5), stop = (44.0, 47.0, 7.0), maxPull = 0.8
    private var along = -1.0

    override init() {
        super.init()
        paint = body.marks + [port, led, cable] + plug.marks
        pull = spring(0)
        led.dot = true
        iso.frame([(0, 0, 0), (W, 0, 0), (0, D, 0), (W, D, 0), (0, 0, H), (110, 80, 0), (110, 10, 0), (30, 60, 10)])
        block(body, Outline.rect(0, 0, W, D, 6), z0: 0, z1: H)
        port.set(Outline.rect(38, 5, 50, 9, 2).map { iso.p($0.x, D, $0.y) })
        led.set(Outline.circle(1.3, 12, cx: 9, cy: 7).map { iso.p($0.x, D, $0.y) })
        layout()
    }

    private func pose(_ s: Double) -> (tip: (Double, Double, Double), yaw: Double) {
        let tip = (mix(tip0.0, stop.0, s), mix(tip0.1, stop.1, s), mix(tip0.2, stop.2, sin(s * .pi / 2)))
        return (tip, mix(200, 270, smooth(s / 0.7)) * .pi / 180)
    }

    override func layout() {
        let (tip, yaw) = pose(pull.x)
        let h = (cos(yaw), sin(yaw)), u = (-sin(yaw), cos(yaw))
        func at(_ a: Double, _ b: Double, _ d: Double) -> CGPoint {
            iso.p(tip.0 + a * u.0 + d * h.0, tip.1 + a * u.1 + d * h.1, tip.2 + b)
        }
        let section = Outline.rect(-4.5, -2.5, 4.5, 2.5, 1.6)
        plug.outline.set(convexHull(section.map { at($0.x, $0.y, 0) } + section.map { at($0.x, $0.y, -13) }))
        let faceSeen = 0.612 * h.0 + 0.612 * h.1 > 0
        plug.crease.set(Outline.inset(section, 1).map { at($0.x, $0.y, faceSeen ? 0 : -13) })
        let c0 = (tip.0 - h.0 * 12, tip.1 - h.1 * 12, tip.2), c1 = (tip.0 - h.0 * 34, tip.1 - h.1 * 34, 1.5)
        let b = (130.0, 26.0, 1.5), e = (230.0, -40.0, 1.5)
        var line = [CGPoint]()
        for i in 0...40 {
            let t = Double(i) / 40, a = pow(1 - t, 3), bb = 3 * pow(1 - t, 2) * t, cc = 3 * (1 - t) * t * t, dd = t * t * t
            let x = a * c0.0 + bb * c1.0 + cc * b.0 + dd * e.0
            let y = a * c0.1 + bb * c1.1 + cc * b.1 + dd * e.1
            let z = a * c0.2 + bb * c1.2 + cc * b.2 + dd * e.2
            line.append(iso.p(x, y, z))
        }
        bar(cable, line, r: 1.8 * iso.S)
    }

    override func point(_ p: CGPoint) {
        let a = iso.p(tip0.0, tip0.1, tip0.2), b = iso.p(stop.0, stop.1, stop.2)
        let abx = Double(b.x - a.x), aby = Double(b.y - a.y)
        along = max(0, min(1, (Double(p.x - a.x) * abx + Double(p.y - a.y) * aby) / (abx * abx + aby * aby)))
        pull.target = min(along, maxPull)
        plug.hot = true
        let tip = pose(pull.target).tip
        let gap = ((tip.0 - 44) * (tip.0 - 44) + (tip.1 - D) * (tip.1 - D) + (tip.2 - 7) * (tip.2 - 7)).squareRoot()
        caption = "gap \(Int(gap.rounded())) · not connected"
    }
    override func leave() { along = -1; pull.target = 0; plug.hot = false; caption = "rest" }
}

// MARK: Everything is hidden: a folding screen with things behind it.

final class ScreenSketch: Sketch {
    override var label: String { "A folding screen with shapes hidden behind it" }
    private let N = 4, Wp = 26.0, Hp = 60.0, t = 1.8
    private let floor = Solid(), ghosts = Mark(.faint, dash: true)
    private var panels: [Solid] = []
    private var fold: Spring!
    private let restFold = 16.0, openFold = 70.0

    override init() {
        super.init()
        panels = (0..<N).map { _ in Solid() }
        fold = spring(restFold)
        iso.frame([(-64, -48, -2.5), (64, -48, -2.5), (-64, 34, -2.5), (64, 34, -2.5), (-52, 0, Hp), (52, 0, Hp)])
        block(floor, Outline.rect(-64, -48, 64, 34, 8), z0: -2.5, z1: 0)
        for (r, h) in [((-30.0, -38.0, -10.0, -20.0), 18.0), ((-2.0, -42.0, 16.0, -26.0), 28.0), ((20.0, -34.0, 38.0, -18.0), 12.0)] {
            let ring = Outline.rect(r.0, r.1, r.2, r.3, 3)
            ghosts.add(convexHull(ring.map { iso.p($0.x, $0.y, 0) } + ring.map { iso.p($0.x, $0.y, h) }), closed: true)
            ghosts.add(Outline.stretch(ring) { $0.nx + $0.ny > 0.05 }.map { iso.p($0.x, $0.y, h) })
        }
        layout()
    }

    override func layout() {
        let f = fold.x * .pi / 180
        let len = Double(N) * Wp * cos(f)
        var hx = -len / 2, hy = 0.0
        var order: [(Double, Solid)] = []
        for i in 0..<N {
            let dx = cos(f), dy = i % 2 == 0 ? sin(f) : -sin(f)
            let nx = -dy, ny = dx
            let x0 = hx, y0 = hy
            let t = self.t
            plate(panels[i], Outline.rect(0, 0, Wp, Hp, 3), thick: t, frontFacing: nx + ny > 0) { u, v, w in
                (x0 + u * dx + (w - t / 2) * nx, y0 + u * dy + (w - t / 2) * ny, v)
            }
            order.append((x0 + y0 + Wp / 2 * (dx + dy), panels[i]))
            hx += Wp * dx; hy += Wp * dy
        }
        paint = floor.marks + [ghosts] + order.sorted { $0.0 < $1.0 }.flatMap { $0.1.marks }
    }

    override func point(_ p: CGPoint) {
        let o = nearness(p, to: iso.p(0, 0, Hp / 2))
        fold.target = mix(restFold, openFold, smooth(o))
        panels.forEach { $0.hot = o > 0.2 }
        caption = "fold \(Int(fold.target.rounded()))° · hidden items"
    }
    override func leave() { fold.target = restFold; panels.forEach { $0.hot = false }; caption = "rest" }
}

// MARK: No favorites: an empty tray with one card that sits up to be filled.

final class ShelfSketch: Sketch {
    override var label: String { "An empty tray with a card waiting to be marked" }
    private let W = 74.0, D = 48.0, t = 2.4, cardW = 38.0, cardH = 30.0, hingeY = 12.0, cardX = 18.0
    private let floor = Solid(), card = Solid()
    private let slots = Mark(.faint, dash: true), ribbon = Mark(.strong, fill: true)
    private var lift: Spring!
    private let restAngle = 10.0, upAngle = 46.0

    override init() {
        super.init()
        paint = floor.marks + [slots] + card.marks + [ribbon]
        lift = spring(restAngle)
        iso.frame([(0, 0, 0), (W, 0, 0), (0, D, 0), (W, D, 0), (cardX, hingeY, cardH * 0.8), (cardX + cardW, hingeY, cardH * 0.8)])
        block(floor, Outline.rect(0, 0, W, D, 5), z0: 0, z1: t)
        // Where cards would lie: dashed, empty.
        for x in [8.0, 40.0] {
            slots.add(Outline.rect(x, 30, x + 26, 42, 2.5).map { iso.p($0.x, $0.y, t) }, closed: true)
        }
        layout()
    }

    override func layout() {
        let a = lift.x * .pi / 180, sa = sin(a), ca = cos(a)
        let x0 = cardX, y0 = hingeY, z0 = t
        // The card is hinged along its near edge and rises away from the viewer.
        func at(_ u: Double, _ v: Double, _ w: Double) -> (Double, Double, Double) {
            (x0 + u, y0 + v * ca - w * sa, z0 + v * sa + w * ca)
        }
        plate(card, Outline.rect(0, 0, cardW, cardH, 3.5), thick: 1.6, frontFacing: true, at: at)
        // A ribbon marker hanging from the card's far edge, with a notched tail.
        let rib: [(Double, Double)] = [(26, cardH), (32, cardH), (32, cardH - 12), (29, cardH - 9), (26, cardH - 12)]
        ribbon.set(rib.map { let p = at($0.0, $0.1, 1.7); return iso.p(p.0, p.1, p.2) })
    }

    override func point(_ p: CGPoint) {
        let o = nearness(p, to: iso.p(cardX + cardW / 2, hingeY + 10, 10))
        lift.target = restAngle + (upAngle - restAngle) * (o * o * (3 - 2 * o))
        ribbon.hot = o > 0.5
        caption = "0 favorites · ⌘D stars"
    }
    override func leave() { lift.target = restAngle; ribbon.hot = false; caption = "rest" }
}
