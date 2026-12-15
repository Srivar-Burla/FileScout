import AppKit

/// The path in the navigation bar: a row of clickable folder steps. Click the empty
/// part, or press Command-L, and it turns into a field you can type or paste a path
/// into; pasting a whole path goes there at once.
final class PathBar: NSView, NSTextFieldDelegate {
    var onGo: ((String) -> Void)?           // a step was clicked or a path was entered
    private(set) var path = ""
    private let steps = NSStackView()
    private let field = NSTextField()
    private var editing = false
    private var hovering = false { didSet { needsDisplay = true } }
    private let inset: CGFloat = 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        if #available(macOS 14.0, *) { clipsToBounds = true }
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        steps.orientation = .horizontal
        steps.spacing = 0
        steps.translatesAutoresizingMaskIntoConstraints = false
        steps.setClippingResistancePriority(.defaultLow, for: .horizontal)
        steps.setHuggingPriority(.defaultLow, for: .horizontal)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Theme.mono(12)
        field.textColor = Theme.ink
        field.delegate = self
        field.isHidden = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setAccessibilityLabel("Path")
        addSubview(steps)
        addSubview(field)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            steps.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset + Theme.Space.s1),
            steps.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -inset - Theme.Space.s1),
            steps.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset + Theme.Space.s3),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset - Theme.Space.s3),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Path")
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Shows `newPath`. With `relay`, the steps light from the root, one hop every
    /// 50 ms, a frame after the rows are already on screen.
    func show(_ newPath: String, relay: Bool = false) {
        path = newPath
        preview(nil)
        if editing { endEditing(commit: false) }
        steps.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let home = NSHomeDirectory()
        var parts: [(String, String)] = []     // (title, full path)
        if let cloud = CloudDrive.containing(newPath, in: CloudDrive.current) {
            // Inside a cloud drive the path starts at the drive's own name.
            parts.append((cloud.name, cloud.path))
            var acc = cloud.path
            for c in newPath.dropFirst(cloud.path.count).split(separator: "/") { acc += "/" + c; parts.append((String(c), acc)) }
        } else if newPath == home || newPath.hasPrefix(home + "/") {
            parts.append(("~", home))
            var acc = home
            for c in newPath.dropFirst(home.count).split(separator: "/") { acc += "/" + c; parts.append((String(c), acc)) }
        } else {
            parts.append((FileManager.default.displayName(atPath: "/"), "/"))
            var acc = ""
            for c in newPath.split(separator: "/") { acc += "/" + c; parts.append((String(c), acc)) }
        }
        for (i, part) in parts.enumerated() {
            if i > 0 {
                let sep = NSTextField(labelWithString: "›")
                sep.font = Theme.sans(12); sep.textColor = Theme.inkFaint
                steps.addArrangedSubview(sep)
            }
            let b = StepButton(title: part.0, target: path, last: i == parts.count - 1)
            b.go = part.1
            b.onClick = { [weak self] p in self?.onGo?(p) }
            // Earlier steps give way first when the bar is narrow.
            b.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(rawValue: Float(250 + i)), for: .horizontal)
            steps.addArrangedSubview(b)
        }
        toolTip = nil
        if relay && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let buttons = steps.arrangedSubviews.compactMap { $0 as? StepButton }
            buttons.forEach { $0.dim = true }
            let shown = newPath
            for (i, b) in buttons.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.032 + 0.05 * Double(i)) { [weak self, weak b] in
                    guard self?.path == shown else { return }
                    b?.dim = false
                }
            }
        }
    }

    /// The Home page: a single step.
    func showHome() {
        path = Home.key
        preview(nil)
        if editing { endEditing(commit: false) }
        steps.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let b = StepButton(title: "Home", target: path, last: true)
        b.go = Home.key
        b.onClick = { [weak self] p in self?.onGo?(p) }
        steps.addArrangedSubview(b)
        toolTip = "Home  ⇧⌘H\nQuick access, recent files, favorites and drives."
    }

    private var ghost: GhostStep?
    private var ghostSep: NSView?

    /// A dashed step after the last one, previewing the folder the list's pointer
    /// rests on: where a double-click would take you. nil takes it away.
    func preview(_ name: String?) {
        if ghost?.title == name, name != nil { return }
        ghost?.removeFromSuperview(); ghostSep?.removeFromSuperview()
        ghost = nil; ghostSep = nil
        guard let name = name, !editing else { return }
        let sep = NSTextField(labelWithString: "›")
        sep.font = Theme.sans(12); sep.textColor = Theme.inkFaint
        let g = GhostStep(title: name)
        steps.addArrangedSubview(sep)
        steps.addArrangedSubview(g)
        ghost = g; ghostSep = sep
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return }
        g.alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.26
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
            g.animator().alphaValue = 1
        }
    }

    // MARK: editing

    func beginEditing() {
        guard !editing else { return }
        editing = true
        steps.isHidden = true
        field.isHidden = false
        field.stringValue = path == Home.key ? "" : path
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
        needsDisplay = true
    }

    private func endEditing(commit: Bool) {
        guard editing else { return }
        editing = false
        let text = field.stringValue
        field.isHidden = true
        steps.isHidden = false
        needsDisplay = true
        if commit { onGo?(text) }
    }

    override func mouseDown(with event: NSEvent) { beginEditing() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { endEditing(commit: true); window?.makeFirstResponder(nil); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { endEditing(commit: false); window?.makeFirstResponder(nil); return true }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        // Clicking elsewhere cancels, like Finder's Go to Folder.
        if editing { endEditing(commit: false) }
    }

    /// Pasting a path into the field goes there at once (Command-V or Edit > Paste).
    func controlTextDidChange(_ obj: Notification) {
        guard editing, looksLikePath(field.stringValue) else { return }
        let ev = NSApp.currentEvent
        let cmdV = ev?.type == .keyDown && ev?.modifierFlags.contains(.command) == true && ev?.charactersIgnoringModifiers == "v"
        let menuPaste = ev?.type == .leftMouseUp || ev?.type == .leftMouseDown   // Edit > Paste from the menu
        guard cmdV || menuPaste else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.editing else { return }
            self.endEditing(commit: true)
            self.window?.makeFirstResponder(nil)
        }
    }

    // MARK: drawing (Linework input when editing, sunken on hover)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.userInfo?["lw"] != nil }.forEach(removeTrackingArea)   // keep AppKit's own (tooltips)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: ["lw": true]))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let face = bounds.insetBy(dx: inset, dy: inset)
        let p = NSBezierPath(roundedRect: face.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        if editing {
            Theme.surface.setFill(); p.fill()
            Theme.ink.setStroke(); p.lineWidth = 1; p.stroke()
            drawFocusRing(face.insetBy(dx: -1.5, dy: -1.5), radius: Theme.Radius.md + 1.5)
        } else {
            // A sunken field, like an address bar: the path reads as one place.
            Theme.sunken.setFill(); p.fill()
            (hovering ? Theme.lineControl : Theme.line).setStroke(); p.lineWidth = 1; p.stroke()
        }
    }
}

