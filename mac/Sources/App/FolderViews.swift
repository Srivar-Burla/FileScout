import AppKit

/// The ways to look inside a folder, as in Explorer and Finder.
enum ViewMode: String, CaseIterable {
    case icons, list, details, columns

    var icon: LineIcon {
        switch self { case .icons: return .viewIcons; case .list: return .viewList; case .details: return .viewDetails; case .columns: return .viewColumns }
    }
    var title: String {
        switch self { case .icons: return "Icons"; case .list: return "List"; case .details: return "Details"; case .columns: return "Columns" }
    }
    /// ⌘1 to ⌘4, in Finder's order where the views match.
    var key: String {
        switch self { case .icons: return "1"; case .details: return "2"; case .columns: return "3"; case .list: return "4" }
    }
    var tip: String {
        switch self {
        case .icons: return "Icons  ⌘\(key)\nBig previews of photos, videos and PDFs. ⌘+ and ⌘− change the size."
        case .list: return "List  ⌘\(key)\nNames in columns that run across, to see many at once."
        case .details: return "Details  ⌘\(key)\nOne row each, with date, size and kind. Click a heading to sort."
        case .columns: return "Columns  ⌘\(key)\nEach folder in its own column, with a preview of what's selected."
        }
    }
    static let ordered: [ViewMode] = [.icons, .list, .details, .columns]
}

/// Icon sizes for the Icons view: small, medium, large, extra large.
enum IconSize {
    static let points: [CGFloat] = [32, 56, 96, 160]
    static let names = ["small", "medium", "large", "extra large"]
}

/// What a folder is shown as: the view and, for Icons, the size.
struct ViewChoice: Equatable {
    var mode: ViewMode
    var size: Int          // index into IconSize.points
    var text: String { "\(mode.rawValue):\(size)" }
    init(_ mode: ViewMode, _ size: Int = 1) { self.mode = mode; self.size = max(0, min(IconSize.points.count - 1, size)) }
    init?(_ text: String) {
        let p = text.split(separator: ":")
        guard let m = p.first.flatMap({ ViewMode(rawValue: String($0)) }) else { return nil }
        self.init(m, p.count > 1 ? Int(p[1]) ?? 1 : 1)
    }

    private static let perFolderKey = "viewChoices", defaultKey = "viewChoiceDefault"
    static var standard: ViewChoice {
        get { UserDefaults.standard.string(forKey: defaultKey).flatMap(ViewChoice.init) ?? ViewChoice(.details) }
        set { UserDefaults.standard.set(newValue.text, forKey: defaultKey) }
    }
    static func stored(for path: String) -> ViewChoice? {
        (UserDefaults.standard.dictionary(forKey: perFolderKey)?[path] as? String).flatMap(ViewChoice.init)
    }
    static func store(_ c: ViewChoice, for path: String) {
        var d = UserDefaults.standard.dictionary(forKey: perFolderKey) ?? [:]
        d[path] = c.text
        if d.count > 3000 { d.removeAll() }      // keep the memory small
        UserDefaults.standard.set(d, forKey: perFolderKey)
    }
    static func forgetAll() { UserDefaults.standard.removeObject(forKey: perFolderKey) }
}

// MARK: - the view switcher

/// Four line icons in a sunken pill; the one in use sits on a raised plate.
final class ViewSwitch: NSView {
    var onPick: ((ViewMode) -> Void)?
    private var buttons: [ViewMode: ViewButton] = [:]
    var mode: ViewMode = .details { didSet { buttons.forEach { $0.value.on = $0.key == mode } } }
    var isEnabled = true { didSet { buttons.values.forEach { $0.isEnabled = isEnabled } ; needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let stack = NSStackView()
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for m in ViewMode.ordered {
            let b = ViewButton(m.icon, m.tip)
            b.target = self; b.action = #selector(tapped(_:))
            b.tag = ViewMode.ordered.firstIndex(of: m)!
            b.setAccessibilityLabel(m.title + " view")
            buttons[m] = b
            stack.addArrangedSubview(b)
        }
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: Theme.Size.controlSm + 4),
        ])
        mode = .details
        // Never stretch to fill the bar: that drew a long grey band.
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped(_ b: NSButton) { onPick?(ViewMode.ordered[b.tag]) }

    // No well behind the buttons: the one in use carries a raised plate.
    override func draw(_ dirtyRect: NSRect) {}
}

