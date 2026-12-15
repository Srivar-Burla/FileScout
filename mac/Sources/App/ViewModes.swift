import AppKit

/// Icons, List, Details and Columns: wiring the views to the window, picking
/// and remembering the view for each folder.
extension MainWindowController {

    func setUpViews(menu: NSMenu) {
        // The grid (Icons and List).
        grid.count = { [weak self] in self.map { $0.numberOfRows(in: $0.table) } ?? 0 }
        grid.item = { [weak self] i in self?.path(ofRow: i) }
        grid.isCut = { p in !FileClipboard.cutPaths.isEmpty && FileClipboard.cutPaths.contains(p) }
        grid.onSelect = { [weak self] ix in self?.viewSelected(ix) }
        grid.onOpen = { [weak self] in self?.openSelection() }
        grid.onUp = { [weak self] in self?.goUp() }
        grid.onSpace = { [weak self] in self?.quickLook(nil) }
        grid.onHover = { [weak self] i in self?.gridHovered(i) }
        grid.folderAt = { [weak self] i in self?.openableFolder(ofRow: i) }
        grid.here = { [weak self] in
            guard let self = self, !self.searching, !self.model.path.isEmpty else { return nil }
            return self.model.path
        }
        grid.dropOperation = { [weak self] info, f in self?.dropOperation(info, into: f) ?? [] }
        grid.onDrop = { [weak self] urls, f, op in self?.drop(urls, into: f, operation: op, landed: {}) ?? false }
        grid.collection.menu = menu

        // Columns.
        columns.contextMenu = menu
        columns.liveCount = { [weak self] in self?.model.entries.count ?? 0 }
        columns.liveEntry = { [weak self] i in
            guard let self = self, i >= 0, i < self.model.entries.count else { return nil }
            return self.model.entries[i]
        }
        columns.order = { [weak self] in self?.model.order ?? SortOrder() }
        columns.showHidden = { [weak self] in self?.model.showHidden ?? false }
        columns.isCut = { p in !FileClipboard.cutPaths.isEmpty && FileClipboard.cutPaths.contains(p) }
        columns.selectionSource = { [weak self] in self?.table.selectedRowIndexes ?? IndexSet() }
        columns.onGo = { [weak self] f, sel in
            guard let self = self else { return }
            self.go(to: f)
            if let sel = sel { self.selectByName(sel) }
            self.columns.focus()
        }
        columns.onSelect = { [weak self] ix in self?.viewSelected(ix) }
        columns.onOpen = { [weak self] in self?.openSelection() }
        columns.onUp = { [weak self] in self?.goUp() }
        columns.onSpace = { [weak self] in self?.quickLook(nil) }
        columns.dropOperation = { [weak self] info, f in self?.dropOperation(info, into: f) ?? [] }
        columns.onDrop = { [weak self] urls, f, op in self?.drop(urls, into: f, operation: op, landed: {}) ?? false }

        // The table tells the other views when its rows change.
        table.onReload = { [weak self] in self?.refreshOtherViews() }
        table.onScrollTo = { [weak self] r in
            guard let self = self else { return }
            switch self.effectiveMode {
            case .icons, .list: self.grid.scrollTo(r)
            case .columns: self.columns.scrollTo(r)
            case .details: break
            }
        }
    }

    // MARK: rows and selection

    func refreshOtherViews() {
        guard !(atHome && !searching) else { return }
        switch effectiveMode {
        case .icons, .list:
            grid.reload(throttled: model.isLoading)
            grid.select(table.selectedRowIndexes)
        case .columns:
            if !model.path.isEmpty { columns.show(path: model.path) }
        case .details: break
        }
    }

    /// The grid or the open column picked items: record them in the table.
    private func viewSelected(_ ix: IndexSet) {
        guard ix != table.selectedRowIndexes else { return }
        mirroringSelection = true
        table.selectRowIndexes(ix, byExtendingSelection: false)
        mirroringSelection = false
        updateSelectionStatus()
    }

