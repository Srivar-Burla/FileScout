import AppKit

/// The Home page, shown at launch: Quick access tiles, Recent and Favorites, and
/// drives (disks and cloud drives). The tiles draw at once from what is already
/// known; recent files and drive sizes fill in afterwards, off the main thread.
final class HomeView: NSScrollView {
    var onOpen: ((String) -> Void)?           // folder: go there; file: open it
    var onReveal: ((String) -> Void)?         // show a file in its folder
    var onCaption: ((String) -> Void)?
    var dropOperation: ((NSDraggingInfo, String) -> NSDragOperation)?
    var onDrop: (([URL], String, NSDragOperation) -> Void)?

    fileprivate let canvas = HomeCanvas()

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        documentView = canvas
        canvas.home = self
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = true
        backgroundColor = Theme.bg
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        canvas.relayout(width: contentView.bounds.width)
    }

    /// Rebuilds from the current places, then fills in recent files and drive sizes.
    func refresh() {
        canvas.rebuild()
        canvas.relayout(width: contentView.bounds.width)
        canvas.loadRecent()
        canvas.loadDrives()
    }

    var summary: String { canvas.summary }
}

// MARK: canvas

fileprivate enum Shelf { case recent, favorites }

fileprivate final class HomeCanvas: NSView {
    weak var home: HomeView?
    override var isFlipped: Bool { true }

    private var tiles: [HomeTile] = []
    private var rows: [HomeRow] = []
    private var drives: [DriveRow] = []
    private let tips = TipCard()
    private let quickTitle = HomeCanvas.title("Quick access")
    private let drivesTitle = HomeCanvas.title("Drives")
    private let recentChip = Chip("Recent"), favChip = Chip("Favorites")
    private let empty = EmptyStateView()
    private let listNote = NSTextField(labelWithString: "")
    private var shelf: Shelf = .recent
    private var recent: [(String, Date)] = []
    private var query: NSMetadataQuery?
    private var hoverTile = -1
    private(set) var summary = ""
    private static let pad: CGFloat = 32, tileW: CGFloat = 212, tileH: CGFloat = 64, gap: CGFloat = 12

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        translatesAutoresizingMaskIntoConstraints = true
        for v in [tips, quickTitle, drivesTitle, recentChip, favChip, listNote] as [NSView] { addSubview(v) }
        tips.isHidden = UserDefaults.standard.bool(forKey: "tipsDismissed")
        tips.onClose = { [weak self] in
            UserDefaults.standard.set(true, forKey: "tipsDismissed")
            self?.tips.isHidden = true
            self?.relayout(width: self?.home?.contentView.bounds.width ?? 0)
        }
        listNote.font = Theme.sans(13); listNote.textColor = Theme.inkMuted
        empty.translatesAutoresizingMaskIntoConstraints = true
        empty.isHidden = true
        addSubview(empty)
        recentChip.selected = true
        recentChip.onClick = { [weak self] in self?.pick(.recent) }
        favChip.onClick = { [weak self] in self?.pick(.favorites) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func title(_ s: String) -> NSTextField {
        let t = NSTextField(labelWithString: s)
        t.font = Theme.sans(13, medium: true); t.textColor = Theme.ink
        return t
    }

    // MARK: building

    func rebuild() {
        tiles.forEach { $0.removeFromSuperview() }
        tiles = Home.quickAccess.map { p in
            let t = HomeTile(path: p)
            t.canvas = self
            addSubview(t)
            return t
        }
        rebuildRows()
        updateSummary()
    }

    private func rebuildRows() {
        rows.forEach { $0.removeFromSuperview() }
        let items: [(String, Date?)] = shelf == .recent ? recent.map { ($0.0, $0.1) } : Home.favorites.map { ($0, nil) }
        rows = items.prefix(14).map { item in
            let r = HomeRow(path: item.0, date: item.1, favorite: shelf == .favorites)
            r.canvas = self
            addSubview(r)
            return r
        }
        if shelf == .favorites && items.isEmpty {
            empty.show("Your favorites will show up here", "Select files or folders in the list and press Command-D to star them.", figure: .noFavorites)
        } else {
            empty.isHidden = true
        }
        listNote.stringValue = shelf == .recent && items.isEmpty ? "Files you open show up here." : ""
        relayout(width: home?.contentView.bounds.width ?? bounds.width)
    }

    private func pick(_ s: Shelf) {
        guard s != shelf else { return }
        shelf = s
        recentChip.selected = s == .recent
        favChip.selected = s == .favorites
        rebuildRows()
    }

    func relayout(width w: CGFloat) {
        let pad = HomeCanvas.pad, gap = HomeCanvas.gap
        var y: CGFloat = 24
        if !tips.isHidden {
            tips.frame = NSRect(x: pad, y: y, width: min(w - pad * 2, 760), height: 56)
            y += 56 + 24
        }
        quickTitle.sizeToFit()
        quickTitle.setFrameOrigin(NSPoint(x: pad, y: y))
        y += 30
        let cols = max(1, Int((w - pad * 2 + gap) / (HomeCanvas.tileW + gap)))
        for (i, t) in tiles.enumerated() {
            let c = i % cols, r = i / cols
            t.setFrameOrigin(NSPoint(x: pad + CGFloat(c) * (HomeCanvas.tileW + gap), y: y + CGFloat(r) * (HomeCanvas.tileH + gap)))
        }
        let tileRows = (tiles.count + cols - 1) / cols
        y += CGFloat(tileRows) * (HomeCanvas.tileH + gap) + 16

        recentChip.setFrameOrigin(NSPoint(x: pad, y: y))
        favChip.setFrameOrigin(NSPoint(x: recentChip.frame.maxX + 8, y: y))
        y += 40
        let listW = w - pad * 2
        if !empty.isHidden {
            empty.frame = NSRect(x: pad, y: y, width: listW, height: 300)
            y += 300
        } else if rows.isEmpty {
            listNote.sizeToFit()
            listNote.setFrameOrigin(NSPoint(x: pad + 4, y: y + 4))
            y += 36
        } else {
            for r in rows { r.frame = NSRect(x: pad, y: y, width: listW, height: 30); y += 30 }
        }
        y += 28
        drivesTitle.sizeToFit()
        drivesTitle.setFrameOrigin(NSPoint(x: pad, y: y))
        y += 30
        for d in drives { d.frame = NSRect(x: pad, y: y, width: min(listW, 640), height: 48); y += 52 }
        y += 24
        let h = max(y, home?.contentView.bounds.height ?? 0)
        if frame.size != NSSize(width: w, height: h) { setFrameSize(NSSize(width: w, height: h)) }
    }

    private func updateSummary() {
        summary = "\(tiles.count) places · \(drives.count) drives"
    }

    // MARK: recent files, from Spotlight

    func loadRecent() {
        query?.stop()
        let q = NSMetadataQuery()
        let since = Date().addingTimeInterval(-7 * 24 * 3600)
        q.predicate = NSPredicate(format: "kMDItemLastUsedDate >= %@ AND kMDItemContentType != 'public.folder'", since as NSDate)
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: kMDItemLastUsedDate as String, ascending: false)]
        NotificationCenter.default.addObserver(self, selector: #selector(recentGathered(_:)), name: .NSMetadataQueryDidFinishGathering, object: q)
        query = q
        q.start()
    }

    @objc private func recentGathered(_ n: Notification) {
        guard let q = n.object as? NSMetadataQuery, q === query else { return }
        q.disableUpdates()
        let lib = NSHomeDirectory() + "/Library/"
        var out: [(String, Date)] = []
        for i in 0..<q.resultCount where out.count < 14 {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let p = item.value(forAttribute: kMDItemPath as String) as? String,
                  let d = item.value(forAttribute: kMDItemLastUsedDate as String) as? Date else { continue }
            if p.hasPrefix(lib) || p.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
            out.append((p, d))
        }
        q.stop()
        NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: q)
        query = nil
        recent = out
        if shelf == .recent { rebuildRows() }
    }

    // MARK: drives: disks with free space, then cloud drives

    func loadDrives() {
        DispatchQueue.global(qos: .userInitiated).async {
            let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
            let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
            var disks: [DriveRow.Info] = []
            for v in vols where v.path == "/" || v.path.hasPrefix("/Volumes/") {
                let r = try? v.resourceValues(forKeys: Set(keys))
                disks.append(.init(path: v.path, name: r?.volumeName ?? v.lastPathComponent, detail: "",
                                   total: Int64(r?.volumeTotalCapacity ?? 0), free: Int64(r?.volumeAvailableCapacity ?? 0), cloud: false))
            }
            let clouds = CloudDrive.all().map { c in
                DriveRow.Info(path: c.path, name: c.name, detail: c.account.isEmpty ? "synced to this Mac" : c.account,
                              total: 0, free: 0, cloud: true)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.drives.forEach { $0.removeFromSuperview() }
                self.drives = (disks + clouds).map { info in
                    let d = DriveRow(info)
                    d.canvas = self
                    self.addSubview(d)
                    return d
                }
                self.updateSummary()
                self.relayout(width: self.home?.contentView.bounds.width ?? self.bounds.width)
            }
        }
    }

    // MARK: actions from the parts

    func open(_ p: String) { home?.onOpen?(p) }
    func reveal(_ p: String) { home?.onReveal?(p) }
    func say(_ s: String) { home?.onCaption?(s) }
    func dropOp(_ info: NSDraggingInfo, _ p: String) -> NSDragOperation { home?.dropOperation?(info, p) ?? [] }
    func drop(_ info: NSDraggingInfo, _ p: String, _ op: NSDragOperation) {
        home?.onDrop?(MainWindowController.draggedURLs(info), p, op)
    }
    func unpin(_ p: String) { Home.unpin(p); rebuild(); relayout(width: bounds.width) }
    func unstar(_ p: String) { Home.toggleFavorites([p]); rebuildRows() }
    func star(_ p: String) { Home.toggleFavorites([p]); say("starred \((p as NSString).lastPathComponent)") }

    // MARK: lids: the tile under the pointer lifts fully, its neighbours a third

    override func mouseMoved(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let i = tiles.firstIndex { $0.frame.insetBy(dx: -6, dy: -6).contains(p) } ?? -1
        guard i != hoverTile else { return }
        hoverTile = i
        liftLids()
    }
    override func mouseExited(with e: NSEvent) { hoverTile = -1; liftLids() }

    private func liftLids() {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduce ? 0 : 0.7
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
            for (i, t) in tiles.enumerated() {
                let d = hoverTile < 0 ? 9 : abs(i - hoverTile)
                t.icon.animator().lid = d == 0 ? 1 : (d == 1 ? 0.31 : (d == 2 ? 0.09 : 0))
            }
        }
    }
}