final class ViewButton: GhostButton {
    var on = false { didSet { needsDisplay = true } }
    override init(_ icon: LineIcon, _ label: String) {
        super.init(icon, label)
        constraints.forEach { if $0.firstAttribute == .width || $0.firstAttribute == .height { $0.constant = Theme.Size.controlSm } }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let face = bounds.insetBy(dx: 2, dy: 2)
        if on {
            let p = NSBezierPath(roundedRect: face, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
            Theme.surface.setFill(); p.fill()
            Theme.lineControl.withAlphaComponent(0.6).setStroke(); p.lineWidth = 1; p.stroke()
        } else if isEnabled && hovering {
            Theme.hover.setFill()
            NSBezierPath(roundedRect: face, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm).fill()
        }
        let tint = !isEnabled ? Theme.inkFaint : (on || hovering ? Theme.ink : Theme.inkMuted)
        tinted(icon.image, tint).draw(in: NSRect(x: face.midX - 8, y: face.midY - 8, width: 16, height: 16))
    }
}

// MARK: - icon art with thumbnails

/// Draws an icon, or a Quick Look thumbnail framed by a hairline, centred and
/// fitted into its bounds. Videos get a small play mark.
final class ThumbView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var isThumbnail = false { didSet { needsDisplay = true } }
    var isVideo = false
    var dimmed = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let img = image else { return }
        let alpha: CGFloat = dimmed ? 0.45 : 1
        if !isThumbnail {
            img.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
            return
        }
        let s = img.size
        guard s.width > 0, s.height > 0 else { return }
        let k = min(bounds.width / s.width, bounds.height / s.height)
        let w = s.width * k, h = s.height * k
        let r = NSRect(x: bounds.midX - w / 2, y: bounds.maxY - h - (bounds.height - h) * 0.15, width: w, height: h).integral
        NSGraphicsContext.saveGraphicsState()
        let clip = NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3)
        clip.addClip()
        img.draw(in: r, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        Theme.line.setStroke(); clip.lineWidth = 1; clip.stroke()
        if isVideo {
            let d = min(22, r.width * 0.3)
            let c = NSRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
            NSColor.black.withAlphaComponent(0.45).setFill(); NSBezierPath(ovalIn: c).fill()
            let t = NSBezierPath()
            t.move(to: NSPoint(x: c.minX + d * 0.4, y: c.minY + d * 0.3))
            t.line(to: NSPoint(x: c.minX + d * 0.72, y: c.midY))
            t.line(to: NSPoint(x: c.minX + d * 0.4, y: c.maxY - d * 0.3)); t.close()
            NSColor.white.setFill(); t.fill()
        }
    }
}

/// The icon for an item at a size: a thumbnail when there is one (or once it
/// arrives), otherwise the drawn type icon.
func showIcon(_ view: ThumbView, entry e: Entry, path: String, size: CGFloat, current: @escaping () -> Bool) {
    let t = e.kind == .file ? FileType.of(e) : .generic
    view.isVideo = t == .video
    view.isThumbnail = false
    view.image = Icons.large(for: e, path: path, size: size)
    guard e.kind == .file, size >= 56, t.wantsThumbnail else { return }
    if let img = Thumbnails.shared.thumbnail(for: path, entry: e, size: size, ready: { [weak view] img in
        guard let view = view, current() else { return }
        view.image = img; view.isThumbnail = true
    }) {
        view.image = img; view.isThumbnail = true
    }
}

// MARK: - Icons and List: a grid of items

/// One item in the grid: its icon above (Icons) or beside (List) its name.
final class GridCell: NSView {
    let art = ThumbView()
    let label = NSTextField(wrappingLabelWithString: "")
    var listStyle = false { didSet { needsLayout = true } }
    var iconSize: CGFloat = 56 { didSet { needsLayout = true } }
    var selected = false { didSet { if selected != oldValue { needsDisplay = true; styleLabel() } } }
    var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    var focused = true { didSet { if focused != oldValue { needsDisplay = true } } }
    var path = ""
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = Theme.caption
        label.alignment = .center
        label.maximumNumberOfLines = 2
        label.lineBreakMode = .byTruncatingMiddle
        label.cell?.truncatesLastVisibleLine = true
        label.isSelectable = false
        label.drawsBackground = false
        addSubview(art)
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func styleLabel() { label.textColor = selected ? Theme.ink : (label.textColor == Theme.inkFaint ? Theme.inkFaint : Theme.ink) }

