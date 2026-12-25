import AppKit

// Linework building blocks in AppKit: 16px line icons (1.25px stroke), ghost buttons,
// the input, table rows and headers, focus rings and empty states.

enum LineIcon: String {
    case back, forward, up, search, x, folder, file, link, chevronDown, chevronUp, copy, check, sliders, newFolder,
         home, person, desktop, document, download, apps, trash, cloud, cloudSync, disk, externalDisk,
         picture, music, movie, viewIcons, viewList, viewDetails, viewColumns

    private static var cache: [LineIcon: NSImage] = [:]

    /// A template image: callers tint it with `contentTintColor`.
    var image: NSImage {
        if let i = LineIcon.cache[self] { return i }
        let icon = self
        let img = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            let p = NSBezierPath()
            p.lineWidth = 1.25
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            func m(_ x: CGFloat, _ y: CGFloat) { p.move(to: NSPoint(x: x, y: y)) }
            func l(_ x: CGFloat, _ y: CGFloat) { p.line(to: NSPoint(x: x, y: y)) }
            switch icon {
            case .forward: m(3.5, 8); l(12.5, 8); m(9, 4.5); l(12.5, 8); l(9, 11.5)
            case .back: m(12.5, 8); l(3.5, 8); m(7, 4.5); l(3.5, 8); l(7, 11.5)
            case .up: m(8, 12.5); l(8, 3.5); m(4.5, 7); l(8, 3.5); l(11.5, 7)
            case .search:
                p.appendOval(in: NSRect(x: 2.5, y: 2.5, width: 9, height: 9)); m(10.5, 10.5); l(13.5, 13.5)
            case .x: m(4, 4); l(12, 12); m(12, 4); l(4, 12)
            case .folder: m(2.5, 4.5); l(6.5, 4.5); l(8, 6); l(13.5, 6); l(13.5, 12.5); l(2.5, 12.5); p.close()
            case .file: m(4, 2.5); l(9, 2.5); l(12, 5.5); l(12, 13.5); l(4, 13.5); p.close(); m(9, 2.5); l(9, 5.5); l(12, 5.5)
            case .link: m(4, 2.5); l(9, 2.5); l(12, 5.5); l(12, 13.5); l(4, 13.5); p.close(); m(6.5, 11); l(9.5, 8); m(7, 8); l(9.5, 8); l(9.5, 10.5)
            case .chevronDown: m(5, 6.5); l(8, 9.5); l(11, 6.5)
            case .chevronUp: m(5, 9.5); l(8, 6.5); l(11, 9.5)
            case .copy: p.appendRect(NSRect(x: 5.5, y: 5.5, width: 7, height: 7)); m(3.5, 10.5); l(3.5, 3.5); l(10.5, 3.5)
            case .check: m(3.5, 8.5); l(6.5, 11.5); l(12.5, 4.5)
            case .newFolder: m(2.5, 4.5); l(6.5, 4.5); l(8, 6); l(13.5, 6); l(13.5, 12.5); l(2.5, 12.5); p.close()
                m(8, 7.8); l(8, 10.8); m(6.5, 9.3); l(9.5, 9.3)
            case .home:
                m(2.5, 7.5); l(8, 3); l(13.5, 7.5)
                m(4, 6.3); l(4, 13); l(12, 13); l(12, 6.3)
                m(6.8, 13); l(6.8, 9.8); l(9.2, 9.8); l(9.2, 13)
            case .person:
                p.appendOval(in: NSRect(x: 5.7, y: 2.5, width: 4.6, height: 4.6))
                m(3, 13.5); p.curve(to: NSPoint(x: 13, y: 13.5), controlPoint1: NSPoint(x: 3, y: 8.3), controlPoint2: NSPoint(x: 13, y: 8.3))
            case .desktop:
                p.appendRoundedRect(NSRect(x: 2.5, y: 3, width: 11, height: 7.5), xRadius: 1.5, yRadius: 1.5)
                m(8, 10.5); l(8, 13); m(5.5, 13); l(10.5, 13)
            case .document:
                m(4, 2.5); l(9.3, 2.5); l(12.3, 5.5); l(12.3, 13.5); l(4, 13.5); p.close()
                m(9.3, 2.5); l(9.3, 5.5); l(12.3, 5.5)
                m(6, 8.5); l(10.3, 8.5); m(6, 11); l(9, 11)
            case .download:
                m(8, 2.5); l(8, 9.3); m(5.2, 6.7); l(8, 9.5); l(10.8, 6.7)
                m(2.5, 9.8); l(2.5, 13); l(13.5, 13); l(13.5, 9.8)
            case .apps:
                for (x, y) in [(2.5, 2.5), (9, 2.5), (2.5, 9), (9, 9)] as [(CGFloat, CGFloat)] {
                    p.appendRoundedRect(NSRect(x: x, y: y, width: 4.5, height: 4.5), xRadius: 1.2, yRadius: 1.2)
                }
            case .trash:
                m(2.5, 4.5); l(13.5, 4.5)
                m(6, 4.5); l(6.4, 2.5); l(9.6, 2.5); l(10, 4.5)
                m(3.9, 4.5); l(4.7, 13.5); l(11.3, 13.5); l(12.1, 4.5)
                m(6.7, 7); l(6.9, 11.3); m(9.3, 7); l(9.1, 11.3)
            case .cloud, .cloudSync:
                m(4.6, 12.5); l(11.6, 12.5)
                p.curve(to: NSPoint(x: 12.1, y: 7.4), controlPoint1: NSPoint(x: 14.4, y: 12.5), controlPoint2: NSPoint(x: 14.6, y: 7.9))
                p.curve(to: NSPoint(x: 5.9, y: 6.4), controlPoint1: NSPoint(x: 11.2, y: 3.6), controlPoint2: NSPoint(x: 6.9, y: 3.6))
                p.curve(to: NSPoint(x: 4.6, y: 12.5), controlPoint1: NSPoint(x: 2.2, y: 6.6), controlPoint2: NSPoint(x: 1.6, y: 12.5))
                if icon == .cloudSync { m(8.3, 7.3); l(8.3, 10.6); m(6.9, 9.3); l(8.3, 10.7); l(9.7, 9.3) }
            case .disk:
                p.appendRoundedRect(NSRect(x: 2, y: 5, width: 12, height: 6), xRadius: 1.6, yRadius: 1.6)
                m(4.3, 8); l(7.5, 8)
                p.appendOval(in: NSRect(x: 10.4, y: 7.3, width: 1.4, height: 1.4))
            case .externalDisk:
                p.appendRoundedRect(NSRect(x: 2, y: 3.5, width: 12, height: 6), xRadius: 1.6, yRadius: 1.6)
                m(4.3, 6.5); l(7.5, 6.5)
                m(8, 9.5); l(8, 11.5); l(11, 11.5); l(11, 13.5)
            case .picture:   // a frame with a hill and a sun
                p.appendRoundedRect(NSRect(x: 2.5, y: 3.5, width: 11, height: 9), xRadius: 1.5, yRadius: 1.5)
                m(2.8, 11.2); l(6.3, 7.6); l(9, 10.2); l(10.6, 8.7); l(13.2, 11.2)
                p.appendOval(in: NSRect(x: 9.3, y: 5, width: 2, height: 2))
            case .music:     // a pair of joined notes
                m(6, 11.5); l(6, 4); l(12.5, 2.8); l(12.5, 10.3)
                p.appendOval(in: NSRect(x: 3, y: 10.2, width: 3, height: 2.6))
                p.appendOval(in: NSRect(x: 9.5, y: 9, width: 3, height: 2.6))
            case .movie:     // a film frame with sprocket marks
                p.appendRoundedRect(NSRect(x: 2.5, y: 3, width: 11, height: 10), xRadius: 1.5, yRadius: 1.5)
                m(5, 3); l(5, 13); m(11, 3); l(11, 13)
                m(2.5, 6.3); l(5, 6.3); m(2.5, 9.7); l(5, 9.7); m(11, 6.3); l(13.5, 6.3); m(11, 9.7); l(13.5, 9.7)
            case .viewIcons:   // four tiles
                for (x, y) in [(2.5, 2.5), (9, 2.5), (2.5, 9), (9, 9)] as [(CGFloat, CGFloat)] {
                    p.appendRoundedRect(NSRect(x: x, y: y, width: 4.5, height: 4.5), xRadius: 0.8, yRadius: 0.8)
                }
            case .viewList:    // two columns of short rows, like Explorer's List
                for y in [4.0, 8.0, 12.0] as [CGFloat] {
                    m(2.5, y); l(3.3, y); m(5, y); l(7, y)
                    m(9, y); l(9.8, y); m(11.5, y); l(13.5, y)
                }
            case .viewDetails: // full rows with a column line
                for y in [3.5, 6.5, 9.5, 12.5] as [CGFloat] { m(2.5, y); l(13.5, y) }
                m(9.5, 2.5); l(9.5, 13.5)
            case .viewColumns: // three panes side by side
                p.appendRoundedRect(NSRect(x: 2.5, y: 3, width: 11, height: 10), xRadius: 1.5, yRadius: 1.5)
                m(6.2, 3); l(6.2, 13); m(9.8, 3); l(9.8, 13)
            case .sliders:   // two sliders: a line with a ring on each
                m(2.5, 5); l(7, 5); m(11, 5); l(13.5, 5)
                m(2.5, 11); l(4, 11); m(8, 11); l(13.5, 11)
                p.appendOval(in: NSRect(x: 7, y: 3, width: 4, height: 4))
                p.appendOval(in: NSRect(x: 4, y: 9, width: 4, height: 4))
            }
            NSColor.black.setStroke()
            p.stroke()
            return true
        }
        img.isTemplate = true
        LineIcon.cache[self] = img
        return img
    }
}