// MARK: a Quick access tile

fileprivate final class HomeTile: NSView {
    let path: String
    weak var canvas: HomeCanvas?
    let icon = LidIcon()
    private var hovering = false { didSet { needsDisplay = true } }
    private var dropHover = false { didSet { needsDisplay = true } }
    private var springTimer: Timer?
    override var isFlipped: Bool { true }

    init(path: String) {
        self.path = path
        super.init(frame: NSRect(x: 0, y: 0, width: 212, height: 64))
        icon.frame = NSRect(x: 14, y: 18, width: 28, height: 28)
        icon.bounds = NSRect(x: 0, y: 0, width: 16, height: 16)
        addSubview(icon)
        registerForDraggedTypes([.fileURL])
        toolTip = path
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel((path as NSString).lastPathComponent)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let card = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        (hovering ? Theme.hover : Theme.surface).setFill(); card.fill()
        if dropHover {
            Theme.ink.setStroke(); card.lineWidth = 1
            card.setLineDash([3, 3], count: 2, phase: 0)
        } else {
            Theme.line.setStroke(); card.lineWidth = 1
        }
        card.stroke()
        let name = (path as NSString).lastPathComponent
        let home = NSHomeDirectory()
        let sub = path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        (name as NSString).draw(with: NSRect(x: 54, y: 14, width: bounds.width - 66, height: 18),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink])
        (sub as NSString).draw(with: NSRect(x: 54, y: 34, width: bounds.width - 66, height: 16),
                               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                               attributes: [.font: Theme.mono(11), .foregroundColor: Theme.inkFaint])
    }

    override func mouseUp(with e: NSEvent) {
        if bounds.contains(convert(e.locationInWindow, from: nil)) { canvas?.open(path) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle: "Open", action: #selector(openIt), keyEquivalent: "").target = self
        m.addItem(withTitle: "Copy path", action: #selector(copyIt), keyEquivalent: "").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Unpin from Quick access", action: #selector(unpinIt), keyEquivalent: "").target = self
        return m
    }
    @objc private func openIt() { canvas?.open(path) }
    @objc private func copyIt() { FileClipboard.copyPaths([path]); canvas?.say("copied path \(path)") }
    @objc private func unpinIt() { canvas?.unpin(path) }

    // Dropping files onto a tile moves (or copies) them into that folder; resting
    // there for 800 ms opens it.
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        let op = canvas?.dropOp(info, path) ?? []
        if !op.isEmpty && !dropHover {
            dropHover = true
            Feedback.shared.play(.aim)
            icon.animator().lid = 1
            springTimer?.invalidate()
            springTimer = Timer.scheduledTimer(withTimeInterval: SpringLoader.delay, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                Feedback.shared.play(.spring)
                self.endDrop()
                self.canvas?.open(self.path)
            }
        }
        return op
    }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { canvas?.dropOp(info, path) ?? [] }
    override func draggingExited(_ info: NSDraggingInfo?) { endDrop() }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let op = canvas?.dropOp(info, path) ?? []
        endDrop()
        guard !op.isEmpty else { return false }
        canvas?.drop(info, path, op)
        return true
    }
    private func endDrop() {
        springTimer?.invalidate(); springTimer = nil
        dropHover = false
        icon.animator().lid = 0
    }
}