    override func layout() {
        super.layout()
        if listStyle {
            art.frame = NSRect(x: 6, y: (bounds.height - 16) / 2, width: 16, height: 16)
            label.alignment = .left
            label.maximumNumberOfLines = 1
            label.font = Theme.body
            let h: CGFloat = 18
            label.frame = NSRect(x: 28, y: (bounds.height - h) / 2, width: bounds.width - 34, height: h)
        } else {
            art.frame = NSRect(x: (bounds.width - iconSize) / 2, y: 6, width: iconSize, height: iconSize)
            label.alignment = .center
            label.maximumNumberOfLines = 2
            label.font = Theme.caption
            label.frame = NSRect(x: 4, y: art.frame.maxY + 6, width: bounds.width - 8, height: bounds.height - art.frame.maxY - 8)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard selected || hovered else { return }
        let r: NSRect
        if listStyle {
            r = bounds.insetBy(dx: 1, dy: 1)
        } else {
            // Wash the art and the name as one soft plate.
            r = bounds.insetBy(dx: 1, dy: 1)
        }
        let p = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
        if selected {
            (focused ? Theme.glow : Theme.hover).setFill(); p.fill()
            if focused { Theme.focus.withAlphaComponent(0.35).setStroke(); p.lineWidth = 1; p.stroke() }
        } else {
            Theme.sunken.setFill(); p.fill()
        }
    }
}

final class GridItem: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("gridItem")
    var cell: GridCell { view as! GridCell }
    override func loadView() { view = GridCell(frame: .zero) }
    override var isSelected: Bool { didSet { cell.selected = isSelected || highlightState == .forSelection } }
    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { cell.selected = isSelected || highlightState == .forSelection }
    }
}

/// The collection view itself: Return opens, Space previews, Backspace goes up,
/// double-click opens, and a right-click marks the item it lands on.
final class GridCollection: NSCollectionView {
    var onOpen: (() -> Void)?
    var onUp: (() -> Void)?
    var onSpace: (() -> Void)?
    var onClick: ((Int) -> Void)?
    var onFocus: ((Bool) -> Void)?

    override func keyDown(with event: NSEvent) {
        let cmd = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 36, 76: onOpen?()
        case 125 where cmd: onOpen?()
        case 126 where cmd: onUp?()
        case 51 where !cmd: onUp?()
        case 49 where !cmd: onSpace?()
        default: super.keyDown(with: event)
        }
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let i = indexPathForItem(at: p)?.item ?? -1
        onClick?(i)
        super.mouseDown(with: event)
        if event.clickCount == 2 && i >= 0 { onOpen?() }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        let i = indexPathForItem(at: p)?.item ?? -1
        if i >= 0 && !selectionIndexPaths.contains(IndexPath(item: i, section: 0)) {
            let set: Set<IndexPath> = [IndexPath(item: i, section: 0)]
            selectionIndexPaths = set
            delegate?.collectionView?(self, didSelectItemsAt: set)
        }
        onClick?(i)
        return menu
    }
    override func becomeFirstResponder() -> Bool { onFocus?(true); return super.becomeFirstResponder() }
    override func resignFirstResponder() -> Bool { onFocus?(false); return super.resignFirstResponder() }
}

/// Icons and List views over the same items as the Details table. The table
/// stays the single record of what is selected; the grid mirrors it both ways.
final class FileGrid: NSView, NSCollectionViewDataSource, NSCollectionViewDelegate, NSCollectionViewDelegateFlowLayout {
    let scroll = NSScrollView()
    let collection = GridCollection()
    private(set) var listStyle = false
    private(set) var iconSize: CGFloat = 56
    private var hover = -1
    private var mirroring = false
    /// The item last clicked or right-clicked, for the menu's actions.
    private(set) var clicked = -1

    var count: () -> Int = { 0 }
    var item: (Int) -> (String, Entry)? = { _ in nil }
    var isCut: (String) -> Bool = { _ in false }
    var onSelect: ((IndexSet) -> Void)?
    var onHover: ((Int) -> Void)?
    var folderAt: (Int) -> String? = { _ in nil }
    var here: () -> String? = { nil }
    var dropOperation: ((NSDraggingInfo, String) -> NSDragOperation)?
    var onDrop: (([URL], String, NSDragOperation) -> Bool)?

    var onOpen: (() -> Void)? { get { collection.onOpen } set { collection.onOpen = newValue } }
    var onUp: (() -> Void)? { get { collection.onUp } set { collection.onUp = newValue } }
    var onSpace: (() -> Void)? { get { collection.onSpace } set { collection.onSpace = newValue } }