/// Draws Linework's focus ring: 2px solid `focus`, following a rounded rect.
func drawFocusRing(_ rect: NSRect, radius: CGFloat) {
    let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    p.lineWidth = Theme.focusWidth
    Theme.focus.setStroke()
    p.stroke()
}

/// Linework ghost button (icon only): transparent, `surface-hover` on hover,
/// ink-muted icon that turns ink on hover, ink-faint when disabled.
class GhostButton: NSButton {
    var hovering = false { didSet { needsDisplay = true } }
    var icon: LineIcon { didSet { needsDisplay = true } }

    init(_ icon: LineIcon, _ label: String) {
        self.icon = icon
        super.init(frame: .zero)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        tip = HoverTip.Content(label)
        setAccessibilityLabel(label.components(separatedBy: "\n")[0].components(separatedBy: "  ")[0])
        focusRingType = .none
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: Theme.Size.controlSm + 6).isActive = true
        heightAnchor.constraint(equalToConstant: Theme.Size.controlSm + 6).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Added once: .inVisibleRect keeps it in place. Replacing it while the pointer is
        // inside (as scrolling Home did) can lose mouseExited and leave the button lit.
        guard !trackingAreas.contains(where: { $0.userInfo?["lw"] != nil }) else { return }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: ["lw": true]))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true; if let t = tip { HoverTip.shared.schedule(t, under: self) } }
    override func mouseExited(with e: NSEvent) { hovering = false; HoverTip.shared.hide(from: self) }
    override func mouseDown(with e: NSEvent) { HoverTip.shared.hide(from: self); super.mouseDown(with: e) }
    /// What the button does and its shortcut, shown in a Linework tip on hover.
    var tip: HoverTip.Content?
    override var toolTip: String? {
        get { nil }
        set { tip = newValue.map(HoverTip.Content.init) }
    }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return super.becomeFirstResponder() }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return super.resignFirstResponder() }

    override func draw(_ dirtyRect: NSRect) {
        let face = bounds.insetBy(dx: 3, dy: 3)
        if isEnabled && (hovering || isHighlighted) {
            (isHighlighted ? Theme.sunken : Theme.hover).setFill()
            NSBezierPath(roundedRect: face, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm).fill()
        }
        let tint = !isEnabled ? Theme.inkFaint : (hovering ? Theme.ink : Theme.inkMuted)
        let r = NSRect(x: face.midX - 8, y: face.midY - 8, width: 16, height: 16)
        tinted(icon.image, tint).draw(in: r)
        if window?.firstResponder === self {
            drawFocusRing(bounds.insetBy(dx: 1, dy: 1), radius: Theme.Radius.sm + 2)
        }
    }
}