/// True for text that reads as a path: /..., ~/..., or a file:// URL.
func looksLikePath(_ s: String) -> Bool {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    return t.hasPrefix("/") || t == "~" || t.hasPrefix("~/") || t.hasPrefix("file://")
}

/// Turns pasted or typed text into an absolute path: strips quotes and a trailing
/// newline, expands ~, accepts file:// URLs and backslash-escaped spaces.
func normalizePath(_ s: String) -> String {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if let first = t.split(separator: "\n").first { t = String(first) }
    t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    if t.hasPrefix("file://"), let u = URL(string: t) { t = u.path }
    t = t.replacingOccurrences(of: "\\ ", with: " ")
    t = (t as NSString).expandingTildeInPath
    return (t as NSString).standardizingPath
}

/// One step of the path: ink-muted text that turns ink on hover, the last step in ink.
final class StepButton: NSButton {
    var go = ""
    /// Not lit yet: drawn faint until its hop comes.
    var dim = false { didSet { needsDisplay = true } }
    var onClick: ((String) -> Void)?
    private var hovering = false { didSet { needsDisplay = true } }
    private let last: Bool

    init(title: String, target: String, last: Bool) {
        self.last = last
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        focusRingType = .none
        self.target = self
        action = #selector(clicked)
        font = last ? Theme.sans(13, medium: true) : Theme.sans(13)
        lineBreakMode = .byTruncatingMiddle
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func clicked() { if !last { onClick?(go) } }

    override var intrinsicContentSize: NSSize {
        let s = (title as NSString).size(withAttributes: [.font: font ?? Theme.body])
        return NSSize(width: ceil(s.width) + Theme.Space.s2 * 2, height: 24)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.userInfo?["lw"] != nil }.forEach(removeTrackingArea)   // keep AppKit's own (tooltips)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: ["lw": true]))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        if hovering && !last {
            Theme.hover.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: Theme.Radius.xs, yRadius: Theme.Radius.xs).fill()
        }
        let color = dim ? Theme.inkFaint : ((last || hovering) ? Theme.ink : Theme.inkMuted)
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? Theme.body, .foregroundColor: color]
        let s = NSAttributedString(string: title, attributes: attrs)
        let size = s.size()
        let r = NSRect(x: Theme.Space.s2, y: (bounds.height - size.height) / 2, width: bounds.width - Theme.Space.s2 * 2, height: size.height)
        s.draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

/// The previewed step: faint text in a dashed outline.
final class GhostStep: NSView {
    let title: String
    init(title: String) {
        self.title = title
        super.init(frame: .zero)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }
    private var attrs: [NSAttributedString.Key: Any] { [.font: Theme.sans(13), .foregroundColor: Theme.inkFaint] }
    override var intrinsicContentSize: NSSize {
        let s = (title as NSString).size(withAttributes: attrs)
        return NSSize(width: ceil(s.width) + Theme.Space.s2 * 2, height: 22)
    }
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: Theme.Radius.xs, yRadius: Theme.Radius.xs)
        p.lineWidth = 1
        p.setLineDash([2, 2], count: 2, phase: 0)
        Theme.fig.setStroke(); p.stroke()
        let s = NSAttributedString(string: title, attributes: attrs)
        let size = s.size()
        let r = NSRect(x: Theme.Space.s2, y: (bounds.height - size.height) / 2, width: bounds.width - Theme.Space.s2 * 2, height: size.height)
        s.draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