    init() {
        super.init(frame: .zero)
        collection.dataSource = self
        collection.delegate = self
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.allowsEmptySelection = true
        collection.backgroundColors = [Theme.bg]
        collection.registerForDraggedTypes([.fileURL])
        collection.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        collection.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        collection.onClick = { [weak self] i in self?.clicked = i }
        collection.onFocus = { [weak self] f in self?.visibleCells().forEach { $0.focused = f } }
        setLayout()
        // A collection view made in code starts with a zero frame, and a flow
        // layout with no width lays out nothing: give it a size and let it follow
        // the scroll view across (Icons) or down (List).
        collection.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        collection.autoresizingMask = [.width]
        scroll.documentView = collection
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.bg
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        scroll.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                              owner: self, userInfo: ["lw": true]))
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Keeps the collection as wide (Icons) or as tall (List) as what shows of it.
    override func layout() {
        super.layout()
        let size = scroll.contentSize
        guard size.width > 0, size.height > 0 else { return }
        var f = collection.frame
        if listStyle { if f.height != size.height { f.size.height = size.height; collection.frame = f; collection.collectionViewLayout?.invalidateLayout() } }
        else if f.width != size.width { f.size.width = size.width; collection.frame = f; collection.collectionViewLayout?.invalidateLayout() }
    }

    /// A new layout resets the collection view's list of item classes, and
    /// without it AppKit looks for a nib named after the item and crashes:
    /// register the item class again every time the layout changes.
    private func setLayout() {
        collection.collectionViewLayout = makeLayout()
        collection.register(GridItem.self, forItemWithIdentifier: GridItem.id)
    }

    private func makeLayout() -> NSCollectionViewFlowLayout {
        let l = NSCollectionViewFlowLayout()
        if listStyle {
            l.scrollDirection = .horizontal
            l.itemSize = NSSize(width: 250, height: 26)
            l.minimumInteritemSpacing = 0
            l.minimumLineSpacing = 12
            l.sectionInset = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        } else {
            l.scrollDirection = .vertical
            let w = max(88, iconSize + 36)
            l.itemSize = NSSize(width: w, height: iconSize + 12 + (iconSize >= 96 ? 40 : 36))
            l.minimumInteritemSpacing = iconSize >= 96 ? 10 : 6
            l.minimumLineSpacing = iconSize >= 96 ? 12 : 8
            l.sectionInset = NSEdgeInsets(top: 14, left: 16, bottom: 16, right: 16)
        }
        return l
    }

    func configure(list: Bool, iconSize: CGFloat) {
        guard list != listStyle || iconSize != self.iconSize else { return }
        listStyle = list
        self.iconSize = iconSize
        scroll.hasHorizontalScroller = list
        scroll.hasVerticalScroller = !list
        collection.autoresizingMask = list ? [.height] : [.width]
        let size = scroll.contentSize
        collection.frame = NSRect(x: 0, y: 0, width: max(size.width, 1), height: max(size.height, 1))
        setLayout()
        reload()
    }

    // MARK: data

    private var lastReload: CFTimeInterval = 0
    private var reloadQueued = false

    /// Reloads, at most every 150 ms while a big folder is still arriving.
    func reload(throttled: Bool = false) {
        guard !isHidden || !throttled else { return }
        if throttled {
            let wait = 0.15 - (CACurrentMediaTime() - lastReload)
            if wait > 0 {
                if !reloadQueued {
                    reloadQueued = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.reloadQueued = false; self?.reload() }
                }
                return
            }
        }
        lastReload = CACurrentMediaTime()
        hover = -1
        collection.reloadData()
    }

    /// Mirrors the table's selection without calling back.
    func select(_ rows: IndexSet) {
        let n = collection.numberOfItems(inSection: 0)
        let want = Set(rows.filter { $0 < n }.map { IndexPath(item: $0, section: 0) })
        guard want != collection.selectionIndexPaths else { return }
        mirroring = true
        collection.selectionIndexPaths = want
        mirroring = false
    }

    func scrollTo(_ row: Int) {
        guard row >= 0, row < collection.numberOfItems(inSection: 0) else { return }
        collection.scrollToItems(at: [IndexPath(item: row, section: 0)], scrollPosition: listStyle ? .nearestVerticalEdge : .nearestHorizontalEdge)
    }

    func labelField(_ row: Int) -> NSTextField? {
        scrollTo(row)
        collection.layoutSubtreeIfNeeded()
        return (collection.item(at: IndexPath(item: row, section: 0)) as? GridItem)?.cell.label
    }

    func setHover(_ i: Int) {
        guard i != hover else { return }
        cell(hover)?.hovered = false
        hover = i
        cell(i)?.hovered = true
    }

    private func cell(_ i: Int) -> GridCell? {
        guard i >= 0 else { return nil }
        return (collection.item(at: IndexPath(item: i, section: 0)) as? GridItem)?.cell
    }
    private func visibleCells() -> [GridCell] { collection.visibleItems().compactMap { ($0 as? GridItem)?.cell } }

    func collectionView(_ cv: NSCollectionView, numberOfItemsInSection section: Int) -> Int { count() }

    func collectionView(_ cv: NSCollectionView, itemForRepresentedObjectAt ip: IndexPath) -> NSCollectionViewItem {
        let it = cv.makeItem(withIdentifier: GridItem.id, for: ip) as! GridItem
        let c = it.cell
        guard let (p, e) = item(ip.item) else { return it }
        c.listStyle = listStyle
        c.iconSize = listStyle ? 16 : iconSize
        c.path = p
        c.hovered = ip.item == hover
        c.focused = cv.window?.firstResponder === cv
        let cut = isCut(p)
        c.label.stringValue = e.name
        c.label.textColor = cut ? Theme.inkFaint : (e.hidden ? Theme.inkMuted : Theme.ink)
        c.art.dimmed = cut || e.hidden
        if listStyle {
            c.art.isThumbnail = false
            c.art.image = Icons.isTemplate(e) ? tinted(Icons.icon(for: e, in: (p as NSString).deletingLastPathComponent), Theme.inkMuted)
                                              : Icons.icon(for: e, in: (p as NSString).deletingLastPathComponent)
        } else {
            showIcon(c.art, entry: e, path: p, size: iconSize, current: { [weak c] in c?.path == p })
        }
        c.toolTip = nil
        c.needsLayout = true
        return it
    }

    func collectionView(_ cv: NSCollectionView, didSelectItemsAt ips: Set<IndexPath>) { selectionChanged() }
    func collectionView(_ cv: NSCollectionView, didDeselectItemsAt ips: Set<IndexPath>) { selectionChanged() }
    private func selectionChanged() {
        guard !mirroring else { return }
        onSelect?(IndexSet(collection.selectionIndexPaths.map { $0.item }))
    }

    // MARK: pointer

    override func mouseMoved(with event: NSEvent) {
        let p = collection.convert(event.locationInWindow, from: nil)
        let i = collection.indexPathForItem(at: p)?.item ?? -1
        guard i != hover else { return }
        setHover(i)
        onHover?(i)
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { setHover(-1); onHover?(-1) }

    // MARK: drag and drop

    func collectionView(_ cv: NSCollectionView, canDragItemsAt ips: Set<IndexPath>, with event: NSEvent) -> Bool { true }

    func collectionView(_ cv: NSCollectionView, pasteboardWriterForItemAt ip: IndexPath) -> NSPasteboardWriting? {
        item(ip.item).map { URL(fileURLWithPath: $0.0) as NSURL }
    }

    func collectionView(_ cv: NSCollectionView, validateDrop info: NSDraggingInfo,
                        proposedIndexPath ip: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
                        dropOperation op: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        if op.pointee == .on, let f = folderAt(ip.pointee.item), let d = dropOperation?(info, f), !d.isEmpty { return d }
        guard let h = here() else { return [] }
        return dropOperation?(info, h) ?? []
    }

    func collectionView(_ cv: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath ip: IndexPath,
                        dropOperation op: NSCollectionView.DropOperation) -> Bool {
        let target = (op == .on ? folderAt(ip.item) : nil) ?? here()
        guard let t = target, let d = dropOperation?(info, t), !d.isEmpty else { return false }
        return onDrop?(MainWindowController.draggedURLs(info), t, d) ?? false
    }
}