func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
    let out = NSImage(size: image.size, flipped: false) { r in
        image.draw(in: r)
        color.set()
        r.fill(using: .sourceAtop)
        return true
    }
    return out
}

/// Linework input with a search icon and a clear button. 34px tall, `radius-md`,
/// 1px `line-control` border, `ink` border and the focus ring while typing.
final class SearchBox: NSView, NSTextFieldDelegate {
    let field = NSTextField()
    private let iconView = NSImageView()
    private let clear = GhostButton(.x, "Clear search")
    private var editing = false { didSet { needsDisplay = true } }
    private var hovering = false { didSet { needsDisplay = true } }
    private let inset: CGFloat = 3     // room for the focus ring

    /// While a search gathers results the lens tilts; it settles when the search is done.
    var busy = false {
        didSet {
            guard busy != oldValue, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.36
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                self.iconView.animator().frameCenterRotation = self.busy ? 18 : 0
            }
        }
    }
    var onChange: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onMoveDown: (() -> Void)?

    var stringValue: String {
        get { field.stringValue }
        set { field.stringValue = newValue; clear.isHidden = newValue.isEmpty }
    }
    var placeholder: String = "" {
        didSet {
            field.placeholderAttributedString = NSAttributedString(string: placeholder,
                attributes: [.foregroundColor: Theme.inkFaint, .font: Theme.sans(13)])
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        iconView.image = LineIcon.search.image
        iconView.contentTintColor = Theme.inkMuted
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Theme.sans(13)
        field.textColor = Theme.ink
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        clear.isHidden = true
        clear.target = self
        clear.action = #selector(clearTapped)
        for v in [iconView, field, clear] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Theme.Size.controlMd + inset * 2),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset + Theme.Space.s3 - 2),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16), iconView.heightAnchor.constraint(equalToConstant: 16),
            field.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: Theme.Space.s2),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.trailingAnchor.constraint(equalTo: clear.leadingAnchor, constant: -2),
            clear.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset - 1),
            clear.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func clearTapped() {
        stringValue = ""
        onChange?("")
        window?.makeFirstResponder(field)
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.userInfo?["lw"] != nil }.forEach(removeTrackingArea)   // keep AppKit's own (tooltips)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: ["lw": true]))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let face = bounds.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath(roundedRect: face.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        Theme.surface.setFill(); path.fill()
        (editing ? Theme.ink : hovering ? Theme.inkMuted : Theme.lineControl).setStroke()
        path.lineWidth = 1
        path.stroke()
        if editing { drawFocusRing(face.insetBy(dx: -1.5, dy: -1.5), radius: Theme.Radius.md + 1.5) }
    }

    func controlTextDidBeginEditing(_ obj: Notification) { editing = true }
    func controlTextDidEndEditing(_ obj: Notification) { editing = false }
    func controlTextDidChange(_ obj: Notification) {
        clear.isHidden = field.stringValue.isEmpty
        onChange?(field.stringValue)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { onCancel?(); return true }
        if sel == #selector(NSResponder.moveDown(_:)) || sel == #selector(NSResponder.insertNewline(_:)) { onMoveDown?(); return true }
        return false
    }
}

