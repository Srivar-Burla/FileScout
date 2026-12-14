import AppKit

final class Node {
    let path: String
    let name: String
    let isGroup: Bool
    var children: [Node]?
    var loading = false
    init(path: String, name: String, isGroup: Bool = false, children: [Node]? = nil) {
        self.path = path; self.name = name; self.isGroup = isGroup; self.children = children
    }
}

/// The folder tree on the left. Children are read (folders only) the first time a
/// node is expanded, on a background queue.
final class Sidebar: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = NSOutlineView()
    let scroll = NSScrollView()
    var onSelect: ((String) -> Void)?
    private var groups: [Node] = []
    private var revealing = false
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
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.sunken
        buildRoots()
    }

    func buildRoots() {
        let home = NSHomeDirectory()
        var places: [Node] = [Node(path: home, name: (home as NSString).lastPathComponent)]
        for sub in ["Desktop", "Documents", "Downloads"] {
            let p = home + "/" + sub
            if FileManager.default.fileExists(atPath: p) { places.append(Node(path: p, name: sub)) }
        }
        places.append(Node(path: "/Applications", name: "Applications"))
        var drives: [Node] = [Node(path: "/", name: FileManager.default.displayName(atPath: "/"))]
        let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        for v in vols where v.path.hasPrefix("/Volumes/") {
            drives.append(Node(path: v.path, name: v.lastPathComponent))
        }
        groups = [Node(path: "", name: "Places", isGroup: true, children: places),
                  Node(path: "", name: "Drives", isGroup: true, children: drives)]
        outline.reloadData()
        for g in groups { outline.expandItem(g) }
    }

    private func load(_ node: Node, then: (() -> Void)? = nil) {
        if node.children != nil { then?(); return }
        if node.loading { return }
        node.loading = true
        let path = node.path
        queue.async { [weak self] in
            var names = [Entry]()
            _ = try? DirReader.read(path: path, foldersOnly: true, includeHidden: false) { names.append(contentsOf: $0) }
            // Bundles (Something.app) are files to people; keep them out of the tree.
            names = names.filter { e in let x = e.fileExtension; return x != "app" && x != "bundle" && x != "photoslibrary" }
            SortOrder().sort(&names)
            DispatchQueue.main.async {
                guard let self = self else { return }
                let base = path == "/" ? "/" : path + "/"
                node.children = names.map { Node(path: base + $0.name, name: $0.name) }
                node.loading = false
                self.outline.reloadItem(node, reloadChildren: true)
                then?()
            }
        }
    }

    /// Selects `path` in the tree, expanding and loading its ancestors as needed,
    /// and opens the folder itself so its subfolders show: the tree follows the list.
    func reveal(_ path: String) {
        walkGeneration &+= 1
        let gen = walkGeneration
        let roots = groups.flatMap { $0.children ?? [] }
        guard let root = roots.filter({ path == $0.path || path.hasPrefix($0.path == "/" ? "/" : $0.path + "/") })
                .max(by: { $0.path.count < $1.path.count }) else {
            revealing = true; outline.deselectAll(nil); revealing = false; return
        }
        walk(from: root, to: path, gen: gen)
    }

    private var walkGeneration = 0

    private func walk(from node: Node, to path: String, gen: Int) {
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
                self.walk(from: child, to: path, gen: gen)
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
        return n.children == nil || !(n.children!.isEmpty)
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
        if !n.isGroup {
            cell.imageView?.image = Icons.folder
            cell.imageView?.contentTintColor = Theme.inkMuted
        }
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
            let iv = NSImageView()
            iv.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(iv)
            cell.imageView = iv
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
        r.inset = Theme.Space.s2
        return r
    }

    func outlineView(_ ov: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        ((item as? Node)?.isGroup ?? false) ? 32 : 28
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !revealing, let n = outline.item(atRow: outline.selectedRow) as? Node, !n.isGroup else { return }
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