// MARK: - Columns

/// A table in a column: arrows move between columns, like Finder.
final class ColumnTable: FileTable {
    var onLeft: (() -> Void)?
    var onRight: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: onLeft?()
        case 124: onRight?()
        default: super.keyDown(with: event)
        }
    }
}

/// One folder's column.
final class ColumnPane: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let folder: String
    let scroll = NSScrollView()
    let table = ColumnTable()
    /// Live panes read the open folder's items; others hold their own.
    var count: () -> Int = { 0 }
    var entry: (Int) -> Entry? = { _ in nil }
    var entries: [Entry] = [] { didSet { table.reloadData() } }
    var isCut: (String) -> Bool = { _ in false }
    var onGo: ((String, String?) -> Void)?
    var dropOperation: ((NSDraggingInfo, String) -> NSDragOperation)?
    var onDrop: (([URL], String, NSDragOperation) -> Bool)?
    let live: Bool

    init(folder: String, live: Bool) {
        self.folder = folder
        self.live = live
        super.init(frame: .zero)
        if !live {
            count = { [unowned self] in self.entries.count }
            entry = { [unowned self] i in i < self.entries.count ? self.entries[i] : nil }
        }
        let c = NSTableColumn(identifier: .init("name"))
        c.resizingMask = .autoresizingMask
        table.addTableColumn(c)
        table.headerView = nil
        table.style = .fullWidth
        table.rowHeight = 26
        table.intercellSpacing = .zero
        table.backgroundColor = Theme.bg
        table.focusRingType = .none
        table.allowsMultipleSelection = live
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        table.draggingDestinationFeedbackStyle = .none
        if !live { table.target = self; table.action = #selector(clicked) }
        scroll.documentView = table
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.bg
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        scroll.frame = NSRect(x: 0, y: 0, width: bounds.width - 1, height: bounds.height)
        table.sizeLastColumnToFit()
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.bg.setFill(); bounds.fill()
        Theme.line.setFill(); NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height).fill()
    }

    func path(_ i: Int) -> String? { entry(i).map { (folder as NSString).appendingPathComponent($0.name) } }

    func opensAsFolder(_ i: Int) -> String? {
        guard let e = entry(i), let p = path(i) else { return nil }
        if e.kind == .folder && !Icons.isBundle(e) { return p }
        var isDir: ObjCBool = false
        if e.kind == .link, FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue { return (p as NSString).resolvingSymlinksInPath }
        return nil
    }

    /// Marks the next folder along the path, without taking the focus.
    func mark(_ name: String?) {
        guard let name = name, let i = (0..<count()).first(where: { entry($0)?.name == name }) else { table.deselectAll(nil); return }
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    @objc private func clicked() {
        let r = table.clickedRow
        guard r >= 0, let e = entry(r) else { return }
        if let f = opensAsFolder(r) { onGo?(f, nil) } else { onGo?(folder, e.name) }
    }

    func numberOfRows(in tv: NSTableView) -> Int { count() }

    func tableView(_ tv: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        (tv.makeView(withIdentifier: .init("row"), owner: nil) as? LineRowView) ?? { let r = LineRowView(); r.identifier = .init("row"); return r }()
    }

    func tableView(_ tv: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
        guard let e = entry(row), let p = path(row) else { return nil }
        let cell = (tv.makeView(withIdentifier: .init("colcell"), owner: nil) as? ColumnCell) ?? ColumnCell()
        cell.identifier = .init("colcell")
        let icon = Icons.icon(for: e, in: folder)
        cell.imageView?.image = icon
        cell.imageView?.contentTintColor = Icons.isTemplate(e) ? Theme.inkMuted : nil
        cell.imageView?.alphaValue = isCut(p) ? 0.45 : 1
        cell.textField?.stringValue = e.name
        cell.textField?.textColor = isCut(p) ? Theme.inkFaint : (e.hidden ? Theme.inkMuted : Theme.ink)
        cell.chevron.isHidden = opensAsFolder(row) == nil
        return cell
    }

    func tableView(_ tv: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        path(row).map { URL(fileURLWithPath: $0) as NSURL }
    }

    func tableView(_ tv: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        if op == .on, let f = opensAsFolder(row), let d = dropOperation?(info, f), !d.isEmpty { return d }
        tv.setDropRow(-1, dropOperation: .on)
        return dropOperation?(info, folder) ?? []
    }

    func tableView(_ tv: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation op: NSTableView.DropOperation) -> Bool {
        let target = (row >= 0 ? opensAsFolder(row) : nil) ?? folder
        guard let d = dropOperation?(info, target), !d.isEmpty else { return false }
        return onDrop?(MainWindowController.draggedURLs(info), target, d) ?? false
    }
}