/// Table and tree rows: selection is a quiet `surface-sunken` fill (or `surface-hover`
/// on a sunken ground), never the system accent, and text stays ink.
final class LineRowView: NSTableRowView {
    var onSunkenGround = false
    var inset: CGFloat = 0
    /// In the tree: drawn with an ink ring while the list's pointer rests on this folder.
    var peek = false { didSet { if peek != oldValue { needsDisplay = true } } }
    /// The pointer is on this row: a quiet hover fill (selection still wins).
    var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    /// In the tree a gliding plate marks the open folder, so rows draw no selection.
    var plateMarksSelection = false
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        if plateMarksSelection { return }
        let focused = window?.isKeyWindow == true && (window?.firstResponder === superview)
        let r = bounds.insetBy(dx: inset, dy: inset > 0 ? 1 : 0)
        if onSunkenGround {
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
            Theme.bg.setFill(); path.fill()
            Theme.lineControl.setStroke(); path.lineWidth = 1; path.stroke()   // clear in light and dark
            return
        }
        let color: NSColor = focused ? Theme.hover : Theme.sunken
        color.setFill()
        if inset > 0 {
            NSBezierPath(roundedRect: r, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm).fill()
        } else {
            r.fill()
        }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if hovered && !isSelected {
            let r = bounds.insetBy(dx: inset, dy: inset > 0 ? 1 : 0)
            (onSunkenGround ? Theme.hover : Theme.sunken).setFill()
            if inset > 0 {
                NSBezierPath(roundedRect: r, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm).fill()
            } else { r.fill() }
        }
        guard peek else { return }
        let r = bounds.insetBy(dx: inset, dy: inset > 0 ? 1 : 0).insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
        Theme.ink.setStroke(); path.lineWidth = 1; path.stroke()
    }

    private func resolved(_ c: NSColor) -> CGColor {
        var out = c.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { out = c.cgColor }
        return out
    }

    // MARK: drop target: a dashed ring, a spring ring, and a landing

    /// While a dragged file is over this folder: a dashed ink ring.
    var dropTarget = false { didSet { if dropTarget != oldValue { updateDropRing() } } }
    private var dropRing: CAShapeLayer?
    private var springRing: CALayer?

    private func ringPath() -> CGPath {
        let r = bounds.insetBy(dx: inset, dy: inset > 0 ? 1 : 0).insetBy(dx: 0.5, dy: 0.5)
        return CGPath(roundedRect: r, cornerWidth: Theme.Radius.sm, cornerHeight: Theme.Radius.sm, transform: nil)
    }

    private func updateDropRing() {
        wantsLayer = true
        if dropTarget {
            let l = CAShapeLayer()
            l.path = ringPath()
            l.fillColor = nil
            l.strokeColor = resolved(Theme.ink)
            l.lineWidth = 1
            l.lineDashPattern = [3, 3]
            layer?.addSublayer(l)
            dropRing = l
        } else {
            dropRing?.removeFromSuperlayer(); dropRing = nil
        }
    }

    /// Resting on a folder springs it open: a small ring at the row's end fills
    /// over `duration`.
    func startSpring(_ duration: Double) {
        stopSpring()
        wantsLayer = true
        guard let host = layer else { return }
        let box = CALayer()
        let d: CGFloat = 12
        box.frame = CGRect(x: bounds.maxX - inset - 14 - d, y: bounds.midY - d / 2, width: d, height: d)
        let circle = CGPath(ellipseIn: CGRect(x: 0.5, y: 0.5, width: d - 1, height: d - 1), transform: nil)
        let track = CAShapeLayer()
        track.path = circle; track.fillColor = nil; track.lineWidth = 1
        track.strokeColor = resolved(Theme.figSoft)
        let fill = CAShapeLayer()
        fill.path = circle; fill.fillColor = nil; fill.lineWidth = 1.25
        fill.strokeColor = resolved(Theme.ink)
        fill.strokeEnd = 1
        box.addSublayer(track); box.addSublayer(fill)
        host.addSublayer(box)
        springRing = box
        let grow = CABasicAnimation(keyPath: "strokeEnd")
        grow.fromValue = 0; grow.toValue = 1
        grow.duration = duration
        grow.timingFunction = CAMediaTimingFunction(name: .linear)
        fill.add(grow, forKey: "spring")
    }

    func stopSpring() { springRing?.removeFromSuperlayer(); springRing = nil }

    /// The drop landed here: the dashed ring is drawn over solid, travelling
    /// round the row, then fades with an afterglow.
    func land() {
        stopSpring()
        wantsLayer = true
        guard let host = layer else { return }
        let dashed = dropRing
        dropRing = nil
        dropTarget = false
        let solid = CAShapeLayer()
        solid.path = ringPath(); solid.fillColor = nil; solid.lineWidth = 1
        solid.strokeColor = resolved(Theme.ink)
        host.addSublayer(solid)
        glow(delay: 0.15)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dashed?.removeFromSuperlayer(); solid.removeFromSuperlayer() }
            return
        }
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0; draw.toValue = 1
        draw.duration = 0.45
        draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0
        fade.beginTime = CACurrentMediaTime() + 0.6
        fade.duration = 0.6
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { dashed?.removeFromSuperlayer(); solid.removeFromSuperlayer() }
        solid.add(draw, forKey: "draw")
        solid.add(fade, forKey: "fade")
        dashed?.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        dropTarget = false
        stopSpring()
        peek = false
        hovered = false
    }

    /// Copy feedback: a hairline runs along the bottom of the row from `x`, then fades.
    func ripple(from x: CGFloat, delay: Double) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        wantsLayer = true
        guard let host = layer else { return }
        let line = CALayer()
        line.backgroundColor = resolved(Theme.ink)
        line.anchorPoint = CGPoint(x: 0, y: 0.5)
        line.frame = CGRect(x: x, y: isFlipped ? bounds.height - 1 : 0, width: max(0, bounds.width - x), height: 1)
        line.opacity = 0
        host.addSublayer(line)
        let grow = CAKeyframeAnimation(keyPath: "transform.scale.x")
        grow.values = [0, 1, 1]; grow.keyTimes = [0, 0.6, 1]
        grow.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1), CAMediaTimingFunction(name: .linear)]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.6, 1]
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = 0.9
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .backwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { line.removeFromSuperlayer() }
        line.add(group, forKey: "ripple")
        CATransaction.commit()
    }

    /// Afterglow: the row's background lights and fades over 1.5 s. With reduced
    /// motion it is a plain highlight that clears.
    func glow(delay: Double) {
        wantsLayer = true
        guard let host = layer else { return }
        let g = CALayer()
        g.backgroundColor = resolved(Theme.glow)
        g.frame = bounds
        g.opacity = 0
        host.insertSublayer(g, at: 0)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            g.opacity = 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { g.removeFromSuperlayer() }
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0
        fade.duration = 1.5
        fade.beginTime = CACurrentMediaTime() + delay
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.6, 0.2, 1)
        fade.fillMode = .backwards
        CATransaction.begin()
        CATransaction.setCompletionBlock { g.removeFromSuperlayer() }
        g.add(fade, forKey: "glow")
        CATransaction.commit()
    }
}