// MARK: a recent or favorite file

fileprivate final class HomeRow: NSView {
    let path: String
    let date: Date?
    let favorite: Bool
    weak var canvas: HomeCanvas?
    private var hovering = false { didSet { needsDisplay = true } }
    private let isFolder: Bool
    override var isFlipped: Bool { true }
    private static let rel: RelativeDateTimeFormatter = { let f = RelativeDateTimeFormatter(); f.unitsStyle = .abbreviated; return f }()

    init(path: String, date: Date?, favorite: Bool) {
        self.path = path; self.date = date; self.favorite = favorite
        var dir: ObjCBool = false
        isFolder = FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
            && !["app", "bundle", "pkg"].contains((path as NSString).pathExtension)
        super.init(frame: .zero)
        toolTip = path
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel((path as NSString).lastPathComponent)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true; canvas?.say(path) }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            Theme.hover.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm).fill()
        }
        tinted((isFolder ? LineIcon.folder : LineIcon.file).image, Theme.inkMuted)
            .draw(in: NSRect(x: 10, y: bounds.midY - 8, width: 16, height: 16))
        let name = (path as NSString).lastPathComponent
        let parent = (path as NSString).deletingLastPathComponent
        let home = NSHomeDirectory()
        let where_ = parent.hasPrefix(home) ? "~" + parent.dropFirst(home.count) : parent
        let when = date.map { HomeRow.rel.localizedString(for: $0, relativeTo: Date()) } ?? ""
        let mono: [NSAttributedString.Key: Any] = [.font: Theme.mono(11), .foregroundColor: Theme.inkFaint]
        let whenW = (when as NSString).size(withAttributes: mono).width
        let nameW = min(bounds.width * 0.45, bounds.width - 60)
        (name as NSString).draw(with: NSRect(x: 36, y: 7, width: nameW, height: 18),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: Theme.body, .foregroundColor: Theme.ink])
        (where_ as NSString).draw(with: NSRect(x: 36 + nameW + 16, y: 8, width: max(0, bounds.width - nameW - 70 - whenW), height: 16),
                                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: mono)
        (when as NSString).draw(at: NSPoint(x: bounds.width - 10 - whenW, y: 8), withAttributes: mono)
    }

    override func mouseUp(with e: NSEvent) {
        guard e.clickCount == 2, bounds.contains(convert(e.locationInWindow, from: nil)) else { return }
        canvas?.open(path)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle: "Open", action: #selector(openIt), keyEquivalent: "").target = self
        m.addItem(withTitle: "Show in folder", action: #selector(revealIt), keyEquivalent: "").target = self
        m.addItem(withTitle: "Copy path", action: #selector(copyIt), keyEquivalent: "").target = self
        m.addItem(.separator())
        if favorite {
            m.addItem(withTitle: "Remove from Favorites", action: #selector(unstarIt), keyEquivalent: "").target = self
        } else if !Home.isFavorite(path) {
            m.addItem(withTitle: "Add to Favorites", action: #selector(starIt), keyEquivalent: "").target = self
        }
        if isFolder {
            m.addItem(withTitle: "Pin to Quick access", action: #selector(pinIt), keyEquivalent: "").target = self
        }
        return m
    }
    @objc private func openIt() { canvas?.open(path) }
    @objc private func revealIt() { canvas?.reveal(path) }
    @objc private func copyIt() { FileClipboard.copyPaths([path]); canvas?.say("copied path \(path)") }
    @objc private func unstarIt() { canvas?.unstar(path) }
    @objc private func starIt() { canvas?.star(path) }
    @objc private func pinIt() { Home.pin(path); canvas?.rebuild() }
}

// MARK: a drive: name, a hairline capacity bar, free space; cloud drives say whose

fileprivate final class DriveRow: NSView {
    struct Info { let path: String; let name: String; let detail: String; let total: Int64; let free: Int64; let cloud: Bool }
    let info: Info
    weak var canvas: HomeCanvas?
    private var hovering = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    private static let bytes: ByteCountFormatter = { let f = ByteCountFormatter(); f.countStyle = .file; return f }()

    init(_ info: Info) {
        self.info = info
        super.init(frame: .zero)
        toolTip = info.path
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(info.name)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let card = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        (hovering ? Theme.hover : Theme.surface).setFill(); card.fill()
        Theme.line.setStroke(); card.lineWidth = 1; card.stroke()
        drawGlyph(in: NSRect(x: 14, y: bounds.midY - 9, width: 18, height: 18))
        (info.name as NSString).draw(with: NSRect(x: 44, y: 8, width: bounds.width * 0.5, height: 18),
                                     options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                     attributes: [.font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink])
        let mono: [NSAttributedString.Key: Any] = [.font: Theme.mono(11), .foregroundColor: Theme.inkFaint]
        let detail: String
        if info.cloud {
            detail = info.detail
        } else if info.total > 0 {
            detail = "\(DriveRow.bytes.string(fromByteCount: info.free)) free of \(DriveRow.bytes.string(fromByteCount: info.total))"
        } else {
            detail = ""
        }
        (detail as NSString).draw(with: NSRect(x: 44, y: 27, width: bounds.width * 0.5, height: 16),
                                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: mono)
        guard !info.cloud, info.total > 0 else { return }
        // Capacity: a hairline track with the used part in ink.
        let barW: CGFloat = min(180, bounds.width * 0.3)
        let track = NSRect(x: bounds.width - 16 - barW, y: bounds.midY - 1.5, width: barW, height: 3)
        Theme.figSoft.setFill()
        NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
        let used = CGFloat(Double(info.total - info.free) / Double(info.total))
        let full = used > 0.9
        (full ? Theme.warning : Theme.ink).setFill()
        NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * used, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
    }

    /// A small line glyph: a disk (a rounded slab with a dot) or a cloud.
    private func drawGlyph(in r: NSRect) {
        let p: NSBezierPath
        if info.cloud {
            p = NSBezierPath()
            let b = r.insetBy(dx: 0, dy: 3)
            p.move(to: NSPoint(x: b.minX + 4, y: b.maxY))
            p.line(to: NSPoint(x: b.maxX - 3, y: b.maxY))
            p.appendArc(withCenter: NSPoint(x: b.maxX - 3, y: b.maxY - 3.5), radius: 3.5, startAngle: 90, endAngle: -60, clockwise: true)
            p.appendArc(withCenter: NSPoint(x: b.midX + 1, y: b.minY + 5), radius: 5, startAngle: 10, endAngle: 170, clockwise: true)
            p.appendArc(withCenter: NSPoint(x: b.minX + 4, y: b.maxY - 4), radius: 4, startAngle: -110, endAngle: 90, clockwise: true)
        } else {
            p = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 4), xRadius: 3, yRadius: 3)
            p.appendOval(in: NSRect(x: r.maxX - 6, y: r.midY - 1, width: 2, height: 2))
        }
        p.lineWidth = 1.25
        Theme.inkMuted.setStroke()
        p.stroke()
    }

    override func mouseUp(with e: NSEvent) {
        if bounds.contains(convert(e.locationInWindow, from: nil)) { canvas?.open(info.path) }
    }
}

// MARK: a Linework chip

fileprivate final class Chip: NSView {
    let title: String
    var selected = false { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    private var hovering = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(_ title: String) {
        self.title = title
        let w = (title as NSString).size(withAttributes: [.font: Theme.sans(13, medium: true)]).width + 28
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(w), height: 28))
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { onClick?() } }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        if selected {
            Theme.ink.setFill(); pill.fill()
        } else {
            (hovering ? Theme.hover : Theme.surface).setFill(); pill.fill()
            Theme.line.setStroke(); pill.lineWidth = 1; pill.stroke()
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.sans(13, medium: true), .foregroundColor: selected ? Theme.bg : Theme.inkMuted]
        let s = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2), withAttributes: attrs)
    }
}