final class ColumnCell: NSTableCellView {
    let chevron = NSImageView()
    init() {
        super.init(frame: .zero)
        let iv = NSImageView(), tf = NSTextField(labelWithString: "")
        tf.font = Theme.body
        tf.lineBreakMode = .byTruncatingMiddle
        chevron.image = LineIcon.forward.image
        chevron.contentTintColor = Theme.inkFaint
        for v in [iv, tf, chevron] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        imageView = iv; textField = tf
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), iv.centerYAnchor.constraint(equalTo: centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 16), iv.heightAnchor.constraint(equalToConstant: 16),
            tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8), tf.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.leadingAnchor.constraint(greaterThanOrEqualTo: tf.trailingAnchor, constant: 4),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8), chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 11), chevron.heightAnchor.constraint(equalToConstant: 11),
        ])
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// The last column when one file is selected: a big preview and the facts.
final class PreviewPane: NSView {
    let art = ThumbView()
    let name = NSTextField(wrappingLabelWithString: "")
    let facts = NSTextField(wrappingLabelWithString: "")
    private(set) var path = ""
    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        name.font = Theme.heading; name.textColor = Theme.ink; name.alignment = .center
        name.maximumNumberOfLines = 3; name.lineBreakMode = .byTruncatingMiddle
        facts.font = Theme.caption; facts.textColor = Theme.inkMuted
        [art, name, facts].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    private static let date: DateFormatter = { let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f }()

    func show(path p: String, entry e: Entry) {
        path = p
        showIcon(art, entry: e, path: p, size: 160, current: { [weak self] in self?.path == p })
        name.stringValue = e.name
        var rows: [(String, String)] = [("Kind", Icons.kindName(for: e))]
        if e.size >= 0 { rows.append(("Size", ByteCountFormatter.string(fromByteCount: e.size, countStyle: .file))) }
        rows.append(("Modified", PreviewPane.date.string(from: Date(timeIntervalSince1970: e.modified))))
        if let a = try? FileManager.default.attributesOfItem(atPath: p), let c = a[.creationDate] as? Date {
            rows.append(("Created", PreviewPane.date.string(from: c)))
        }
        let t = NSMutableAttributedString()
        for (k, (label, value)) in rows.enumerated() {
            t.append(NSAttributedString(string: label + "\n", attributes: [.font: Theme.mono(11), .foregroundColor: Theme.inkFaint]))
            t.append(NSAttributedString(string: value + (k < rows.count - 1 ? "\n\n" : ""), attributes: [.font: Theme.caption, .foregroundColor: Theme.ink]))
        }
        facts.attributedStringValue = t
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width - 40
        art.frame = NSRect(x: (bounds.width - 160) / 2, y: 28, width: 160, height: 160)
        let nh = name.sizeThatFits(NSSize(width: w, height: 80)).height
        name.frame = NSRect(x: 20, y: art.frame.maxY + 14, width: w, height: nh)
        let fh = facts.sizeThatFits(NSSize(width: w, height: 400)).height
        facts.frame = NSRect(x: 20, y: name.frame.maxY + 18, width: w, height: fh)
    }
    override func draw(_ dirtyRect: NSRect) { Theme.bg.setFill(); bounds.fill() }
}