/// The open folder in the tree: a plate (page colour and a hairline ring) that
/// glides to the newly opened folder after the rows are drawn.
final class SelectionPlate: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
        Theme.bg.setFill(); path.fill()
        Theme.line.setStroke(); path.lineWidth = 1; path.stroke()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A folder line icon whose front flap lifts (0 shut, 1 fully lifted), animatable
/// through `animator()`. In the tree the flaps lift as the pointer passes, the
/// nearest most.
final class LidIcon: NSView {
    @objc dynamic var lid: CGFloat = 0 { didSet { needsDisplay = true } }
    /// A place with its own icon (Home, Desktop, Trash, ...) draws that instead
    /// of the folder; the lid then just lifts it a hair.
    var glyph: LineIcon? { didSet { needsDisplay = true } }
    var tint: NSColor = Theme.inkMuted { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
        key == "lid" ? CABasicAnimation() : super.defaultAnimation(forKey: key)
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        if let g = glyph {
            let r = NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2 - 1.2 * lid, width: 16, height: 16)
            tinted(g.image, lid > 0.5 ? Theme.ink : tint).draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        let s = min(bounds.width, bounds.height) / 16
        let t = AffineTransform(m11: s, m12: 0, m21: 0, m22: s, tX: (bounds.width - 16 * s) / 2, tY: (bounds.height - 16 * s) / 2)
        // The back: a folder with its tab.
        let back = NSBezierPath()
        back.move(to: NSPoint(x: 2.5, y: 12.5))
        back.line(to: NSPoint(x: 2.5, y: 4.2))
        back.curve(to: NSPoint(x: 3.2, y: 3.5), controlPoint1: NSPoint(x: 2.5, y: 3.8), controlPoint2: NSPoint(x: 2.8, y: 3.5))
        back.line(to: NSPoint(x: 6.2, y: 3.5))
        back.line(to: NSPoint(x: 7.6, y: 5))
        back.line(to: NSPoint(x: 12.8, y: 5))
        back.curve(to: NSPoint(x: 13.5, y: 5.7), controlPoint1: NSPoint(x: 13.2, y: 5), controlPoint2: NSPoint(x: 13.5, y: 5.3))
        back.line(to: NSPoint(x: 13.5, y: 7.3))
        // The flap, hinged at its foot: it rises and leans back as it lifts.
        let flap = NSBezierPath()
        flap.move(to: NSPoint(x: 2.5, y: 12.5))
        flap.line(to: NSPoint(x: 4.1, y: 7.4))
        flap.curve(to: NSPoint(x: 4.8, y: 6.9), controlPoint1: NSPoint(x: 4.2, y: 7.1), controlPoint2: NSPoint(x: 4.5, y: 6.9))
        flap.line(to: NSPoint(x: 13.7, y: 6.9))
        flap.curve(to: NSPoint(x: 14.2, y: 7.6), controlPoint1: NSPoint(x: 14.1, y: 6.9), controlPoint2: NSPoint(x: 14.3, y: 7.2))
        flap.line(to: NSPoint(x: 12.7, y: 12))
        flap.curve(to: NSPoint(x: 12, y: 12.5), controlPoint1: NSPoint(x: 12.6, y: 12.3), controlPoint2: NSPoint(x: 12.3, y: 12.5))
        flap.close()
        // The flap turns about its hinge, the bottom edge (y = 12.5), falling open
        // toward you: the hinge never moves, the top edge comes down and, being
        // nearer, a little wider.
        let theta = 62 * CGFloat.pi / 180 * lid
        let hinge: CGFloat = 12.5, cx: CGFloat = 8.35, height: CGFloat = 12.5 - 6.9
        LidIcon.map(flap) { p in
            let d = hinge - p.y                              // distance above the hinge
            let widen = 1 + 0.16 * sin(theta) * d / height   // nearer, so wider
            return NSPoint(x: cx + (p.x - cx) * widen, y: hinge - d * cos(theta))
        }
        back.transform(using: t)
        flap.transform(using: t)
        for p in [back, flap] {
            p.lineWidth = 1.25; p.lineJoinStyle = .round; p.lineCapStyle = .round
        }
        tint.setStroke()
        back.stroke()
        Theme.sunken.setFill()   // the tree's ground: the flap hides the back behind it
        flap.fill()
        flap.stroke()
    }
}

