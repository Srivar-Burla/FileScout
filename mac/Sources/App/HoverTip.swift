import AppKit

/// A Linework tip for the top-bar icons, like Windows' rich tooltips: the name in
/// ink, the shortcut in a key cap, one line on what it does. Appears 350 ms after
/// the pointer rests on an icon, right under it; moving to the next icon swaps it
/// at once. Drawn by File Scout, so it doesn't depend on AppKit's tooltip timing.
final class HoverTip {
    static let shared = HoverTip()

    struct Content {
        let title: String
        let shortcut: String
        let detail: String
        /// "Back  ⌘[\nGo to the folder you were in before." -> title, shortcut, detail.
        init(_ label: String) {
            let lines = label.components(separatedBy: "\n")
            let head = lines[0].components(separatedBy: "  ")
            title = head[0].trimmingCharacters(in: .whitespaces)
            shortcut = head.count > 1 ? head[1...].joined(separator: " ").trimmingCharacters(in: .whitespaces) : ""
            detail = lines.dropFirst().joined(separator: " ")
        }
    }

    private let panel: NSPanel
    private let view = TipView()
    private weak var owner: NSView?
    private var timer: Timer?
    private var lastHidden = Date.distantPast

    private init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .popUpMenu
        panel.contentView = view
    }

    func schedule(_ c: Content, under v: NSView) {
        owner = v
        timer?.invalidate()
        // Moving straight from one icon to the next: no second wait.
        let quick = panel.isVisible || Date().timeIntervalSince(lastHidden) < 0.4
        timer = Timer.scheduledTimer(withTimeInterval: quick ? 0 : 0.35, repeats: false) { [weak self, weak v] _ in
            guard let self = self, let v = v, v === self.owner, v.window != nil else { return }
            self.show(c, under: v)
        }
    }

    func hide(from v: NSView) {
        guard owner === v else { return }
        timer?.invalidate()
        if panel.isVisible { lastHidden = Date() }
        panel.orderOut(nil)
        owner = nil
    }

    private func show(_ c: Content, under v: NSView) {
        guard let win = v.window else { return }
        view.content = c
        let size = view.fittingSize
        let r = win.convertToScreen(v.convert(v.bounds, to: nil))
        var origin = NSPoint(x: r.midX - size.width / 2, y: r.minY - size.height - 6)
        if let screen = win.screen?.visibleFrame {
            origin.x = min(max(origin.x, screen.minX + 6), screen.maxX - size.width - 6)
            if origin.y < screen.minY { origin.y = r.maxY + 6 }
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.appearance = win.effectiveAppearance
        view.needsDisplay = true
        panel.alphaValue = 0
        panel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
            panel.animator().alphaValue = 1
        }
    }
}

private final class TipView: NSView {
    var content = HoverTip.Content("") { didSet { invalidateIntrinsicContentSize() } }
    private let pad: CGFloat = 10
    private let maxText: CGFloat = 240

    private var titleAttrs: [NSAttributedString.Key: Any] { [.font: Theme.sans(12, medium: true), .foregroundColor: Theme.ink] }
    private var keyAttrs: [NSAttributedString.Key: Any] { [.font: Theme.mono(11), .foregroundColor: Theme.inkMuted] }
    private var detailAttrs: [NSAttributedString.Key: Any] { [.font: Theme.sans(11.5), .foregroundColor: Theme.inkMuted] }

    private func detailRect(width: CGFloat) -> NSRect {
        guard !content.detail.isEmpty else { return .zero }
        return (content.detail as NSString).boundingRect(with: NSSize(width: width, height: 200),
                                                         options: [.usesLineFragmentOrigin], attributes: detailAttrs)
    }

    override var fittingSize: NSSize {
        let t = (content.title as NSString).size(withAttributes: titleAttrs)
        let k = content.shortcut.isEmpty ? .zero : (content.shortcut as NSString).size(withAttributes: keyAttrs)
        let headW = t.width + (k.width > 0 ? k.width + 12 + 10 : 0)
        let w = min(max(headW, content.detail.isEmpty ? 0 : 160), maxText)
        let d = detailRect(width: max(w, headW))
        let width = ceil(max(w, headW, d.width)) + pad * 2
        let height = ceil(t.height + (d.height > 0 ? d.height + 4 : 0)) + pad * 1.6
        return NSSize(width: width, height: height)
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.sm + 2, yRadius: Theme.Radius.sm + 2)
        Theme.surface.setFill(); card.fill()
        Theme.line.setStroke(); card.lineWidth = 1; card.stroke()
        let t = (content.title as NSString).size(withAttributes: titleAttrs)
        (content.title as NSString).draw(at: NSPoint(x: pad, y: pad * 0.8), withAttributes: titleAttrs)
        if !content.shortcut.isEmpty {
            let k = (content.shortcut as NSString).size(withAttributes: keyAttrs)
            let cap = NSRect(x: bounds.width - pad - k.width - 10, y: pad * 0.8 + (t.height - k.height) / 2 - 2, width: k.width + 10, height: k.height + 4)
            let capPath = NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4)
            Theme.sunken.setFill(); capPath.fill()
            (content.shortcut as NSString).draw(at: NSPoint(x: cap.minX + 5, y: cap.minY + 2), withAttributes: keyAttrs)
        }
        if !content.detail.isEmpty {
            let w = bounds.width - pad * 2
            (content.detail as NSString).draw(with: NSRect(x: pad, y: pad * 0.8 + t.height + 4, width: w, height: 200),
                                              options: [.usesLineFragmentOrigin], attributes: detailAttrs)
        }
    }
}