private final class FlippedDoc: NSView { override var isFlipped: Bool { true } }

/// Columns: each folder on the way from the top of this place down to the open
/// folder in its own column, then a column for what is selected.
final class ColumnsView: NSView {
    let scroll = NSScrollView()
    private let doc = FlippedDoc()
    private var panes: [ColumnPane] = []
    private var extra: NSView?          // a folder's column, or the preview
    private var cache: [String: [Entry]] = [:]
    private var readToken = 0
    static let paneWidth: CGFloat = 230, previewWidth: CGFloat = 280

    var liveCount: () -> Int = { 0 }
    var liveEntry: (Int) -> Entry? = { _ in nil }
    var order: () -> SortOrder = { SortOrder() }
    var showHidden: () -> Bool = { false }
    var isCut: (String) -> Bool = { _ in false }
    var onGo: ((String, String?) -> Void)?
    var onSelect: ((IndexSet) -> Void)?
    var onOpen: (() -> Void)?
    var onUp: (() -> Void)?
    var onSpace: (() -> Void)?
    var contextMenu: NSMenu?
    var dropOperation: ((NSDraggingInfo, String) -> NSDragOperation)?
    var onDrop: (([URL], String, NSDragOperation) -> Bool)?
    private var mirroring = false
    private var settings: (SortOrder, Bool)?

    var live: ColumnPane? { panes.last }
    var liveClicked: Int { live?.table.clickedRow ?? -1 }