extension LidIcon {
    /// Moves every point of a path through `f` (curves keep their control points mapped too).
    static func map(_ path: NSBezierPath, _ f: (NSPoint) -> NSPoint) {
        var pts = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<path.elementCount {
            let kind = path.element(at: i, associatedPoints: &pts)
            // By raw value, so it reads the same on every SDK: 2 is a cubic curve,
            // 3 closes the path, 4 is a quadratic curve, the rest carry one point.
            let n = [2: 3, 3: 0, 4: 2][Int(kind.rawValue)] ?? 1
            guard n > 0 else { continue }
            for j in 0..<n { pts[j] = f(pts[j]) }
            path.setAssociatedPoints(&pts, at: i)
        }
    }
}

/// Column header in the Linework table style: `surface-sunken`, 12px/500 ink-muted
/// label, hairline below, line chevron for the sorted column.
final class LineHeaderCell: NSTableHeaderCell {
    var sortAscending: Bool?   // nil when this column isn't the sort column

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        Theme.sunken.setFill(); cellFrame.fill()
        Theme.line.setFill()
        let px = 1 / (controlView.window?.backingScaleFactor ?? 2)
        NSRect(x: cellFrame.minX, y: controlView.isFlipped ? cellFrame.maxY - px : cellFrame.minY,
               width: cellFrame.width, height: px).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.sans(12, medium: true), .foregroundColor: Theme.inkMuted]
        let s = NSAttributedString(string: stringValue, attributes: attrs)
        let h = s.size().height
        let right = alignment == .right
        var textRect = NSRect(x: cellFrame.minX + Theme.Space.s3, y: cellFrame.midY - h / 2,
                              width: cellFrame.width - Theme.Space.s3 * 2 - 18, height: h)
        if right { textRect.origin.x = cellFrame.maxX - Theme.Space.s3 - 18 - min(s.size().width, textRect.width) }
        s.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        if let asc = sortAscending {
            let w = min(s.size().width, textRect.width)
            let ix = right ? cellFrame.maxX - Theme.Space.s3 - 16 : textRect.minX + w + 2
            let r = NSRect(x: ix, y: cellFrame.midY - 8, width: 16, height: 16)
            tinted((asc ? LineIcon.chevronUp : LineIcon.chevronDown).image, Theme.inkMuted)
                .draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

/// Linework EmptyState: a 14px/500 title and a 13px ink-muted line below it.
final class EmptyStateView: NSView {
    let figure = SketchView(frame: .zero)
    private(set) var kind: EmptyKind?
    private let title = NSTextField(labelWithString: "")
    private let body = NSTextField(wrappingLabelWithString: "")
    /// The figure's read-out, in the corner, as the pointer moves it.
    private let corner = NSTextField(labelWithString: "rest")
    private let actionButton = NSButton(title: "", target: nil, action: nil)
    private var actionHandler: (() -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        title.font = Theme.heading; title.textColor = Theme.ink; title.alignment = .center
        body.font = Theme.sans(13); body.textColor = Theme.inkMuted; body.alignment = .center
        body.preferredMaxLayoutWidth = 360
        corner.font = Theme.mono(11); corner.textColor = Theme.inkFaint
        corner.translatesAutoresizingMaskIntoConstraints = false
        figure.translatesAutoresizingMaskIntoConstraints = false
        figure.widthAnchor.constraint(equalToConstant: 220).isActive = true
        figure.heightAnchor.constraint(equalToConstant: 176).isActive = true
        figure.onCaption = { [weak self] c in self?.corner.stringValue = c }
        actionButton.bezelStyle = .rounded
        actionButton.target = self; actionButton.action = #selector(runAction)
        actionButton.isHidden = true
        let stack = NSStackView(views: [figure, title, body, actionButton])
        stack.orientation = .vertical
        stack.spacing = Theme.Space.s2
        stack.setCustomSpacing(Theme.Space.s3, after: figure)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        addSubview(corner)
        figure.track(self)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -Theme.Space.s6),
            body.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            corner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Space.s3),
            corner.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Space.s2),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ t: String, _ b: String, figure k: EmptyKind, action: (String, () -> Void)? = nil) {
        if kind != k || figure.sketch == nil { kind = k; figure.sketch = k.make() }
        title.stringValue = t; body.stringValue = b; isHidden = false
        actionButton.title = action?.0 ?? ""
        actionHandler = action?.1
        actionButton.isHidden = action == nil
    }
    @objc private func runAction() { actionHandler?() }
    // Clicks go to the list underneath, except on the action button.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !actionButton.isHidden, let sv = superview else { return nil }
        let p = actionButton.convert(point, from: sv)
        return actionButton.bounds.contains(p) ? actionButton : nil
    }
}