// MARK: first-time tips

/// A card on Home until it is dismissed: the few things worth knowing first, and
/// the way to the full guide.
fileprivate final class TipCard: NSView {
    var onClose: (() -> Void)?
    private let guide = NSButton(title: "Open the guide", target: nil, action: nil)
    private let close = GhostButton(.x, "Dismiss tips")
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        guide.isBordered = false
        guide.attributedTitle = NSAttributedString(string: "Open the guide  ⌘/", attributes: [
            .font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink,
            .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.line])
        guide.target = self; guide.action = #selector(openGuide)
        close.target = self; close.action = #selector(dismiss)
        guide.translatesAutoresizingMaskIntoConstraints = true
        close.translatesAutoresizingMaskIntoConstraints = true
        addSubview(guide); addSubview(close)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guide.sizeToFit()
        close.frame = NSRect(x: bounds.width - 40, y: (bounds.height - 34) / 2, width: 34, height: 34)
        guide.setFrameOrigin(NSPoint(x: close.frame.minX - 8 - guide.frame.width, y: (bounds.height - guide.frame.height) / 2))
    }

    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        Theme.sunken.setFill(); card.fill()
        Theme.line.setStroke(); card.lineWidth = 1; card.stroke()
        let textW = max(0, guide.frame.minX - 32)
        let s = NSMutableAttributedString(string: "New here? ", attributes: [.font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink])
        s.append(NSAttributedString(string: "Paste a path to go there, hold Back for history, drag files onto folders, ⌘D to star. Sounds and haptics are in the View menu.",
                                    attributes: [.font: Theme.sans(13), .foregroundColor: Theme.inkMuted]))
        let r = NSRect(x: 16, y: 9, width: textW, height: bounds.height - 16)
        s.draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    @objc private func openGuide() { HelpWindow.shared.show() }
    @objc private func dismiss() { onClose?() }
}