    /// The table's selection changed (by code or keys): show it in the view in use.
    func mirrorSelectionToViews() {
        guard !mirroringSelection else { return }
        switch effectiveMode {
        case .icons, .list: grid.select(table.selectedRowIndexes)
        case .columns: columns.select(table.selectedRowIndexes)
        case .details: break
        }
    }

    func selectByName(_ name: String) {
        if let i = model.entries.firstIndex(where: { $0.name == name }), !model.isLoading {
            table.selectRowIndexes([i], byExtendingSelection: false)
            table.scrollRowToVisible(i)
        } else {
            selectWhenLoaded = name
        }
    }

    /// The row the last click or right-click was on, in whichever view is showing.
    var clickedItem: Int {
        switch effectiveMode {
        case .details: return table.clickedRow
        case .icons, .list: return grid.clicked
        case .columns: return columns.liveClicked
        }
    }

    /// The name field to edit in place for a rename.
    func renameField(row: Int) -> NSTextField? {
        switch effectiveMode {
        case .details:
            return (table.view(atColumn: table.column(withIdentifier: .init("name")), row: row, makeIfNecessary: true) as? NSTableCellView)?.textField
        case .icons, .list: return grid.labelField(row)
        case .columns: return columns.liveField(row)
        }
    }

    /// Gives the keyboard to the view that is showing.
    func focusList() {
        switch effectiveMode {
        case .details: window?.makeFirstResponder(table)
        case .icons, .list: window?.makeFirstResponder(grid.collection)
        case .columns: columns.focus()
        }
    }

    var folderShowing: Bool { !(atHome && !searching) }

    func openableFolder(ofRow row: Int) -> String? {
        guard let (p, e) = path(ofRow: row) else { return nil }
        if e.kind == .folder && !Icons.isBundle(e) { return p }
        var isDir: ObjCBool = false
        if e.kind == .link && FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue {
            return (p as NSString).resolvingSymlinksInPath
        }
        return nil
    }

    // MARK: showing a view

    /// Shows the view in use and hides the rest.
    func applyView() {
        let showFolder = folderShowing
        let mode = effectiveMode
        let hadFocus = [table as NSView, grid.collection, columns.live?.table as NSView?].contains { v in
            v != nil && window?.firstResponder === v
        }
        tableScroll.isHidden = !showFolder || mode != .details
        grid.isHidden = !showFolder || !(mode == .icons || mode == .list)
        columns.isHidden = !showFolder || mode != .columns
        viewSwitch.mode = choice.mode
        viewSwitch.isEnabled = !atHome && !searching
        guard showFolder else { return }
        switch mode {
        case .icons, .list:
            grid.configure(list: mode == .list, iconSize: IconSize.points[choice.size])
            grid.reload()
            grid.select(table.selectedRowIndexes)
        case .columns:
            if !model.path.isEmpty { columns.show(path: model.path) }
            columns.select(table.selectedRowIndexes)
        case .details: break
        }
        if hadFocus { focusList() }
    }

    /// The view a folder opens in: the one chosen for it before; else photos and
    /// videos as large icons; else the usual view.
    func chooseView(for p: String) {
        if let c = ViewChoice.stored(for: p) {
            choice = c; choiceIsAutomatic = false
        } else {
            let home = NSHomeDirectory()
            let media = [home + "/Pictures", home + "/Movies"].contains(p)
            choice = media ? ViewChoice(.icons, 2) : ViewChoice.standard
            choiceIsAutomatic = true
        }
    }

    /// Once the first items are in: a folder that is mostly photos or videos, and
    /// has no view of its own yet, opens as large icons, like Explorer's Pictures.
    func maybeSwitchToMedia() {
        guard choiceIsAutomatic, choice.mode != .icons, !searching, !atHome else { return }
        let files = model.entries.lazy.filter { $0.kind == .file }
        var n = 0, media = 0
        for e in files.prefix(400) {
            n += 1
            let t = FileType.of(e)
            if t == .image || t == .video { media += 1 }
        }
        guard n >= 6, Double(media) / Double(n) >= 0.6 else { return }
        choice = ViewChoice(.icons, 2)
        applyView()
        flash("mostly photos and videos · showing large icons")
    }

