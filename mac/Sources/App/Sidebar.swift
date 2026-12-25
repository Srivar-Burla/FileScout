import AppKit

/// The tree's outline view, which reports when a drag leaves it.
final class DropOutline: NSOutlineView {
    var onDragExit: (() -> Void)?
    var onMenu: ((Int) -> NSMenu?)?
    override func draggingExited(_ sender: NSDraggingInfo?) { super.draggingExited(sender); onDragExit?() }
    /// Right-click (or Control-click) on a folder in the tree: its menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?(row(at: convert(event.locationInWindow, from: nil)))
    }
}

final class Node {
    let path: String
    let name: String
    let isGroup: Bool
    var children: [Node]? { didSet { stamp &+= 1 } }
    var loading = false
    /// Whether it holds a folder the tree would show, looked up before it is opened.
    /// nil: not looked up yet, or it can't be told without opening it.
    var hasSubfolders: Bool?
    var looking = false
    private(set) var stamp = 0         // changes with `children`, so a late lookup can tell it is out of date
    var waiters: [() -> Void] = []     // walks waiting for this node's subfolders
    init(path: String, name: String, isGroup: Bool = false, children: [Node]? = nil) {
        self.path = path; self.name = name; self.isGroup = isGroup; self.children = children
    }
}

/// The folder tree on the left. Children are read (folders only) the first time a
/// node is expanded, on a background queue.
final class Sidebar: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = DropOutline()
    var menuFor: ((String) -> NSMenu?)?
    /// Set by the window: what a drop on `folder` would do, and doing it.
    var dropOperation: ((NSDraggingInfo, String) -> NSDragOperation)?
    var onDrop: (([URL], String, NSDragOperation, @escaping () -> Void) -> Bool)?
    private let spring = SpringLoader()
    let scroll = NSScrollView()
    var onSelect: ((String) -> Void)?
    private var groups: [Node] = []
    private var revealing = false
    private let plate = SelectionPlate()
    private var hoverRow = -1
    private var lids: [Int: CGFloat] = [:]
    private weak var peeked: LineRowView?
    private static let falloff: [CGFloat] = [1, 0.31, 0.09]
    private let queue = DispatchQueue(label: "filescout.tree", qos: .userInitiated)

    override init() {
        super.init()
        let col = NSTableColumn(identifier: .init("tree"))
        col.resizingMask = .autoresizingMask
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.style = .plain
        outline.selectionHighlightStyle = .regular
        outline.floatsGroupRows = false
        outline.rowHeight = 28
        outline.indentationPerLevel = Theme.Space.s3
        outline.intercellSpacing = NSSize(width: 0, height: 2)
        outline.autoresizesOutlineColumn = false
        outline.backgroundColor = Theme.sunken
        outline.dataSource = self
        outline.delegate = self
        outline.focusRingType = .none
        outline.target = self
        outline.action = #selector(clicked)
        outline.registerForDraggedTypes([.fileURL])
        outline.draggingDestinationFeedbackStyle = .none
        outline.onDragExit = { [weak self] in self?.endDrag() }
        outline.onMenu = { [weak self] r in
            guard let self = self, r >= 0, let n = self.outline.item(atRow: r) as? Node, !n.isGroup else { return nil }
            return self.menuFor?(n.path)
        }
        plate.isHidden = true
        plate.wantsLayer = true
        plate.layer?.zPosition = -1
        outline.addSubview(plate, positioned: .below, relativeTo: nil)
        // On the scroll view, not the outline: NSTableView resets its own tracking areas,
        // which dropped this one, so the tree never saw the pointer.
        scroll.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil))
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.sunken
        buildRoots()
    }

    func buildRoots() {
        let home = NSHomeDirectory()
        var places: [Node] = [Node(path: Home.key, name: "Home", children: []),
                              Node(path: home, name: (home as NSString).lastPathComponent)]
        for sub in ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"] {
            let p = home + "/" + sub
            if FileManager.default.fileExists(atPath: p) { places.append(Node(path: p, name: sub)) }
        }
        places.append(Node(path: "/Applications", name: "Applications"))
        places.append(Node(path: MainWindowController.trashPath, name: "Trash", children: []))
        var drives: [Node] = [Node(path: "/", name: FileManager.default.displayName(atPath: "/"))]
        let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        for v in vols where v.path.hasPrefix("/Volumes/") {
            drives.append(Node(path: v.path, name: v.lastPathComponent))
        }
        groups = [Node(path: "", name: "Places", isGroup: true, children: places)]
        let clouds = CloudDrive.all().map { c in Node(path: c.path, name: c.name) }
        if !clouds.isEmpty { groups.append(Node(path: "", name: "Cloud", isGroup: true, children: clouds)) }
        groups.append(Node(path: "", name: "Drives", isGroup: true, children: drives))
        outline.reloadData()
        for g in groups { outline.expandItem(g) }
        if !watchingActive {
            watchingActive = true
            // Folders may have been added or emptied in another app meanwhile.
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.recheckArrows()
            }
        }
        if let w = wanted { reveal(w) }     // the list may have opened somewhere before the tree was built
    }

    /// The place the list last asked the tree to show.
    private var wanted: String?

    private func load(_ node: Node, then: (() -> Void)? = nil) {
        if node.children != nil { then?(); return }
        // Already reading: wait for it rather than dropping the walk (a tree click
        // and the list's go(to:) both reveal the same folder at once).
        if let t = then { node.waiters.append(t) }
        if node.loading { return }
        node.loading = true
        read(node.path) { [weak self] names in
            guard let self = self else { return }
            node.children = self.merge(names, into: node)
            node.loading = false
            self.outline.reloadItem(node, reloadChildren: true)
            self.placePlate(animated: false)
            let w = node.waiters; node.waiters = []
            w.forEach { $0() }
        }
    }

    /// Subfolder names of `path`, read off the main thread, sorted, bundles left out.
    private func read(_ path: String, then: @escaping ([String]) -> Void) {
        queue.async {
            var names = [Entry]()
            _ = try? DirReader.read(path: path, foldersOnly: true, includeHidden: false) { names.append(contentsOf: $0) }
            names = names.filter(Sidebar.shows)
            SortOrder().sort(&names)
            let out = names.map { $0.name }
            DispatchQueue.main.async { then(out) }
        }
    }

    /// Bundles (Something.app) are files to people; keep them out of the tree.
    private static func shows(_ e: Entry) -> Bool {
        let x = e.fileExtension
        return x != "app" && x != "bundle" && x != "photoslibrary"
    }

    // MARK: which folders get an arrow

    private var watchingActive = false
    private let lookQueue = DispatchQueue(label: "filescout.tree.arrows", qos: .userInitiated)
    /// Other drives look on their own queue: one that is asleep or unreachable
    /// must not hold up the arrows of everything else.
    private let driveLookQueue = DispatchQueue(label: "filescout.tree.arrows.drives", qos: .utility)

    /// Finds out whether `node` holds any folder the tree would show, and gives it an
    /// arrow only if it does. Runs for rows as they come on screen.
    private func lookInside(_ node: Node) {
        guard !node.isGroup, !node.looking, !node.loading,
              node.path != Home.key, node.path != MainWindowController.trashPath else { return }
        node.looking = true
        let path = node.path, stamp = node.stamp
        (path.hasPrefix("/Volumes/") ? driveLookQueue : lookQueue).async {
            let found = Sidebar.holdsFolders(path)
            DispatchQueue.main.async { [weak self] in
                node.looking = false
                guard let self = self, let found = found, !node.loading, node.stamp == stamp else { return }
                let had = self.outlineView(self.outline, isItemExpandable: node)
                node.hasSubfolders = found
                // Read earlier, and since then it got its first folder or lost its last one.
                if let kids = node.children, kids.isEmpty == found { node.children = found ? nil : [] }
                guard found != had, self.outline.row(forItem: node) >= 0 else { return }
                let selected = self.outline.item(atRow: self.outline.selectedRow) as? Node
                self.revealing = true
                self.outline.reloadItem(node, reloadChildren: true)
                if let sel = selected {
                    let r = self.outline.row(forItem: sel)
                    if r >= 0 && r != self.outline.selectedRow { self.outline.selectRowIndexes([r], byExtendingSelection: false) }
                }
                self.revealing = false
                self.placePlate(animated: false)
            }
        }
    }

    /// Stops at the first folder found. nil when looking would make macOS ask for
    /// permission or download a cloud folder, or when the folder can't be read:
    /// those keep their arrow until they are opened.
    private static func holdsFolders(_ path: String) -> Bool? {
        if asksPermission(path) && !FullDiskAccess.granted { return nil }
        var st = Darwin.stat()
        let notDownloaded: UInt32 = 0x4000_0000     // SF_DATALESS
        guard lstat(path, &st) == 0, st.st_flags & notDownloaded == 0 else { return nil }
        var found = false
        do {
            try DirReader.read(path: path, foldersOnly: true, includeHidden: false, isCancelled: { found }) { batch in
                if batch.contains(where: shows) { found = true }
            }
        } catch { return nil }
        return found
    }

    /// Places macOS guards with a permission prompt the first time an app reads them.
    private static func asksPermission(_ path: String) -> Bool {
        let home = NSHomeDirectory()
        return [home + "/Desktop", home + "/Documents", home + "/Downloads"].contains(path)
            || [home + "/Library/", home + "/Music/", "/Volumes/"].contains { path.hasPrefix($0) }
    }

    /// Looks again at the folders on screen, once changes have settled for a moment.
    func recheckArrows() {
        recheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let rows = self.outline.rows(in: self.outline.visibleRect)
            for r in rows.location..<(rows.location + rows.length) {
                if let n = self.outline.item(atRow: r) as? Node { self.lookInside(n) }
            }
        }
        recheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }
    private var recheck: DispatchWorkItem?

    /// For the self-check: whether `path` shows an arrow. nil when its row isn't on
    /// screen, or when the drawn arrow and the tree's own answer differ.
    func arrowForCheck(_ path: String) -> Bool? {
        for r in 0..<outline.numberOfRows {
            guard let n = outline.item(atRow: r) as? Node, n.path == path,
                  let rv = outline.rowView(atRow: r, makeIfNecessary: false) else { continue }
            let drawn = rv.subviews.contains { $0.identifier == NSOutlineView.disclosureButtonIdentifier && !$0.isHidden }
            return drawn == outline.isExpandable(n) ? drawn : nil
        }
        return nil
    }

    /// New child nodes for `names`, keeping the nodes (and so the expansion) of
    /// folders that were already there.
    private func merge(_ names: [String], into node: Node) -> [Node] {
        let base = node.path == "/" ? "/" : node.path + "/"
        var old: [String: Node] = [:]
        for c in node.children ?? [] { old[c.name] = c }
        return names.map { old[$0] ?? Node(path: base + $0, name: $0) }
    }

    /// Every loaded node showing `path` (a folder can sit under Home and under Documents).
    private func loadedNodes(for path: String) -> [Node] {
        var out: [Node] = []
        func visit(_ n: Node) {
            if n.path == path && !n.isGroup { out.append(n) }
            guard n.isGroup || path == n.path || path.hasPrefix(n.path == "/" ? "/" : n.path + "/") || n.path.isEmpty else { return }
            for c in n.children ?? [] { visit(c) }
        }
        groups.forEach(visit)
        return out
    }

    /// The list saw files change in `path`: re-read its subfolders wherever the tree
    /// shows it, so new, renamed and removed folders appear there too.
    func refresh(_ path: String) {
        recheckArrows()     // a folder moved into or out of another one changes that one's arrow
        for node in loadedNodes(for: path) where node.children != nil && !node.loading {
            read(path) { [weak self] names in
                guard let self = self else { return }
                let before = node.children?.map { $0.name } ?? []
                guard before != names else { return }
                let selected = self.outline.item(atRow: self.outline.selectedRow) as? Node
                node.children = self.merge(names, into: node)
                self.revealing = true
                self.outline.reloadItem(node, reloadChildren: true)
                if let sel = selected { let r = self.outline.row(forItem: sel); if r >= 0 { self.outline.selectRowIndexes([r], byExtendingSelection: false) } }
                self.revealing = false
                self.placePlate(animated: false)
            }
        }
    }

    /// For the self-check: the selected row draws itself as selected, and the
    /// pointer tracking that drives hover is still attached.
    var selectionVisible: Bool {
        let r = outline.selectedRow
        guard r >= 0, let rv = outline.rowView(atRow: r, makeIfNecessary: false) as? LineRowView else { return false }
        return rv.isSelected && !rv.plateMarksSelection
    }
    var hoverTracked: Bool {
        scroll.trackingAreas.contains { $0.owner === self && $0.options.contains(.mouseMoved) }
            && responds(to: #selector(NSResponder.mouseMoved(with:))) && responds(to: #selector(NSResponder.mouseExited(with:)))
    }

    /// The folder selected in the tree, for the sync self-check.
    var selectedPath: String? { (outline.item(atRow: outline.selectedRow) as? Node)?.path }

    /// Picks `path` in the tree the way a click does (self-check only): the first
    /// loaded row showing it.
    func pickForCheck(_ path: String) -> Bool {
        for r in 0..<outline.numberOfRows {
            if let n = outline.item(atRow: r) as? Node, !n.isGroup, n.path == path {
                outline.selectRowIndexes([r], byExtendingSelection: false)
                return true
            }
        }
        return false
    }

    func reveal(_ path: String) {
        wanted = path
        walkGeneration &+= 1
        let gen = walkGeneration
        // Already selected (the person clicked it in the tree): keep that row, so
        // the selection never jumps to the same folder in another branch.
        if let sel = outline.item(atRow: outline.selectedRow) as? Node, sel.path == path {
            open(sel, gen: gen)
            return
        }
        let roots = groups.flatMap { $0.children ?? [] }
        func under(_ r: Node, _ p: String) -> Bool { p == r.path || p.hasPrefix(r.path == "/" ? "/" : r.path + "/") }
        // A branch already open that holds the path wins over a deeper root, so
        // going up and down stays in the branch the person is using.
        let candidates = roots.filter { under($0, path) }
        var top = outline.item(atRow: outline.selectedRow) as? Node
        while let t = top, let up = outline.parent(forItem: t) as? Node, !up.isGroup { top = up }
        let inBranch = top.flatMap { t in candidates.first { $0 === t } }
        let exact = candidates.first { $0.path == path }     // a place of its own (Trash, Downloads…) wins
        guard let root = exact ?? inBranch ?? candidates.max(by: { $0.path.count < $1.path.count }) else {
            revealing = true; outline.deselectAll(nil); revealing = false; placePlate(animated: true); return
        }
        walk(from: root, to: path, gen: gen, retried: false)
    }

    private var walkGeneration = 0

    private func walk(from node: Node, to path: String, gen: Int, retried: Bool) {
        guard gen == walkGeneration else { return }   // a newer navigation took over
        if node.path == path {
            select(node)
            open(node, gen: gen)
            return
        }
        load(node) { [weak self] in
            guard let self = self, gen == self.walkGeneration else { return }
            self.outline.expandItem(node)
            let prefix = node.path == "/" ? "/" : node.path + "/"
            let rest = path.dropFirst(prefix.count)
            let next = rest.split(separator: "/").first.map(String.init) ?? ""
            if let child = node.children?.first(where: { $0.name == next }) {
                self.walk(from: child, to: path, gen: gen, retried: false)
            } else if !retried {
                // Not in what the tree read earlier: the folder may be new. Read again once.
                self.read(node.path) { names in
                    guard gen == self.walkGeneration else { return }
                    node.children = self.merge(names, into: node)
                    self.outline.reloadItem(node, reloadChildren: true)
                    self.walk(from: node, to: path, gen: gen, retried: true)
                }
            } else {
                self.select(node)   // hidden folder or bundle: stop at the nearest one shown
            }
        }
    }

    private func select(_ node: Node) {
        let row = outline.row(forItem: node)
        guard row >= 0 else { return }
        revealing = true
        if outline.selectedRow != row { outline.selectRowIndexes([row], byExtendingSelection: false) }
        revealing = false
        outline.scrollRowToVisible(row)
    }

    /// Expands `node` once its subfolders are read, then keeps it and its first
    /// children in view.
    private func open(_ node: Node, gen: Int) {
        load(node) { [weak self] in
            guard let self = self, gen == self.walkGeneration else { return }
            guard let kids = node.children, !kids.isEmpty else { return }
            self.outline.animator().expandItem(node)
            let row = self.outline.row(forItem: node)
            guard row >= 0 else { return }
            let last = min(row + min(kids.count, 6), self.outline.numberOfRows - 1)
            self.outline.scrollRowToVisible(last)
            self.outline.scrollRowToVisible(row)
        }
    }

    // MARK: the plate, the lids, the peek

    /// Moves the plate to the selected row: gliding on Linework's lift curve when
    /// the folder changes, at once when rows above it moved.
    private func placePlate(animated: Bool) {
        // The plate sat behind the rows, and each row's background painted over it,
        // so the open folder never showed. Rows draw their own selection now.
        plate.isHidden = true
        if plate.isHidden { return }
        let row = outline.selectedRow
        guard row >= 0 else { plate.isHidden = true; return }
        let r = outline.rect(ofRow: row).insetBy(dx: Theme.Space.s2, dy: 1)
        let glide = animated && !plate.isHidden && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        plate.isHidden = false
        guard glide else { plate.frame = r; return }
        // A frame later, so the rows are already drawn before anything moves.
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.outline.selectedRow == row else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.7
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
                self.plate.animator().frame = self.outline.rect(ofRow: row).insetBy(dx: Theme.Space.s2, dy: 1)
            }
        }
    }

    // Sidebar isn't an NSResponder, so the selectors must be named by hand: without
    // them Swift exports mouseMovedWith: and the tracking area's calls go nowhere.
    @objc(mouseMoved:) func mouseMoved(with event: NSEvent) {
        let row = outline.row(at: outline.convert(event.locationInWindow, from: nil))
        guard row != hoverRow else { return }
        hoverRow = row
        liftLids()
        hoverView?.hovered = false
        hoverView?.peek = false
        hoverView = nil
        if row >= 0, let n = outline.item(atRow: row) as? Node, !n.isGroup,
           let rv = outline.rowView(atRow: row, makeIfNecessary: false) as? LineRowView {
            // The same ink outline the list's hover draws here, so both panels answer alike.
            rv.hovered = true
            rv.peek = true
            hoverView = rv
            Feedback.shared.play(.hover)
            onHover?(n.path)
        } else {
            onHover?(nil)
        }
    }
    /// The pointer rests on a folder in the tree (nil when it leaves): the list
    /// highlights the same folder when it shows it, and the path bar previews it.
    var onHover: ((String?) -> Void)?
    private weak var hoverView: LineRowView?
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) { hoverRow = -1; liftLids(); hoverView?.hovered = false; hoverView?.peek = false; hoverView = nil; onHover?(nil) }

    /// The folder under the pointer lifts its flap fully, its neighbours a third,
    /// the next ones a tenth.
    private func liftLids() {
        let visible = outline.rows(in: outline.visibleRect)
        guard visible.length > 0 else { return }
        var next: [Int: CGFloat] = [:]
        if hoverRow >= 0 {
            for (d, v) in Sidebar.falloff.enumerated() {
                for r in Set([hoverRow - d, hoverRow + d]) where r >= 0 && r < outline.numberOfRows { next[r] = v }
            }
        }
        let rows = Set(lids.keys).union(next.keys)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduce ? 0 : 0.7
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
            for r in rows where r < outline.numberOfRows {
                guard let cell = outline.view(atColumn: 0, row: r, makeIfNecessary: false),
                      let icon = cell.subviews.first(where: { $0 is LidIcon }) as? LidIcon else { continue }
                icon.animator().lid = next[r] ?? 0
            }
        }
        lids = next
    }

    /// Outlines the folder `path` in the tree while the list's pointer rests on it,
    /// if that folder's row is on screen. nil clears it.
    func peek(_ path: String?) {
        if peeked !== hoverView { peeked?.peek = false }
        peeked = nil
        guard let path = path else { return }
        // The same folder can show in several branches (Applications under Places
        // and under Macintosh HD). Outline the one inside the folder the list shows,
        // that is, a child of the selected row; else the first one in view.
        let selected = outline.item(atRow: outline.selectedRow) as? Node
        let visible = outline.rows(in: outline.visibleRect)
        var best: (Int, Bool)?
        for r in visible.location..<(visible.location + visible.length) {
            guard let n = outline.item(atRow: r) as? Node, n.path == path else { continue }
            let child = selected != nil && outline.parent(forItem: n) as? Node === selected
            if child { best = (r, true); break }
            if best == nil { best = (r, false) }
        }
        if let (r, _) = best, let rv = outline.rowView(atRow: r, makeIfNecessary: false) as? LineRowView {
            rv.peek = true
            peeked = rv
        }
    }

    // MARK: dropping onto folders in the tree

    /// While a file is held over the tree, the lids near it lift as they do for
    /// the pointer, the folder under it gets a dashed ring, and resting there for
    /// 800 ms springs it open.
    func outlineView(_ ov: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?,
                     proposedChildIndex index: Int) -> NSDragOperation {
        guard let n = item as? Node, !n.isGroup, n.path != Home.key, let op = dropOperation?(info, n.path), !op.isEmpty else {
            endDrag(); return []
        }
        if index != NSOutlineViewDropOnItemIndex { ov.setDropItem(n, dropChildIndex: NSOutlineViewDropOnItemIndex) }
        let row = ov.row(forItem: n)
        if row != hoverRow { hoverRow = row; liftLids() }
        spring.aim(n.path, row: ov.rowView(atRow: row, makeIfNecessary: false) as? LineRowView) { [weak self] _ in
            guard let self = self else { return }
            self.walkGeneration &+= 1
            self.open(n, gen: self.walkGeneration)
        }
        return op
    }

    func outlineView(_ ov: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let n = item as? Node, !n.isGroup, let op = dropOperation?(info, n.path), !op.isEmpty else { endDrag(); return false }
        let urls = MainWindowController.draggedURLs(info)
        let ok = onDrop?(urls, n.path, op) { [weak self] in
            self?.spring.land()
            self?.recheckArrows()
            self?.hoverRow = -1
            self?.liftLids()
        } ?? false
        if !ok { endDrag() }
        return ok
    }

    private func endDrag() {
        spring.cancel()
        if hoverRow != -1 { hoverRow = -1; liftLids() }
    }

    /// Places with their own icon; every other folder keeps the hinged folder.
    static func glyph(for path: String) -> LineIcon? {
        let home = NSHomeDirectory()
        switch path {
        case Home.key: return .home
        case home: return .person
        case home + "/Desktop": return .desktop
        case home + "/Documents": return .document
        case home + "/Downloads": return .download
        case home + "/Pictures": return .picture
        case home + "/Movies": return .movie
        case home + "/Music": return .music
        case "/Applications": return .apps
        case MainWindowController.trashPath: return .trash
        case home + "/Library/Mobile Documents/com~apple~CloudDocs": return .cloud
        case "/": return .disk
        default:
            if path.hasPrefix(home + "/Library/CloudStorage/") && !path.dropFirst(home.count + 22).contains("/") { return .cloudSync }
            if path.hasPrefix("/Volumes/") && !path.dropFirst(9).contains("/") { return .externalDisk }
            return nil
        }
    }

    // MARK: sound and touch for the tree's own gestures

    /// True when the person's own click or key caused this, a moment ago: the
    /// tree also expands and selects by itself as it follows the list, silently.
    private var personMoved: Bool {
        guard !revealing, let e = NSApp.currentEvent else { return false }
        let kinds: [NSEvent.EventType] = [.leftMouseDown, .leftMouseUp, .keyDown]
        return kinds.contains(e.type) && ProcessInfo.processInfo.systemUptime - e.timestamp < 0.3
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        placePlate(animated: false)
        guard personMoved, let n = notification.userInfo?["NSObject"] as? Node else { return }
        Feedback.shared.play(n.isGroup ? .section : .expand)
    }
    func outlineViewItemDidCollapse(_ notification: Notification) {
        placePlate(animated: false)
        guard personMoved, let n = notification.userInfo?["NSObject"] as? Node else { return }
        Feedback.shared.play(n.isGroup ? .section : .collapse)
    }

    // MARK: data source

    func outlineView(_ ov: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let n = item as? Node else { return groups.count }
        return n.children?.count ?? 0
    }
    func outlineView(_ ov: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let n = item as? Node else { return groups[index] }
        return n.children![index]
    }
    func outlineView(_ ov: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let n = item as? Node else { return false }
        if n.isGroup { return true }
        if let kids = n.children { return !kids.isEmpty }
        return n.hasSubfolders ?? true
    }
    func outlineView(_ ov: NSOutlineView, isGroupItem item: Any) -> Bool { (item as? Node)?.isGroup ?? false }
    func outlineView(_ ov: NSOutlineView, shouldSelectItem item: Any) -> Bool { !((item as? Node)?.isGroup ?? true) }


    func outlineViewItemWillExpand(_ notification: Notification) {
        if let n = notification.userInfo?["NSObject"] as? Node, !n.isGroup { load(n) }
    }

    func outlineView(_ ov: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let n = item as? Node else { return nil }
        let id = NSUserInterfaceItemIdentifier(n.isGroup ? "group" : "node")
        let cell = (ov.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeCell(id, group: n.isGroup)
        cell.textField?.stringValue = n.name
        if !n.isGroup, let icon = cell.subviews.first(where: { $0 is LidIcon }) as? LidIcon {
            let row = ov.row(forItem: item)
            icon.lid = lids[row] ?? 0
            icon.glyph = Sidebar.glyph(for: n.path)
        }
        if n.children == nil && n.hasSubfolders == nil { lookInside(n) }
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier, group: Bool) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingTail
        tf.font = group ? Theme.sans(12, medium: true) : Theme.body
        tf.textColor = group ? Theme.inkMuted : Theme.ink
        tf.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(tf)
        cell.textField = tf
        if group {
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Theme.Space.s3),
                tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        } else {
            let iv = LidIcon()
            iv.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                iv.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                iv.widthAnchor.constraint(equalToConstant: 16), iv.heightAnchor.constraint(equalToConstant: 16),
                tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 6),
                tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        }
        return cell
    }

    func outlineView(_ ov: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let r = LineRowView()
        r.onSunkenGround = true
        r.plateMarksSelection = false   // the row draws its own selection: a plate behind rows was covered by their background
        r.inset = Theme.Space.s2
        return r
    }

    func outlineView(_ ov: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        ((item as? Node)?.isGroup ?? false) ? 32 : 28
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        placePlate(animated: true)
        guard !revealing, let n = outline.item(atRow: outline.selectedRow) as? Node, !n.isGroup else { return }
        if personMoved { Feedback.shared.play(.treePick) }
        // Picking a folder in the tree opens it in the list, and the list's go(to:)
        // calls reveal, which expands it here so its subfolders are one click away.
        onSelect?(n.path)
        reveal(n.path)   // also when the list already shows it (go(to:) skips that case)
    }

    /// A click on the folder that is already selected opens or closes it.
    @objc private func clicked() {
        let row = outline.clickedRow
        guard row >= 0, row == outline.selectedRow, let n = outline.item(atRow: row) as? Node, !n.isGroup,
              NSApp.currentEvent?.clickCount == 1 else { return }
        // Clicks on the disclosure triangle are handled by the outline itself.
        if let e = NSApp.currentEvent {
            let p = outline.convert(e.locationInWindow, from: nil)
            let cell = outline.frameOfOutlineCell(atRow: row)
            if cell.insetBy(dx: -4, dy: -4).contains(p) { return }
        }
        if outline.isItemExpanded(n) { outline.animator().collapseItem(n) } else { walkGeneration &+= 1; open(n, gen: walkGeneration) }
    }
}
