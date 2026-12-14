import AppKit

/// Back button that also answers a press-and-hold: a click goes back one folder,
/// holding for 300 ms hands the press to `onHold`, which opens the history stack
/// and keeps tracking the same press until the button is released.
final class HoldButton: GhostButton {
    var onHold: (() -> Void)?
    static let holdDelay: TimeInterval = 0.3

    override func mouseDown(with event: NSEvent) {
        HoverTip.shared.hide(from: self)
        guard isEnabled, let window = window else { return }
        isHighlighted = true
        let deadline = Date().addingTimeInterval(HoldButton.holdDelay)
        while true {
            guard let e = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: deadline,
                                           inMode: .eventTracking, dequeue: true) else {
                isHighlighted = false
                onHold?()
                return
            }
            if e.type == .leftMouseUp {
                isHighlighted = false
                if bounds.contains(convert(e.locationInWindow, from: nil)) { sendAction(action, to: target) }
                return
            }
        }
    }
}

/// One folder in the history stack: a plate with the folder's name along its
/// lower edge (the part that shows when the card is tucked behind the one in
/// front), and its parent path and distance above that.
private final class HistoryCard: NSView {
    let path: String
    let steps: Int
    var picked = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(path: String, steps: Int) {
        self.path = path; self.steps = steps
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let plate = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        Theme.surface.setFill(); plate.fill()
        (picked ? Theme.ink : Theme.line).setStroke()
        plate.lineWidth = picked ? 1.25 : 1
        plate.stroke()

        let atHome = path == Home.key
        let name = atHome ? "Home" : ((path as NSString).lastPathComponent.isEmpty ? "/" : (path as NSString).lastPathComponent)
        let parent = atHome ? "" : (path as NSString).deletingLastPathComponent
        let home = NSHomeDirectory()
        let shownParent = parent.hasPrefix(home) ? "~" + parent.dropFirst(home.count) : parent
        let count = steps < 10 ? "0\(steps)" : "\(steps)"

        let mono: [NSAttributedString.Key: Any] = [.font: Theme.mono(11), .foregroundColor: Theme.inkFaint]
        let ink: [NSAttributedString.Key: Any] = [.font: Theme.sans(13, medium: picked), .foregroundColor: Theme.ink]
        let pad: CGFloat = 12
        let w = bounds.width - pad * 2 - 56
        (shownParent as NSString).draw(with: NSRect(x: pad, y: 10, width: w, height: 16),
                                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: mono)
        (name as NSString).draw(with: NSRect(x: pad, y: bounds.height - 21, width: bounds.width - pad * 2 - 56, height: 18),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: ink)
        let back = "\(count) back" as NSString
        let bw = back.size(withAttributes: mono).width
        back.draw(at: NSPoint(x: bounds.width - pad - bw, y: bounds.height - 19), withAttributes: mono)
    }
}

/// The folders behind the current one, as a deck of cards hanging under the
/// Back button: the most recent in front, each older one tucked behind with its
/// name showing. The pointer's height picks a card, and the cards in front of it
/// lift away so it shows whole.
final class HistoryStack: NSView {
    static let cardHeight: CGFloat = 58
    static let tuck: CGFloat = 24
    static let width: CGFloat = 320
    static let maxCards = 12

    private var cards: [HistoryCard] = []
    private(set) var pick = 0
    var onPick: ((Int) -> Void)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    /// `paths` runs most recent first.
    init(paths: [String]) {
        let shown = Array(paths.prefix(HistoryStack.maxCards))
        let h = HistoryStack.cardHeight + CGFloat(max(shown.count - 1, 0)) * HistoryStack.tuck
        super.init(frame: NSRect(x: 0, y: 0, width: HistoryStack.width, height: h))
        wantsLayer = true
        // Oldest first, so the most recent card is painted in front.
        for (i, p) in shown.enumerated().reversed() {
            let c = HistoryCard(path: p, steps: i + 1)
            c.frame = rest(i)
            addSubview(c)
            cards.insert(c, at: 0)
        }
        cards.first?.picked = true
        setAccessibilityRole(.list)
        setAccessibilityLabel("Back history")
    }
    required init?(coder: NSCoder) { fatalError() }

    var count: Int { cards.count }

    private func rest(_ i: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(i) * HistoryStack.tuck, width: HistoryStack.width, height: HistoryStack.cardHeight)
    }

    /// Drops in from under the button: a short fall with the cards fanning out.
    func appear() {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (i, c) in cards.enumerated() {
            let to = rest(i)
            if reduce { c.frame = to; continue }
            c.frame = NSRect(x: 0, y: -6, width: to.width, height: to.height)
            c.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.42
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
                c.animator().frame = to
                c.animator().alphaValue = 1
            }
        }
    }

    /// Picks the card under a height in the stack's own (flipped) coordinates.
    func point(at y: CGFloat) {
        let k = Int(((y - HistoryStack.tuck * 0.5) / HistoryStack.tuck).rounded(.down))
        select(min(max(k, 0), cards.count - 1))
    }

    func select(_ k: Int) {
        guard k != pick, k >= 0, k < cards.count else { return }
        pick = k
        Feedback.shared.play(.pick)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduce ? 0 : 0.7
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
            ctx.allowsImplicitAnimation = true
            for (i, c) in cards.enumerated() {
                c.picked = i == k
                var f = rest(i)
                if i < k { f.origin.y -= 14 + CGFloat(k - i) * 4 }   // lifted off the deck
                c.animator().frame = f
                c.animator().alphaValue = i < k ? 0 : 1
            }
        }
    }

    func path(at k: Int) -> String? { k >= 0 && k < cards.count ? cards[k].path : nil }

    /// True when a window point lies over the deck (release there to jump).
    func contains(windowPoint p: NSPoint) -> Bool {
        let q = convert(p, from: nil)
        return bounds.insetBy(dx: -16, dy: -16).contains(q) && q.y >= -4
    }

    func dismiss(_ done: @escaping () -> Void) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { removeFromSuperview(); done(); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            self.animator().alphaValue = 0
        }, completionHandler: { [weak self] in self?.removeFromSuperview(); done() })
    }

    // Keyboard mode (⌥⌘[): arrows move, Return jumps, Escape closes.
    var onCancel: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125, 123: select(min(pick + 1, cards.count - 1))   // down, left: further back
        case 126, 124: select(max(pick - 1, 0))                 // up, right
        case 36, 76: onPick?(pick)
        case 53: onCancel?()
        default: super.keyDown(with: event)
        }
    }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func resignFirstResponder() -> Bool {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.superview != nil, self.window?.firstResponder !== self else { return }
            self.onCancel?()
        }
        return true
    }
}
