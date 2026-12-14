import AppKit

// Linework building blocks in AppKit: 16px line icons (1.25px stroke), ghost buttons,
// the input, table rows and headers, focus rings and empty states.

enum LineIcon: String {
    case back, forward, up, search, x, folder, file, link, chevronDown, chevronUp, copy, check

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
final class GhostButton: NSButton {
    private var hovering = false { didSet { needsDisplay = true } }
    var icon: LineIcon { didSet { needsDisplay = true } }

    init(_ icon: LineIcon, _ label: String) {
        self.icon = icon
        super.init(frame: .zero)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        toolTip = label
        setAccessibilityLabel(label)
        focusRingType = .none
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: Theme.Size.controlSm + 6).isActive = true
        heightAnchor.constraint(equalToConstant: Theme.Size.controlSm + 6).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }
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
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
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
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func drawSelection(in dirtyRect: NSRect) {
        let focused = window?.isKeyWindow == true && (window?.firstResponder === superview)
        let r = bounds.insetBy(dx: inset, dy: inset > 0 ? 1 : 0)
        if onSunkenGround {
            // In the tree the open folder is a raised plate: page colour and a hairline
            // ring, so it is plain which folder the list is showing.
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
            Theme.bg.setFill(); path.fill()
            Theme.line.setStroke(); path.lineWidth = 1; path.stroke()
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
        let stack = NSStackView(views: [figure, title, body])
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
    func show(_ t: String, _ b: String, figure k: EmptyKind) {
        if kind != k || figure.sketch == nil { kind = k; figure.sketch = k.make() }
        title.stringValue = t; body.stringValue = b; isHidden = false
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks go to the list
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