    /// The person picked a view: use it here and remember it for this folder.
    func pickView(_ m: ViewMode) {
        guard !atHome else { flash("open a folder to change its view"); Feedback.shared.play(.fail); return }
        if searching && m != .details { flash("search results show as details"); return }
        if m == choice.mode && !choiceIsAutomatic { return }
        choice.mode = m
        rememberChoice()
        applyView()
        focusList()
        Feedback.shared.play(.clip)
        flash(m == .icons ? "icons · \(IconSize.names[choice.size])" : m.title.lowercased())
    }

    private func rememberChoice() {
        choiceIsAutomatic = false
        if !model.path.isEmpty { ViewChoice.store(choice, for: model.path) }
    }

    @objc func showAsIcons(_ sender: Any?) { pickView(.icons) }
    @objc func showAsList(_ sender: Any?) { pickView(.list) }
    @objc func showAsDetails(_ sender: Any?) { pickView(.details) }
    @objc func showAsColumns(_ sender: Any?) { pickView(.columns) }

    @objc func biggerIcons(_ sender: Any?) { resizeIcons(by: 1) }
    @objc func smallerIcons(_ sender: Any?) { resizeIcons(by: -1) }

    private func resizeIcons(by d: Int) {
        guard !atHome, !searching else { Feedback.shared.play(.fail); return }
        let next = choice.size + d
        if choice.mode != .icons {
            choice.mode = .icons
        } else if next < 0 || next >= IconSize.points.count {
            Feedback.shared.play(.fail); return
        } else {
            choice.size = next
        }
        rememberChoice()
        applyView()
        focusList()
        flash("icons · \(IconSize.names[choice.size])")
    }

    @objc func useViewAsDefault(_ sender: Any?) {
        ViewChoice.standard = choice
        flash("\(choice.mode.title.lowercased()) is now the view for new folders")
    }

    @objc func sortBy(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        let cur = table.sortDescriptors.first
        let asc = cur?.key == key ? !(cur?.ascending ?? true) : (key == "name" || key == "kind")
        table.sortDescriptors = [NSSortDescriptor(key: key, ascending: asc)]
    }

    /// "Sort by" for the right-click menu and the View menu.
    func sortMenu() -> NSMenuItem {
        let top = NSMenuItem(title: "Sort by", action: nil, keyEquivalent: "")
        let m = NSMenu()
        let cur = table.sortDescriptors.first?.key
        for (key, title) in [("name", "Name"), ("modified", "Date modified"), ("size", "Size"), ("kind", "Kind")] {
            let i = NSMenuItem(title: title, action: #selector(sortBy(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = key
            i.state = cur == key ? .on : .off
            m.addItem(i)
        }
        top.submenu = m
        return top
    }

    func validateViewItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(showAsIcons(_:)): item.state = folderShowing && choice.mode == .icons ? .on : .off; return !atHome
        case #selector(showAsList(_:)): item.state = folderShowing && choice.mode == .list ? .on : .off; return !atHome
        case #selector(showAsDetails(_:)): item.state = folderShowing && choice.mode == .details ? .on : .off; return !atHome
        case #selector(showAsColumns(_:)): item.state = folderShowing && choice.mode == .columns ? .on : .off; return !atHome
        case #selector(biggerIcons(_:)): return !atHome && !searching && (choice.mode != .icons || choice.size < IconSize.points.count - 1)
        case #selector(smallerIcons(_:)): return !atHome && !searching && choice.mode == .icons && choice.size > 0
        case #selector(useViewAsDefault(_:)): return !atHome
        default: return nil
        }
    }
}