/// The last five folder opens as tiny bars, newest in blue: speed you can see.
final class SpeedBars: NSView {
    private var values: [Double] = []
    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 24).isActive = true
        heightAnchor.constraint(equalToConstant: 12).isActive = true
        toolTip = "First rows, last five folders opened"
    }
    required init?(coder: NSCoder) { fatalError() }
    func add(_ ms: Double) {
        values.append(ms)
        if values.count > 5 { values.removeFirst(values.count - 5) }
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty else { return }
        // Scale to the 100 ms budget: a full bar means right at the budget.
        for (i, v) in values.enumerated() {
            let h = max(2, min(1, v / 100) * bounds.height)
            let x = bounds.maxX - CGFloat(values.count - i) * 5
            (i == values.count - 1 ? Theme.focus : Theme.fig).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: 3, height: h), xRadius: 1, yRadius: 1).fill()
        }
    }
}

/// Spring-loading for drags: aim it at a folder each time the drag moves; after
/// 800 ms on the same folder it fires once. A ring on the row shows the wait.
final class SpringLoader {
    static let delay: TimeInterval = 0.8
    private var timer: Timer?
    private var key: String?
    private weak var row: LineRowView?

    func aim(_ path: String?, row: LineRowView?, fire: @escaping (String) -> Void) {
        guard path != key else { return }
        cancel()
        key = path
        guard let path = path else { return }
        self.row = row
        Feedback.shared.play(.aim)
        row?.dropTarget = true
        row?.startSpring(SpringLoader.delay)
        timer = Timer.scheduledTimer(withTimeInterval: SpringLoader.delay, repeats: false) { [weak self] _ in
            self?.row?.stopSpring()
            self?.row?.dropTarget = false
            self?.row = nil
            Feedback.shared.play(.spring)
            fire(path)     // `key` stays, so the same folder doesn't fire again
        }
    }

    /// Ends the wait. Returns the row that was aimed at, for a landing.
    @discardableResult func cancel() -> LineRowView? {
        timer?.invalidate(); timer = nil
        let r = row
        row?.stopSpring(); row?.dropTarget = false
        row = nil; key = nil
        return r
    }

    /// The drop landed: plays the landing on the aimed row (if it is still the target).
    func land() {
        timer?.invalidate(); timer = nil
        row?.land()
        row = nil; key = nil
    }
}