    init() {
        super.init(frame: .zero)
        scroll.documentView = doc
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.bg
        addSubview(scroll)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Where the columns start: the home folder, the drive, or the top of the disk.
    static func root(for p: String) -> String {
        let home = NSHomeDirectory()
        if p == home || p.hasPrefix(home + "/") { return home }
        let parts = p.split(separator: "/")
        if parts.first == "Volumes", parts.count >= 2 { return "/Volumes/" + parts[1] }
        return "/"
    }

    static func chain(to p: String) -> [String] {
        let root = root(for: p)
        var out = [root]
        guard p != root else { return out }
        let rest = root == "/" ? String(p.dropFirst()) : String(p.dropFirst(root.count + 1))
        var cur = root
        for part in rest.split(separator: "/") {
            cur = (cur as NSString).appendingPathComponent(String(part))
            out.append(cur)
        }
        return out
    }

    /// Shows the columns down to `path`; keeps the ones already there.
    func show(path: String) {
        let now = (order(), showHidden())
        if settings == nil || settings!.0 != now.0 || settings!.1 != now.1 { cache.removeAll(); settings = now }
        let chain = ColumnsView.chain(to: path)
        if panes.map({ $0.folder }) == chain {
            live?.table.reloadData()
            mirrorSelection()
            return
        }
        // The old open folder becomes a plain column: keep what it already shows.
        if let l = live, chain.contains(l.folder), l.folder != path {
            cache[l.folder] = (0..<l.count()).compactMap { l.entry($0) }
        }
        panes.forEach { $0.removeFromSuperview() }
        panes = chain.enumerated().map { i, f in makePane(f, live: i == chain.count - 1) }
        for (i, pane) in panes.enumerated() where !pane.live {
            let next = (chain[i + 1] as NSString).lastPathComponent
            load(pane) { $0.mark(next) }
        }
        setExtra(nil)
        needsLayout = true
        layoutSubtreeIfNeeded()
        scrollToEnd()
    }

    private func makePane(_ f: String, live: Bool) -> ColumnPane {
        let p = ColumnPane(folder: f, live: live)
        p.isCut = { [weak self] path in self?.isCut(path) ?? false }
        p.onGo = { [weak self] f, sel in self?.onGo?(f, sel) }
        p.dropOperation = { [weak self] i, f in self?.dropOperation?(i, f) ?? [] }
        p.onDrop = { [weak self] u, f, o in self?.onDrop?(u, f, o) ?? false }
        p.table.menu = live ? contextMenu : nil
        if live {
            p.count = { [weak self] in self?.liveCount() ?? 0 }
            p.entry = { [weak self] i in self?.liveEntry(i) }
            p.table.doubleAction = #selector(liveDoubleClick)
            p.table.target = self
            p.table.onOpen = { [weak self] in self?.onOpen?() }
            p.table.onUp = { [weak self] in self?.onUp?() }
            p.table.onLeft = { [weak self] in self?.onUp?() }
            p.table.onRight = { [weak self] in
                guard let self = self, let l = self.live, l.table.selectedRowIndexes.count == 1,
                      l.opensAsFolder(l.table.selectedRow) != nil else { return }
                self.onOpen?()
            }
            p.table.onSpace = { [weak self] in self?.onSpace?() }
            NotificationCenter.default.addObserver(self, selector: #selector(liveSelectionChanged(_:)),
                                                   name: NSTableView.selectionDidChangeNotification, object: p.table)
        }
        doc.addSubview(p)
        return p
    }

    @objc private func liveDoubleClick() { if (live?.table.clickedRow ?? -1) >= 0 { onOpen?() } }

    @objc private func liveSelectionChanged(_ n: Notification) {
        guard let l = live, (n.object as? NSTableView) === l.table else { return }
        if !mirroring { onSelect?(l.table.selectedRowIndexes) }
        updateExtra()
    }

    private func load(_ pane: ColumnPane, then: @escaping (ColumnPane) -> Void) {
        if let c = cache[pane.folder] { pane.entries = c; then(pane); return }
        let f = pane.folder, ord = order(), hidden = showHidden()
        readToken += 1
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak pane] in
            var all: [Entry] = []
            _ = try? DirReader.read(path: f, includeHidden: hidden) { all.append(contentsOf: $0) }
            if !hidden { all.removeAll { $0.hidden } }
            ord.sort(&all)
            DispatchQueue.main.async {
                guard let self = self, let pane = pane else { return }
                self.cache[f] = all
                pane.entries = all
                then(pane)
            }
        }
    }

    /// Mirrors the table's selection into the open folder's column.
    func select(_ rows: IndexSet) {
        guard let l = live else { return }
        let n = l.count()
        let want = IndexSet(rows.filter { $0 < n })
        guard want != l.table.selectedRowIndexes else { return }
        mirroring = true
        l.table.selectRowIndexes(want, byExtendingSelection: false)
        mirroring = false
        updateExtra()
    }
    var selectionSource: () -> IndexSet = { IndexSet() }
    private func mirrorSelection() { select(selectionSource()) }

    func scrollTo(_ row: Int) { live?.table.scrollRowToVisible(row) }

    func liveField(_ row: Int) -> NSTextField? {
        guard let l = live else { return nil }
        l.table.scrollRowToVisible(row)
        return (l.table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField
    }

    func focus() { if let l = live { window?.makeFirstResponder(l.table) } }

    // MARK: the column after the open folder

    private func updateExtra() {
        guard let l = live else { return }
        let rows = l.table.selectedRowIndexes
        guard rows.count == 1, let r = rows.first, let e = l.entry(r), let p = l.path(r) else { setExtra(nil); return }
        if let f = l.opensAsFolder(r) {
            if let pane = extra as? ColumnPane, pane.folder == f { return }
            let pane = makePane(f, live: false)
            pane.removeFromSuperview()
            setExtra(pane)
            load(pane) { _ in }
        } else {
            if let pv = extra as? PreviewPane, pv.path == p { return }
            let pv = (extra as? PreviewPane) ?? PreviewPane()
            pv.show(path: p, entry: e)
            if extra !== pv { setExtra(pv) }
        }
    }

    private func setExtra(_ v: NSView?) {
        if extra === v { return }
        extra?.removeFromSuperview()
        extra = v
        if let v = v { doc.addSubview(v) }
        needsLayout = true
        layoutSubtreeIfNeeded()
        if v != nil { scrollToEnd() }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        let h = scroll.contentSize.height
        var x: CGFloat = 0
        for p in panes { p.frame = NSRect(x: x, y: 0, width: ColumnsView.paneWidth, height: h); x += ColumnsView.paneWidth }
        if let e = extra {
            let w = e is PreviewPane ? ColumnsView.previewWidth : ColumnsView.paneWidth
            e.frame = NSRect(x: x, y: 0, width: w, height: h); x += w
        }
        doc.frame = NSRect(x: 0, y: 0, width: max(x, scroll.contentSize.width), height: h)
    }

    private func scrollToEnd() {
        let maxX = max(0, doc.frame.width - scroll.contentSize.width)
        scroll.contentView.scroll(to: NSPoint(x: maxX, y: 0))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func draw(_ dirtyRect: NSRect) { Theme.bg.setFill(); bounds.fill() }
}
