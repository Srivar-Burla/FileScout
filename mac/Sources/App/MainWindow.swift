import AppKit
import Quartz

/// Table that opens the selection on Return and goes up a level on Command-Up.
class FileTable: NSTableView {
    /// Called after the rows change, so the icon and column views can follow.
    var onReload: (() -> Void)?
    var onScrollTo: ((Int) -> Void)?
    override func reloadData() { super.reloadData(); onReload?() }
    override func noteNumberOfRowsChanged() { super.noteNumberOfRowsChanged(); onReload?() }
    override func reloadData(forRowIndexes r: IndexSet, columnIndexes c: IndexSet) { super.reloadData(forRowIndexes: r, columnIndexes: c); onReload?() }
    override func scrollRowToVisible(_ row: Int) { super.scrollRowToVisible(row); onScrollTo?(row) }
    var onOpen: (() -> Void)?
    var onUp: (() -> Void)?
    var onSpace: (() -> Void)?
    var onDragExit: (() -> Void)?
    override func draggingExited(_ sender: NSDraggingInfo?) { super.draggingExited(sender); onDragExit?() }
    override func draggingEnded(_ sender: NSDraggingInfo) { super.draggingEnded(sender); onDragExit?() }
    override func keyDown(with event: NSEvent) {
        let cmd = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 36, 76: onOpen?()                                   // Return, Enter
        case 125 where cmd: onOpen?()                            // Cmd-Down
        case 126 where cmd: onUp?()                              // Cmd-Up
        case 51 where !cmd: onUp?()                              // Backspace goes up, like Explorer
        case 49 where !cmd: onSpace?()                           // Space: Quick Look, like Finder
        default: super.keyDown(with: event)
        }
    }

    // MARK: marquee selection

    /// Dragging from empty space, or from any column but Name, draws a selection
    /// rectangle; dragging on a name still drags the files. Shift or Command adds
    /// to the selection instead of replacing it.
    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        let row = self.row(at: start)
        let nameCol = column(withIdentifier: .init("name"))
        let onName = row >= 0 && nameCol >= 0 && rect(ofColumn: nameCol).contains(start)
        // Control-click is a right-click: let AppKit show the menu.
        guard !onName, event.clickCount == 1, !event.modifierFlags.contains(.control), let window = window else { super.mouseDown(with: event); return }
        let adding = event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command)
        let base = adding ? selectedRowIndexes : IndexSet()
        window.makeFirstResponder(self)
        var dragged = false
        let band = MarqueeView()
        var current = base
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if e.type == .leftMouseUp { break }
            let p = convert(e.locationInWindow, from: nil)
            if !dragged {
                guard hypot(p.x - start.x, p.y - start.y) > 3 else { continue }
                dragged = true
                addSubview(band)
            }
            autoscroll(with: e)
            let r = NSRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
            band.frame = r
            let hit = rows(in: r)
            let inBand = hit.length > 0 ? IndexSet(integersIn: hit.location..<(hit.location + hit.length)) : IndexSet()
            let next = base.union(inBand)
            if next.count > current.count { onGather?() }     // a tick as each one joins
            if next != current { selectRowIndexes(next, byExtendingSelection: false); current = next }
        }
        band.removeFromSuperview()
        if !dragged {
            // A plain click on empty space or another column: select that row, or clear.
            if row >= 0 { super.mouseDown(with: event) } else if !adding { deselectAll(nil) }
        }
    }
    var onGather: (() -> Void)?
}

/// The selection rectangle: a hairline ink edge over a pale wash, Linework-style.
final class MarqueeView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
        Theme.glow.withAlphaComponent(0.55).setFill(); path.fill()
        Theme.ink.withAlphaComponent(0.7).setStroke(); path.lineWidth = 1; path.stroke()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class MainWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuItemValidation {
    let model = FolderModel()
    let sidebar = Sidebar()
    let table = FileTable()
    let tableScroll = NSScrollView()
    let searchField = SearchBox()
    let emptyState = EmptyStateView()
    private var lastError: String?
    let pathBar = PathBar()
    let mark = FigureView(.drawer)
    let speedBars = SpeedBars()
    let copyPathButton = GhostButton(.copy, "Copy path  ⌥⌘C\nCopy the path of the selected items, or of this folder. Paste a path into the path bar and press Return to go there.")
    // Picker mode (Pick.swift): set when another app asked File Scout for a file.
    var pick: PickRequest?
    let pickBand = FillView(Theme.bg)
    var pickBandHeight: NSLayoutConstraint!
    let pickPrompt = NSTextField(labelWithString: "")
    let pickNote = NSTextField(labelWithString: "")
    let pickNameField = LineField()
    let pickChooseButton = PillButton("Choose", .primary)
    let pickCancelButton = PillButton("Cancel", .secondary)
    var pickChooseWidth: NSLayoutConstraint!
    let settingsButton = GhostButton(.sliders, "Settings\nSounds, haptics, and the guide to File Scout (⌘?).")
    private lazy var settingsPopover: NSPopover = {
        let p = NSPopover()
        p.behavior = .transient
        p.contentViewController = SettingsPanel()
        return p
    }()
    private var flashTimer: Timer?
    var selectAfterChange: Set<String> = []
    var renameAfterChange: String?
    var renaming: String?
    var lastTrashed: [String: String] = [:]
    var quickLookURLs: [URL] = []

    // Quick Look: the window controller drives the shared preview panel.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil }
    let newFolderButton = GhostButton(.newFolder, "New folder  ⇧⌘N\nMake a folder here and name it straight away.")
    let statusLeft = NSTextField(labelWithString: "")
    let statusRight = NSTextField(labelWithString: "")
    /// The read-out: what just happened or what the pointer is on, in a few mono
    /// words where the eye already is. It replaces toasts.
    let caption = NSTextField(labelWithString: "")
    private var hoverRow = -1
    let backButton = HoldButton(.back, "Back  ⌘[\nGo to the folder you were in before. Hold (or ⌥⌘[) to see every step back.")
    let forwardButton = GhostButton(.forward, "Forward  ⌘]\nGo forward again after going back.")
    let upButton = GhostButton(.up, "Enclosing folder  ⌘↑\nGo up to the folder that holds this one.")
    let homeView = HomeView()
    let grid = FileGrid()
    let columns = ColumnsView()
    let viewSwitch = ViewSwitch()
    /// How the open folder is shown; search results always show as Details.
    var choice = ViewChoice(.details)
    var effectiveMode: ViewMode { searching ? .details : choice.mode }
    /// The table's selection is the record; the other views mirror it.
    var mirroringSelection = false
    /// Chosen automatically (photo folders), not by the person: not remembered.
    var choiceIsAutomatic = false
    /// Showing the Home page rather than a folder (the model keeps the home
    /// folder open underneath, so search there covers the whole home folder).
    private(set) var atHome = false
    private var currentKey: String { atHome ? Home.key : model.path }

    var index: NameIndex?
    var measure = false
    private var back: [String] = []
    private var forward: [String] = []
    private var search: Search?
    private var hits: [Search.Hit] = []
    var searching: Bool { search != nil }
    private var searchTimer: Timer?
    private var searchDone = false
    private var firstRowsMs: Double?
    private var navStarted: UInt64 = 0

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f
    }()
    private static let sizeFmt: ByteCountFormatter = { let f = ByteCountFormatter(); f.countStyle = .file; return f }()
    private static let numFmt: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .decimal; return f }()

    init() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.minSize = NSSize(width: 640, height: 360)
        win.backgroundColor = Theme.bg
        win.setFrameAutosaveName("FileScoutMain")
        if win.frame.origin == .zero { win.center() }
        super.init(window: win)
        win.delegate = self
        buildUI()
        model.onUpdate = { [weak self] u in self?.modelUpdated(u) }
        sidebar.onSelect = { [weak self] p in self?.go(to: p) }
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: layout

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let top = FillView(Theme.bg)
        let pathRow = FillView(Theme.bg); pathRow.bottomLine = true
        let status = FillView(Theme.bg); status.topLine = true
        let side = FillView(Theme.sunken); side.rightLine = true
        emptyState.isHidden = true
        homeView.isHidden = true
        grid.isHidden = true
        columns.isHidden = true
        pickBand.topLine = true
        pickBand.isHidden = true
        for v in [top, pathRow, status, pickBand, side, tableScroll, grid, columns, emptyState, homeView] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }

        // Top bar (Linework TopBar): name 15/500, version in mono, nav, path, search.
        // Wordmark: the mark, then "File" in the sans and "Scout" in Linework's serif italic.
        let word = NSMutableAttributedString(string: "File ", attributes: [.font: Theme.sans(19, medium: true), .foregroundColor: Theme.ink])
        word.append(NSAttributedString(string: "Scout", attributes: [.font: Theme.serifItalic(22), .foregroundColor: Theme.ink, .baselineOffset: -0.5]))
        let wordLabel = NSTextField(labelWithAttributedString: word)
        wordLabel.maximumNumberOfLines = 1
        wordLabel.lineBreakMode = .byClipping
        wordLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        mark.widthAnchor.constraint(equalToConstant: 28).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 28).isActive = true
        // The figure sits on the optical middle of the letters (half the cap
        // height above the baseline), not the middle of the text box, which
        // includes room for descenders and so reads as the figure sitting low.
        let name = NSView()
        name.translatesAutoresizingMaskIntoConstraints = false
        mark.translatesAutoresizingMaskIntoConstraints = false
        wordLabel.translatesAutoresizingMaskIntoConstraints = false
        name.addSubview(mark)
        name.addSubview(wordLabel)
        let cap = Theme.sans(19, medium: true).capHeight
        NSLayoutConstraint.activate([
            mark.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            wordLabel.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: Theme.Space.s2),
            wordLabel.trailingAnchor.constraint(equalTo: name.trailingAnchor),
            wordLabel.centerYAnchor.constraint(equalTo: name.centerYAnchor),
            mark.centerYAnchor.constraint(equalTo: wordLabel.firstBaselineAnchor, constant: -(cap / 2).rounded()),
            name.heightAnchor.constraint(equalToConstant: 36),
        ])
        name.setAccessibilityElement(true)
        name.setAccessibilityLabel("File Scout")
        let version = NSTextField(labelWithString: appVersion)
        version.font = Theme.mono(12); version.textColor = Theme.inkFaint
        version.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pathBar.onGo = { [weak self] p in if p == Home.key { self?.go(to: Home.key) } else { self?.goToPath(p) } }
        homeView.onOpen = { [weak self] p in self?.openFromHome(p) }
        homeView.onReveal = { [weak self] p in self?.goToPath(p) }
        homeView.onCaption = { [weak self] c in self?.flash(c) }
        homeView.onSummary = { [weak self] t in if self?.atHome == true { self?.statusLeft.stringValue = t } }
        homeView.dropOperation = { [weak self] info, folder in self?.dropOperation(info, into: folder) ?? [] }
        homeView.onDrop = { [weak self] urls, folder, op in self?.drop(urls, into: folder, operation: op) {} }
        copyPathButton.target = self; copyPathButton.action = #selector(copyPathButtonTapped)
        searchField.placeholder = "Search this folder"
        searchField.toolTip = "Search  ⌘F\nFind files by name in this folder and everything inside it. Esc clears."
        pathBar.toolTip = "Path  ⌘L\nClick a step to go there. Click the empty space, or press ⌘L, to type or paste a path."
        searchField.onChange = { [weak self] _ in self?.searchChanged() }
        searchField.onCancel = { [weak self] in
            guard let self = self else { return }
            self.endSearch(clearField: true); self.focusList()
        }
        searchField.onMoveDown = { [weak self] in
            guard let self = self else { return }
            self.focusList()
            if self.table.selectedRow < 0 && self.table.numberOfRows > 0 { self.table.selectRowIndexes([0], byExtendingSelection: false) }
        }
        backButton.target = self; backButton.action = #selector(goBack)
        backButton.onHold = { [weak self] in self?.openHistory(tracking: true) }
        forwardButton.target = self; forwardButton.action = #selector(goForward)
        upButton.target = self; upButton.action = #selector(goUp)

        // Two rows: the controls on top, the path across the full width beneath,
        // so a long path never crowds the buttons. When the window is narrow the
        // version goes first, then the search box narrows; nothing wraps or overlaps.
        viewSwitch.onPick = { [weak self] m in self?.pickView(m) }
        let bar = NSStackView()
        bar.orientation = .horizontal
        bar.spacing = 0
        bar.setViews([name, version], in: .leading)
        bar.setViews([searchField], in: .trailing)
        bar.setHuggingPriority(.init(1), for: .horizontal)   // spare room goes between the groups
        bar.setCustomSpacing(Theme.Space.s2, after: name)
        bar.setVisibilityPriority(.detachOnlyIfNecessary, for: version)
        bar.setClippingResistancePriority(.defaultLow, for: .horizontal)
        settingsButton.target = self; settingsButton.action = #selector(showSettings(_:))
        newFolderButton.target = self; newFolderButton.action = #selector(newFolder(_:))
        let contextMenu = NSMenu()
        contextMenu.delegate = self
        table.menu = contextMenu
        bar.translatesAutoresizingMaskIntoConstraints = false
        top.addSubview(bar)
        // The path row: where you are, with the ways to move about beside it.
        let nav = NSStackView(views: [backButton, forwardButton, upButton])
        nav.spacing = 0
        nav.translatesAutoresizingMaskIntoConstraints = false
        pathRow.addSubview(nav)
        pathRow.addSubview(pathBar)
        pathRow.addSubview(copyPathButton)
        // Folder actions and how to show the folder live with the path too.
        let tools = NSStackView(views: [newFolderButton, settingsButton])
        tools.spacing = 0
        tools.translatesAutoresizingMaskIntoConstraints = false
        viewSwitch.translatesAutoresizingMaskIntoConstraints = false
        pathRow.addSubview(tools)
        pathRow.addSubview(viewSwitch)
        mark.track(name)

        // Sidebar
        sidebar.scroll.translatesAutoresizingMaskIntoConstraints = false
        side.addSubview(sidebar.scroll)

        // Status bar
        statusLeft.font = Theme.caption; statusLeft.textColor = Theme.inkMuted
        statusRight.font = Theme.mono(12); statusRight.textColor = Theme.inkMuted
        statusRight.alignment = .right
        caption.font = Theme.mono(12); caption.textColor = Theme.ink
        caption.lineBreakMode = .byTruncatingMiddle
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let sbar = NSStackView(views: [statusLeft, NSView(), caption, speedBars, statusRight])
        sbar.setCustomSpacing(Theme.Space.s4, after: caption)
        sbar.translatesAutoresizingMaskIntoConstraints = false
        status.addSubview(sbar)

        // Picker bar (only while another app is asking for a file): prompt, name, Cancel, Choose.
        pickPrompt.font = Theme.sans(13, medium: true); pickPrompt.textColor = Theme.ink
        pickPrompt.lineBreakMode = .byTruncatingTail
        pickPrompt.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pickNote.font = Theme.mono(12); pickNote.textColor = Theme.inkMuted
        let pickWords = NSStackView(views: [pickPrompt, pickNote])
        pickWords.orientation = .vertical; pickWords.alignment = .leading; pickWords.spacing = 2
        pickWords.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pickNameField.isHidden = true
        let pickRow = NSStackView(views: [pickWords, NSView(), pickNameField, pickCancelButton, pickChooseButton])
        pickRow.spacing = Theme.Space.s3
        pickRow.translatesAutoresizingMaskIntoConstraints = false
        pickBand.addSubview(pickRow)
        pickBandHeight = pickBand.heightAnchor.constraint(equalToConstant: 0)
        pickChooseWidth = pickChooseButton.widthAnchor.constraint(equalToConstant: 96)
        NSLayoutConstraint.activate([
            pickRow.leadingAnchor.constraint(equalTo: pickBand.leadingAnchor, constant: Theme.Space.s4),
            pickRow.trailingAnchor.constraint(equalTo: pickBand.trailingAnchor, constant: -Theme.Space.s4),
            pickRow.centerYAnchor.constraint(equalTo: pickBand.centerYAnchor),
            pickNameField.widthAnchor.constraint(equalToConstant: 260),
            pickCancelButton.widthAnchor.constraint(equalToConstant: 88),
            pickCancelButton.heightAnchor.constraint(equalToConstant: Theme.Size.controlMd),
            pickChooseButton.heightAnchor.constraint(equalToConstant: Theme.Size.controlMd),
            pickChooseWidth,
        ])

        // File list
        table.style = .fullWidth
        table.rowHeight = 28
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.usesAutomaticRowHeights = false
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = Theme.bg
        table.gridStyleMask = []
        table.focusRingType = .none
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        table.onOpen = { [weak self] in self?.openSelection() }
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        table.draggingDestinationFeedbackStyle = .none
        table.onDragExit = { [weak self] in self?.listSpring.cancel() }
        sidebar.onDrop = { [weak self] urls, folder, op, done in self?.drop(urls, into: folder, operation: op, landed: done) ?? false }
        sidebar.dropOperation = { [weak self] info, folder in self?.dropOperation(info, into: folder) ?? [] }
        table.onUp = { [weak self] in self?.goUp() }
        table.onSpace = { [weak self] in self?.quickLook(nil) }
        sidebar.menuFor = { [weak self] p in self?.treeMenu(for: p) }
        sidebar.onHover = { [weak self] p in self?.treeHovered(p) }
        homeView.extendMenu = { [weak self] m, p in self?.extendHomeMenu(m, p) }
        table.onGather = { Feedback.shared.play(.hover) }
        table.autosaveName = "FileScoutColumns"
        table.autosaveTableColumns = true
        addColumn("name", "Name", 380, sort: .name)
        addColumn("folder", "Folder", 260, sort: nil)
        addColumn("modified", "Date modified", 170, sort: .modified)
        addColumn("size", "Size", 90, sort: .size)
        addColumn("kind", "Kind", 150, sort: .kind)
        table.tableColumns.first { $0.identifier.rawValue == "folder" }?.isHidden = true
        table.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let header = NSTableHeaderView(frame: NSRect(x: 0, y: 0, width: 100, height: 32))
        table.headerView = header
        table.cornerView = nil
        updateHeaderSort()
        tableScroll.documentView = table
        tableScroll.wantsLayer = true
        tableScroll.hasVerticalScroller = true
        tableScroll.hasHorizontalScroller = false
        tableScroll.autohidesScrollers = true
        tableScroll.drawsBackground = true
        tableScroll.backgroundColor = Theme.bg
        tableScroll.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
        setUpViews(menu: contextMenu)

        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: content.topAnchor),
            top.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            top.heightAnchor.constraint(equalToConstant: Theme.Size.topbar),
            bar.leadingAnchor.constraint(equalTo: top.leadingAnchor, constant: 96),
            bar.trailingAnchor.constraint(equalTo: top.trailingAnchor, constant: -Theme.Space.s3),
            bar.centerYAnchor.constraint(equalTo: top.centerYAnchor),
            searchField.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            { let c = searchField.widthAnchor.constraint(equalToConstant: 260); c.priority = .init(740); return c }(),

            pathRow.topAnchor.constraint(equalTo: top.bottomAnchor),
            pathRow.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            pathRow.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pathRow.heightAnchor.constraint(equalToConstant: 42),
            nav.leadingAnchor.constraint(equalTo: pathRow.leadingAnchor, constant: Theme.Space.s2),
            nav.centerYAnchor.constraint(equalTo: pathRow.centerYAnchor),
            pathBar.leadingAnchor.constraint(equalTo: nav.trailingAnchor, constant: Theme.Space.s2),
            pathBar.trailingAnchor.constraint(equalTo: copyPathButton.leadingAnchor, constant: -Theme.Space.s1),
            pathBar.centerYAnchor.constraint(equalTo: pathRow.centerYAnchor),
            copyPathButton.trailingAnchor.constraint(equalTo: tools.leadingAnchor, constant: -Theme.Space.s3),
            copyPathButton.centerYAnchor.constraint(equalTo: pathRow.centerYAnchor),
            tools.trailingAnchor.constraint(equalTo: viewSwitch.leadingAnchor, constant: -Theme.Space.s3),
            tools.centerYAnchor.constraint(equalTo: pathRow.centerYAnchor),
            viewSwitch.trailingAnchor.constraint(equalTo: pathRow.trailingAnchor, constant: -Theme.Space.s3),
            viewSwitch.centerYAnchor.constraint(equalTo: pathRow.centerYAnchor),

            status.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            status.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            status.heightAnchor.constraint(equalToConstant: 28),
            sbar.leadingAnchor.constraint(equalTo: status.leadingAnchor, constant: Theme.Space.s4),
            sbar.trailingAnchor.constraint(equalTo: status.trailingAnchor, constant: -Theme.Space.s4),
            sbar.centerYAnchor.constraint(equalTo: status.centerYAnchor),

            side.topAnchor.constraint(equalTo: pathRow.bottomAnchor),
            pickBand.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            pickBand.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pickBand.bottomAnchor.constraint(equalTo: status.topAnchor),
            pickBandHeight,

            side.bottomAnchor.constraint(equalTo: pickBand.topAnchor),
            side.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            side.widthAnchor.constraint(equalToConstant: 240),
            sidebar.scroll.topAnchor.constraint(equalTo: side.topAnchor, constant: Theme.Space.s2),
            sidebar.scroll.bottomAnchor.constraint(equalTo: side.bottomAnchor),
            sidebar.scroll.leadingAnchor.constraint(equalTo: side.leadingAnchor),
            sidebar.scroll.trailingAnchor.constraint(equalTo: side.trailingAnchor, constant: -1),

            tableScroll.topAnchor.constraint(equalTo: pathRow.bottomAnchor),
            tableScroll.bottomAnchor.constraint(equalTo: pickBand.topAnchor),
            tableScroll.leadingAnchor.constraint(equalTo: side.trailingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            homeView.topAnchor.constraint(equalTo: pathRow.bottomAnchor),
            homeView.bottomAnchor.constraint(equalTo: pickBand.topAnchor),
            homeView.leadingAnchor.constraint(equalTo: side.trailingAnchor),
            homeView.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            grid.topAnchor.constraint(equalTo: tableScroll.topAnchor),
            grid.bottomAnchor.constraint(equalTo: tableScroll.bottomAnchor),
            grid.leadingAnchor.constraint(equalTo: tableScroll.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: tableScroll.trailingAnchor),
            columns.topAnchor.constraint(equalTo: tableScroll.topAnchor),
            columns.bottomAnchor.constraint(equalTo: tableScroll.bottomAnchor),
            columns.leadingAnchor.constraint(equalTo: tableScroll.leadingAnchor),
            columns.trailingAnchor.constraint(equalTo: tableScroll.trailingAnchor),

            emptyState.topAnchor.constraint(equalTo: tableScroll.topAnchor, constant: 32),
            emptyState.bottomAnchor.constraint(equalTo: tableScroll.bottomAnchor),
            emptyState.leadingAnchor.constraint(equalTo: tableScroll.leadingAnchor, constant: Theme.Space.s5),
            emptyState.trailingAnchor.constraint(equalTo: tableScroll.trailingAnchor, constant: -Theme.Space.s5),
        ])
    }

    private func addColumn(_ id: String, _ title: String, _ width: CGFloat, sort: SortField?) {
        let c = NSTableColumn(identifier: .init(id))
        c.title = title
        c.width = width
        c.minWidth = 60
        let hc = LineHeaderCell(textCell: title)
        hc.alignment = id == "size" ? .right : .left
        c.headerCell = hc
        if let s = sort { c.sortDescriptorPrototype = NSSortDescriptor(key: s.rawValue, ascending: true) }
        table.addTableColumn(c)
    }

    // MARK: navigation

    func go(to path: String, recordHistory: Bool = true) {
        if path == Home.key { showHome(recordHistory: recordHistory); return }
        // One spelling of each place: links resolved (~/Google Drive opens the cloud
        // folder itself), so the path bar, the list and the tree all name the same folder.
        let p = (path as NSString).standardizingPath.isEmpty ? path : URL(fileURLWithPath: (path as NSString).standardizingPath).resolvingSymlinksInPath().path
        if p == model.path && !searching && !atHome { sidebar.reveal(p); return }
        if recordHistory && !currentKey.isEmpty { back.append(currentKey); forward.removeAll() }
        atHome = false
        chooseView(for: p)
        endSearch(clearField: true)
        syncHomeVisibility()
        navStarted = DispatchTime.now().uptimeNanoseconds
        firstRowsMs = nil
        lastError = nil
        emptyState.isHidden = true
        model.open(p)
        table.reloadData()
        table.scrollRowToVisible(0)
        pathBar.show(p, relay: true)
        hoverRow = -1
        window?.title = pick?.prompt ?? (p as NSString).lastPathComponent
        searchField.placeholder = "Search " + ((p as NSString).lastPathComponent.isEmpty ? "this Mac" : (p as NSString).lastPathComponent)
        statusLeft.stringValue = "Reading…"
        statusRight.stringValue = ""
        updateButtons()
        sidebar.reveal(p)
    }

    // MARK: the Home page

    private func showHome(recordHistory: Bool) {
        if atHome && !searching { return }
        if recordHistory && !currentKey.isEmpty && !atHome { back.append(currentKey); forward.removeAll() }
        let home = NSHomeDirectory()
        atHome = true
        endSearch(clearField: true)
        lastError = nil
        emptyState.isHidden = true
        if model.path != home { model.open(home); table.reloadData() }
        clearHover()
        syncHomeVisibility()
        homeView.refresh()
        pathBar.showHome()
        window?.title = pick?.prompt ?? "Home"
        searchField.placeholder = "Search your home folder"
        statusLeft.stringValue = homeView.summary
        statusRight.stringValue = ""
        hoverRow = -1
        updateButtons()
        sidebar.reveal(Home.key)
    }

    /// The Home page shows unless a search is showing its results over it.
    func syncHomeVisibility() {
        let show = atHome && !searching
        homeView.isHidden = !show
        applyView()
        if show { emptyState.isHidden = true }
    }

    func openFromHome(_ p: String) {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: p, isDirectory: &isDir)
        if exists && isDir.boolValue && !["app", "bundle", "pkg"].contains((p as NSString).pathExtension) {
            go(to: p)
        } else if exists {
            if pick != nil { pickOpened([p]); return }
            NSWorkspace.shared.open(URL(fileURLWithPath: p))
        } else {
            flash("\((p as NSString).lastPathComponent) isn't there any more")
            Feedback.shared.play(.fail)
        }
    }

    @objc func goHomePage() { go(to: Home.key) }

    @objc func showSettings(_ sender: Any?) {
        if settingsPopover.isShown { settingsPopover.close(); return }
        (settingsPopover.contentViewController as? SettingsPanel)?.sync()
        settingsPopover.show(relativeTo: settingsButton.bounds, of: settingsButton, preferredEdge: .maxY)
    }

    /// Command-D: stars the selected items for Home's Favorites, or unstars them.
    @objc func toggleFavorite(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? selectedPaths()
        guard !paths.isEmpty else { Feedback.shared.play(.fail); return }
        let starred = Home.toggleFavorites(paths)
        Feedback.shared.play(.clip)
        let what = paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count)"
        flash(starred ? "starred \(what) · on Home" : "unstarred \(what)")
    }

    private func updateButtons() {
        backButton.isEnabled = !back.isEmpty
        forwardButton.isEnabled = !forward.isEmpty
        upButton.isEnabled = !atHome && model.path != "/"
        pickRefresh()
    }

    @objc func goBack() {
        guard let p = back.popLast() else { return }
        forward.append(currentKey)
        go(to: p, recordHistory: false)
    }
    // MARK: back with memory: the history stack

    private var historyStack: HistoryStack?

    @objc func showBackHistory(_ sender: Any?) { openHistory(tracking: false) }

    /// Opens the deck of earlier folders under the Back button. With `tracking`
    /// the press that opened it is still down: follow it until release, and jump
    /// to the card under the pointer. Without it, the keyboard drives the deck.
    func openHistory(tracking: Bool) {
        guard historyStack == nil, !back.isEmpty, let window = window, let content = window.contentView else { return }
        let stack = HistoryStack(paths: back.reversed())
        let b = backButton.convert(backButton.bounds, to: content)
        let x = min(max(b.minX - 4, 8), content.bounds.width - stack.frame.width - 8)
        stack.setFrameOrigin(NSPoint(x: x, y: b.minY - 6 - stack.frame.height))
        content.addSubview(stack, positioned: .above, relativeTo: nil)
        historyStack = stack
        stack.appear()
        Feedback.shared.play(.open)
        flash("\(two(stack.count)) back · \(tracking ? "release on one" : "↑↓ return")")

        if tracking {
            var pickAtRelease: Int?
            while let e = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture,
                                           inMode: .eventTracking, dequeue: true) {
                let over = stack.contains(windowPoint: e.locationInWindow)
                if over { stack.point(at: stack.convert(e.locationInWindow, from: nil).y) }
                if e.type == .leftMouseUp { pickAtRelease = over ? stack.pick : nil; break }
            }
            closeHistory(jumpTo: pickAtRelease)
        } else {
            stack.onPick = { [weak self] k in self?.closeHistory(jumpTo: k) }
            stack.onCancel = { [weak self] in self?.closeHistory(jumpTo: nil) }
            window.makeFirstResponder(stack)
        }
    }

    private func closeHistory(jumpTo k: Int?) {
        guard let stack = historyStack else { return }
        historyStack = nil
        stack.onCancel = nil; stack.onPick = nil
        if window?.firstResponder === stack { focusList() }
        stack.dismiss {}
        guard let k = k else { caption.stringValue = ""; return }
        Feedback.shared.play(.jump)
        jumpBack(k + 1)
    }

    /// Goes `n` folders back at once. The folders skipped over move onto the
    /// Forward list in order, so Forward retraces them one by one.
    private func jumpBack(_ n: Int) {
        guard n >= 1, n <= back.count else { return }
        let target = back[back.count - n]
        let skipped = back[(back.count - n + 1)...]
        forward.append(currentKey)
        forward.append(contentsOf: skipped.reversed())
        back.removeLast(n)
        go(to: target, recordHistory: false)
        if n > 1 { flash("jumped \(n) back") }
    }

    @objc func goForward() {
        guard let p = forward.popLast() else { return }
        back.append(currentKey)
        go(to: p, recordHistory: false)
    }
    @objc func goUp() {
        if searching { endSearch(clearField: true); return }
        guard model.path != "/" else { return }
        let child = model.path
        go(to: (model.path as NSString).deletingLastPathComponent)
        selectWhenLoaded = (child as NSString).lastPathComponent
    }
    @objc func goHome() { go(to: NSHomeDirectory()) }
    @objc func reload() { model.reload() }
    @objc func toggleSounds(_ sender: NSMenuItem) {
        Feedback.shared.soundsOn.toggle()
        if Feedback.shared.soundsOn { Feedback.shared.preview() }
        flash(Feedback.shared.soundsOn ? "sounds on" : "sounds off")
    }
    @objc func toggleHaptics(_ sender: NSMenuItem) {
        Feedback.shared.hapticsOn.toggle()
        flash(Feedback.shared.hapticsOn ? "haptics on" : "haptics off")
    }
    @objc func toggleHidden(_ sender: NSMenuItem) {
        model.showHidden.toggle()
        sender.state = model.showHidden ? .on : .off
    }
    @objc func focusSearch() { window?.makeFirstResponder(searchField.field) }

    var selectWhenLoaded: String?

    func path(ofRow row: Int) -> (String, Entry)? {
        if searching {
            guard row >= 0 && row < hits.count else { return nil }
            return (hits[row].path, hits[row].entry)
        }
        guard row >= 0 && row < model.entries.count else { return nil }
        let e = model.entries[row]
        return ((model.path as NSString).appendingPathComponent(e.name), e)
    }

    @objc func openSelection() {
        let clicked = clickedItem
        let rows = clicked >= 0 && !table.selectedRowIndexes.contains(clicked)
            ? IndexSet(integer: clicked) : table.selectedRowIndexes
        var files: [URL] = []
        for r in rows {
            guard let hit = path(ofRow: r) else { continue }
            let (p, e) = hit
            var isDir: ObjCBool = false
            let opensAsFolder = e.kind == .folder && !["app", "bundle", "pkg"].contains(e.fileExtension)
            let linkToFolder = e.kind == .link && FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue
            if (opensAsFolder || linkToFolder) && rows.count == 1 {
                go(to: linkToFolder ? (p as NSString).resolvingSymlinksInPath : p)
                return
            }
            files.append(URL(fileURLWithPath: p))
        }
        if pick != nil { pickOpened(files.map(\.path)); return }
        for f in files { NSWorkspace.shared.open(f) }
    }

    // MARK: paths and clipboard

    /// Goes to a typed or pasted path: a folder opens, a file opens its folder with
    /// the file selected.
    func goToPath(_ text: String) {
        let p = normalizePath(text)
        var isDir: ObjCBool = false
        guard !p.isEmpty, FileManager.default.fileExists(atPath: p, isDirectory: &isDir) else {
            flash("No file or folder at \(text.trimmingCharacters(in: .whitespacesAndNewlines))")
            return
        }
        if isDir.boolValue && !["app", "bundle", "pkg"].contains((p as NSString).pathExtension.lowercased()) {
            go(to: p)
        } else {
            let parent = (p as NSString).deletingLastPathComponent
            let name = (p as NSString).lastPathComponent
            if parent == model.path && !searching {
                if let i = model.entries.firstIndex(where: { $0.name == name }) {
                    table.selectRowIndexes([i], byExtendingSelection: false); table.scrollRowToVisible(i)
                }
            } else {
                go(to: parent)
                selectWhenLoaded = name
            }
        }
        focusList()
    }

    func selectedPaths() -> [String] {
        table.selectedRowIndexes.compactMap { path(ofRow: $0)?.0 }
    }

    /// A few words in the caption, which clear after a moment.
    func flash(_ text: String) {
        caption.stringValue = text
        flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            guard let self = self, self.caption.stringValue == text else { return }
            self.caption.stringValue = ""
        }
    }

    private func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    // MARK: pointer over the list: caption, tree peek, path preview

    override func mouseMoved(with event: NSEvent) {
        // The list's tracking area still reports while Home covers it.
        guard folderShowing, effectiveMode == .details else { if hoverRow != -1 { hoverRow = -1; clearHover() }; return }
        let row = table.row(at: table.convert(event.locationInWindow, from: nil))
        guard row != hoverRow else { return }
        hoverRow = row
        (hoverView as? LineRowView)?.hovered = false
        hoverView = row >= 0 ? table.rowView(atRow: row, makeIfNecessary: false) : nil
        (hoverView as? LineRowView)?.hovered = true
        guard row >= 0, let hit = path(ofRow: row) else { clearHover(); return }
        Feedback.shared.play(.hover)
        let (p, e) = hit
        flashTimer?.invalidate()
        caption.stringValue = "\(two(row + 1)) / \(two(table.numberOfRows))"
        if e.isFolder && !searching {
            sidebar.peek(p)
            pathBar.preview(e.name)
        } else {
            sidebar.peek(nil)
            pathBar.preview(nil)
        }
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { hoverRow = -1; clearHover() }
    private weak var hoverView: NSView?

    /// The tree's hover, mirrored: the list row for that folder lights up (when the
    /// list shows it) and the path bar previews it, as a list hover does the other way.
    private func treeHovered(_ p: String?) {
        (hoverView as? LineRowView)?.hovered = false
        hoverView = nil
        hoverRow = -1
        grid.setHover(-1)
        guard let p = p, !atHome, !searching, effectiveMode != .columns,
              (p as NSString).deletingLastPathComponent == model.path || (model.path == "/" && p.split(separator: "/").count == 1),
              let i = model.entries.firstIndex(where: { $0.name == (p as NSString).lastPathComponent }) else {
            pathBar.preview(nil); return
        }
        if effectiveMode == .details {
            let rv = table.rowView(atRow: i, makeIfNecessary: false) as? LineRowView
            rv?.hovered = true
            hoverView = rv
        } else {
            grid.setHover(i)
        }
        pathBar.preview(model.entries[i].name)
    }

    /// The pointer over an item in the Icons or List view: same read-out and tree
    /// peek as a row in Details.
    func gridHovered(_ row: Int) {
        guard row >= 0, let (p, e) = path(ofRow: row) else { clearHover(); return }
        Feedback.shared.play(.hover)
        flashTimer?.invalidate()
        caption.stringValue = "\(two(row + 1)) / \(two(numberOfRows(in: table)))"
        if e.isFolder && !searching { sidebar.peek(p); pathBar.preview(e.name) } else { sidebar.peek(nil); pathBar.preview(nil) }
    }

    private func clearHover() {
        (hoverView as? LineRowView)?.hovered = false
        hoverView = nil
        sidebar.peek(nil)
        pathBar.preview(nil)
        if caption.stringValue.contains(" / ") { caption.stringValue = "" }
    }

    /// The rows whose names are given glow and fade, 50 ms apart, a frame after
    /// they are drawn. Nothing moves; only their background changes.
    func glow(_ names: Set<String>) {
        guard !names.isEmpty, !searching else { return }
        let rows = model.entries.indices.filter { names.contains(model.entries[$0].name) }
        guard !rows.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let visible = self.table.rows(in: self.table.visibleRect)
            var k = 0
            for r in rows where r >= visible.location && r < visible.location + visible.length {
                (self.table.rowView(atRow: r, makeIfNecessary: false) as? LineRowView)?.glow(delay: Double(k) * 0.05)
                k += 1
            }
        }
    }

    @objc func copy(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? selectedPaths()
        guard !paths.isEmpty else { Feedback.shared.play(.fail); return }
        FileClipboard.copy(paths)
        Feedback.shared.play(.clip)
        table.reloadData(forRowIndexes: IndexSet(integersIn: 0..<table.numberOfRows), columnIndexes: [0])
        // A hairline runs under each copied row, 50 ms apart.
        let x = table.rect(ofColumn: 0).minX + 30
        for (k, r) in table.selectedRowIndexes.enumerated() {
            (table.rowView(atRow: r, makeIfNecessary: false) as? LineRowView)?.ripple(from: x, delay: Double(k) * 0.05)
        }
        flash(paths.count == 1 ? "copied \((paths[0] as NSString).lastPathComponent)" : "copied \(paths.count)")
    }

    @objc func cut(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? selectedPaths()
        guard !paths.isEmpty else { Feedback.shared.play(.fail); return }
        FileClipboard.copy(paths, cut: true)
        Feedback.shared.play(.clip)
        table.reloadData()
        flash(paths.count == 1 ? "cut \((paths[0] as NSString).lastPathComponent) · paste to move" : "cut \(paths.count) · paste to move")
    }

    @objc func copyPath(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? selectedPaths()
        let list = paths.isEmpty ? [model.path] : paths
        FileClipboard.copyPaths(list)
        flash(list.count == 1 ? "copied path \(list[0])" : "copied \(list.count) paths")
    }

    @objc func copyPathButtonTapped() {
        copyPath(nil)
        copyPathButton.icon = .check
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.copyPathButton.icon = .copy }
    }

    @objc func editPath(_ sender: Any?) { pathBar.beginEditing() }

    /// Command-V: files on the pasteboard are pasted here; a path is opened.
    @objc func paste(_ sender: Any?) { pasteFiles(move: false) }
    @objc func pasteMove(_ sender: Any?) { pasteFiles(move: true) }

    private func pasteFiles(move: Bool) {
        if FileClipboard.fileURLs().isEmpty {
            if let p = FileClipboard.pastedPath() { goToPath(p) } else { Feedback.shared.play(.fail) }
            return
        }
        guard !searching, !model.path.isEmpty else { flash("open a folder to paste into"); return }
        let folder = model.path
        flash("pasting…")
        FileClipboard.paste(into: folder, move: move) { [weak self] r, moved in
            guard let self = self else { return }
            let names = Set(r.done.map { ($0 as NSString).lastPathComponent })
            if self.model.path == folder {
                self.selectAfterChange = names
                let rows = IndexSet(self.model.entries.indices.filter { names.contains(self.model.entries[$0].name) })
                if !rows.isEmpty { self.table.selectRowIndexes(rows, byExtendingSelection: false); self.selectAfterChange = [] }
            }
            self.table.reloadData()
            Feedback.shared.play(r.failed.isEmpty ? .clip : .fail)
            if let f = r.failed.first {
                self.flash("couldn't paste \(f.0): \(f.1)")
            } else {
                let verb = moved ? "moved" : "pasted"
                let place = (folder as NSString).lastPathComponent
                self.flash(r.done.count == 1 ? "\(verb) \((r.done[0] as NSString).lastPathComponent) → \(place)" : "\(verb) \(r.done.count) → \(place)")
                if self.model.path == folder { self.glow(names) }
            }
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if payload(item) != nil { return true }          // right-click items carry their own paths
        if let v = validateViewItem(item) { return v }
        switch item.action {
        case #selector(quickLook(_:)), #selector(compress(_:)), #selector(makeAlias(_:)), #selector(copyName(_:)):
            return table.selectedRow >= 0 && folderShowing
        case #selector(toggleSounds(_:)): item.state = Feedback.shared.soundsOn ? .on : .off; return true
        case #selector(toggleHaptics(_:)): item.state = Feedback.shared.hapticsOn ? .on : .off; return true
        case #selector(copy(_:)), #selector(cut(_:)): return table.selectedRow >= 0 && folderShowing
        case #selector(toggleFavorite(_:)): return table.selectedRow >= 0 && folderShowing
        case #selector(newFolder(_:)): return !atHome && !searching && !inTrash
        case #selector(renameSelection(_:)), #selector(duplicateSelection(_:)), #selector(moveToTrash(_:)):
            return (table.selectedRow >= 0 || clickedItem >= 0) && folderShowing && !inTrash
        case #selector(putBackSelection(_:)): return inTrash && table.selectedRow >= 0
        case #selector(undoTrash(_:)): return !lastTrashed.isEmpty
        case #selector(paste(_:)): return !FileClipboard.fileURLs().isEmpty || FileClipboard.pastedPath() != nil
        case #selector(pasteMove(_:)): return !FileClipboard.fileURLs().isEmpty && !searching
        case #selector(goBack), #selector(showBackHistory(_:)): return !back.isEmpty
        case #selector(goForward): return !forward.isEmpty
        default: return true
        }
    }

    /// Linework entrance for the rows on screen: fade in and rise 8px, 30 ms apart.
    /// Runs after the first rows are drawn, so it never delays them.
    private func animateEntrance() {
        guard !measure, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        let now = CACurrentMediaTime()
        for (n, row) in (visible.location..<min(visible.location + visible.length, visible.location + 24)).enumerated() {
            guard let rv = table.rowView(atRow: row, makeIfNecessary: false), let layer = rv.layer else { continue }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0; fade.toValue = 1
            let rise = CABasicAnimation(keyPath: "transform.translation.y")
            rise.fromValue = 8; rise.toValue = 0
            let g = CAAnimationGroup()
            g.animations = [fade, rise]
            g.duration = 0.48
            g.beginTime = now + Double(n) * 0.03
            g.fillMode = .backwards
            g.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            layer.add(g, forKey: "enter")
        }
    }

    // MARK: model updates

    private func modelUpdated(_ u: FolderModel.Update) {
        defer { updateEmptyState() }
        if case .failed(let msg) = u { lastError = msg }
        if case .changed = u { sidebar.refresh(model.path) }    // new or renamed folders show in the tree too
        guard !searching else {
            if case .finished = u { /* folder finished in background while searching */ }
            return
        }
        if atHome { if case .finished = u { table.reloadData() }; return }
        switch u {
        case .firstRows:
            table.reloadData()
            // Measure until the rows are actually drawn, not just handed to the table.
            table.displayIfNeeded()
            let ms = Double(DispatchTime.now().uptimeNanoseconds - navStarted) / 1e6
            firstRowsMs = ms
            statusLeft.stringValue = "Reading… " + count(model.entries.count)
            statusRight.stringValue = String(format: "first rows %.0f ms", ms)
            if measure { print(String(format: "first-rows-drawn-ms=%.1f rows=%d", ms, model.entries.count)); fflush(stdout) }
            speedBars.add(ms)
            animateEntrance()
            maybeSwitchToMedia()
        case .progress:
            table.noteNumberOfRowsChanged()
            statusLeft.stringValue = "Reading… " + count(model.entries.count)
        case .finished(let ms, let n):
            table.reloadData()
            statusLeft.stringValue = count(n)
            statusRight.stringValue = String(format: "first rows %.0f ms · all %.0f ms", firstRowsMs ?? ms, ms)
            if let name = selectWhenLoaded, let i = model.entries.firstIndex(where: { $0.name == name }) {
                table.selectRowIndexes([i], byExtendingSelection: false)
                table.scrollRowToVisible(i)
            }
            selectWhenLoaded = nil
            if measure {
                print(String(format: "all-rows-ms=%.1f count=%d", ms, n)); fflush(stdout)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
            }
        case .changed:
            var sel = Set(table.selectedRowIndexes.compactMap { $0 < model.entries.count ? model.entries[$0].name : nil })
            if !selectAfterChange.isEmpty, model.entries.contains(where: { selectAfterChange.contains($0.name) }) {
                sel = selectAfterChange; selectAfterChange = []
            }
            table.reloadData()
            if !sel.isEmpty {
                let rows = IndexSet(model.entries.indices.filter { sel.contains(model.entries[$0].name) })
                table.selectRowIndexes(rows, byExtendingSelection: false)
            }
            updateSelectionStatus()
            if let n = renameAfterChange, let r = model.entries.firstIndex(where: { $0.name == n }) {
                renameAfterChange = nil
                DispatchQueue.main.async { [weak self] in self?.beginRename(row: r) }
            }
            let touched = model.lastChanged.filter { n in model.entries.contains { $0.name == n } }
            glow(Set(touched))
            if !touched.isEmpty && (caption.stringValue.isEmpty || caption.stringValue.hasSuffix("changed on disk")) {
                flash(touched.count == 1 ? "\(touched.first!) changed on disk" : "\(touched.count) changed on disk")
            }
        case .failed(let msg):
            table.reloadData()
            statusLeft.stringValue = msg
            if measure { print("error=\(msg)"); NSApp.terminate(nil) }
        }
    }

    private func count(_ n: Int) -> String {
        (MainWindowController.numFmt.string(from: NSNumber(value: n)) ?? "\(n)") + (n == 1 ? " item" : " items")
    }

    // MARK: search

    func searchChanged() {
        searchTimer?.invalidate()
        let text = searchField.stringValue
        if text.trimmingCharacters(in: .whitespaces).isEmpty { endSearch(clearField: false); return }
        // Wait for a short pause in typing; every new letter cancels the last search.
        searchTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            self?.runSearch(text)
        }
    }

    private func runSearch(_ text: String) {
        search?.cancel()
        hits = []
        let s = Search(query: text, scope: model.path, index: index)
        search = s
        syncHomeVisibility()
        searchDone = false
        emptyState.isHidden = true
        table.tableColumns.first { $0.identifier.rawValue == "folder" }?.isHidden = false
        table.reloadData()
        statusLeft.stringValue = "Searching…"
        searchField.busy = true
        statusRight.stringValue = ""
        var firstMs: Double?
        let started = DispatchTime.now().uptimeNanoseconds
        s.onHits = { [weak self, weak s] new in
            guard let self = self, let s = s, self.search === s else { return }
            if firstMs == nil { firstMs = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6 }
            let order = self.model.order
            self.hits.append(contentsOf: new)
            self.hits.sort { order.less($0.entry, $1.entry) }
            self.table.reloadData()
            self.statusLeft.stringValue = "Searching… " + self.count(self.hits.count)
            self.statusRight.stringValue = String(format: "first result %.0f ms", firstMs!)
        }
        s.onDone = { [weak self, weak s] ms in
            guard let self = self, let s = s, self.search === s else { return }
            self.searchDone = true
            self.searchField.busy = false
            self.updateEmptyState()
            self.statusLeft.stringValue = self.hits.isEmpty ? "No matches in this folder" : self.count(self.hits.count) + " found"
            self.statusRight.stringValue = firstMs == nil ? String(format: "done %.0f ms", ms)
                : String(format: "first result %.0f ms · done %.0f ms", firstMs!, ms)
            self.offerIndex()
        }
        s.start()
    }

    /// Spotlight skips some places; build the filename index for this folder the
    /// first time someone searches it, so later searches include those places.
    private func offerIndex() {
        guard let index = index, model.path != "/", index.root(covering: model.path) == nil,
              !index.building.contains(model.path) else { return }
        let root = model.path
        index.buildInBackground(root: root) { [weak self] n in
            guard let self = self, self.searching, self.model.path == root else { return }
            self.statusRight.stringValue += " · indexed \(self.count(n))"
        }
    }

    private func endSearch(clearField: Bool) {
        searchTimer?.invalidate()
        guard search != nil || clearField else { return }
        search?.cancel()
        search = nil
        hits = []
        searchField.busy = false
        if clearField { searchField.stringValue = "" }
        syncHomeVisibility()
        table.tableColumns.first { $0.identifier.rawValue == "folder" }?.isHidden = true
        table.reloadData()
        if atHome { statusLeft.stringValue = homeView.summary; updateEmptyState(); return }
        statusLeft.stringValue = model.isLoading ? "Reading…" : count(model.entries.count)
        updateEmptyState()
    }

    // MARK: table

    func numberOfRows(in tableView: NSTableView) -> Int { searching ? hits.count : model.entries.count }

    func tableView(_ tv: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        (tv.makeView(withIdentifier: .init("row"), owner: nil) as? LineRowView) ?? {
            let r = LineRowView(); r.identifier = .init("row"); return r
        }()
    }

    private func updateHeaderSort() {
        let d = table.sortDescriptors.first
        for c in table.tableColumns {
            (c.headerCell as? LineHeaderCell)?.sortAscending = (c.sortDescriptorPrototype?.key == d?.key && d != nil) ? d!.ascending : nil
        }
        table.headerView?.needsDisplay = true
    }

    /// Shows the Linework empty state when the list has nothing to show.
    private func updateEmptyState() {
        if atHome && !searching { emptyState.isHidden = true; return }
        if let err = lastError, !searching {
            let p = model.path
            if p.hasPrefix("/Volumes/"), !FileManager.default.fileExists(atPath: volumeRoot(p)) {
                emptyState.show("This drive isn't connected", "Plug it back in, or reconnect to the server, and File Scout opens it here.", figure: .unplugged)
            } else if !FileManager.default.fileExists(atPath: p) {
                emptyState.show("No folder at that path", "\u{201C}\(p)\u{201D} doesn't exist. It may have been moved or renamed. Press Command-L to try another path.", figure: .missing)
            } else {
                if accessDenied(p) { showNoAccess() } else { emptyState.show("Can't open this folder", err, figure: .denied) }
            }
        } else if searching {
            if hits.isEmpty && searchDone {
                emptyState.show("No matches for \u{201C}\(searchField.stringValue)\u{201D}", "Spotlight and the filename index found nothing with that in its name, here or in any folder inside.", figure: .noMatches)
            } else { emptyState.isHidden = true }
        } else if !model.isLoading && model.entries.isEmpty && accessDenied(model.path) {
            showNoAccess()
        } else if !model.isLoading && model.entries.isEmpty && inTrash {
            emptyState.show("The Trash is empty", "Things you move to the Trash (⌘⌫) show up here until it's emptied.", figure: .empty)
        } else if !model.isLoading && model.entries.isEmpty {
            let hidden = model.showHidden ? [] : hiddenItems(model.path)
            if !hidden.isEmpty {
                let names = hidden.prefix(3).joined(separator: ", ") + (hidden.count > 3 ? " and \(hidden.count - 3) more" : "")
                emptyState.show("Only hidden items here", "\(names). Press ⇧⌘. (Shift, Command and the full stop key) or View › Show hidden files to see them.", figure: .allHidden)
            } else {
                emptyState.show("This folder is empty", "Files you add here show up straight away.", figure: .empty)
            }
        } else {
            emptyState.isHidden = true
        }
    }

    /// Blocked by macOS privacy: say which permission, with a button to its page.
    private func showNoAccess() {
        let trash = model.path == MainWindowController.trashPath
        emptyState.show(trash ? "The Trash needs Full Disk Access" : "File Scout isn't allowed in here",
                        trash ? "macOS keeps every app out of the Trash unless you allow it. Turn File Scout on under Full Disk Access, then press ⌘R." : MainWindowController.privacyHelp,
                        figure: .denied,
                        action: ("Open Full Disk Access settings", { [weak self] in self?.openPrivacySettings(nil) }))
    }

    static let privacyHelp = "macOS is keeping File Scout out of this folder. Open System Settings › Privacy & Security › Files and Folders (or Full Disk Access), turn File Scout on, then press ⌘R. After an update you may need to turn it off and on again."

    /// macOS privacy (or plain permissions) blocks reading this folder.
    private func accessDenied(_ p: String) -> Bool {
        guard let d = opendir(p) else { return errno == EPERM || errno == EACCES }
        closedir(d)
        return false
    }

    /// "/Volumes/Name" for any path inside a mounted volume.
    private func volumeRoot(_ p: String) -> String {
        let parts = p.split(separator: "/", omittingEmptySubsequences: true)
        return parts.count >= 2 ? "/" + parts[0] + "/" + parts[1] : p
    }

    /// The hidden items in a folder that shows none, leaving out the ones macOS
    /// keeps everywhere (.DS_Store, .localized, Icon\r): a folder holding only
    /// those is simply empty. Stops after a few.
    private func hiddenItems(_ p: String) -> [String] {
        guard let d = opendir(p) else { return [] }
        defer { closedir(d) }
        let system: Set<String> = [".", "..", ".DS_Store", ".localized", "Icon\r", ".com.apple.timemachine.donotpresent"]
        var out: [String] = []
        while let e = readdir(d), out.count < 8 {
            let name = withUnsafeBytes(of: e.pointee.d_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if !system.contains(name) { out.append(name) }
        }
        return out
    }

    func tableView(_ tv: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        updateHeaderSort()
        guard let d = tv.sortDescriptors.first, let f = SortField(rawValue: d.key ?? "") else { return }
        let order = SortOrder(field: f, ascending: d.ascending)
        model.setOrder(order)                       // sorts off the main thread
        if searching {
            hits.sort { order.less($0.entry, $1.entry) }
            table.reloadData()
        }
    }

    func tableView(_ tv: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
        guard let col = col, let hit = path(ofRow: row) else { return nil }
        let (p, e) = hit
        let id = col.identifier
        let cell = (tv.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeCell(id)
        switch id.rawValue {
        case "name":
            let isCut = !FileClipboard.cutPaths.isEmpty && FileClipboard.cutPaths.contains(p)
            if isCut {
                // Cut files stay dashed until they are pasted somewhere.
                cell.textField?.attributedStringValue = NSAttributedString(string: e.name, attributes: [
                    .font: Theme.body, .foregroundColor: Theme.inkFaint,
                    .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDash.rawValue,
                    .underlineColor: Theme.figStrong])
            } else {
                cell.textField?.stringValue = e.name
            }
            cell.textField?.textColor = isCut ? Theme.inkFaint : (e.hidden ? Theme.inkMuted : Theme.ink)
            cell.imageView?.alphaValue = isCut ? 0.45 : 1
            let icon = Icons.icon(for: e, in: (p as NSString).deletingLastPathComponent)
            cell.imageView?.image = icon
            cell.imageView?.contentTintColor = Icons.isTemplate(e) ? Theme.inkMuted : nil
        case "folder":
            let parent = (p as NSString).deletingLastPathComponent
            let rel = parent.hasPrefix(model.path) ? String(parent.dropFirst(model.path.count)) : parent
            cell.textField?.stringValue = rel.isEmpty ? "." : (rel.hasPrefix("/") ? String(rel.dropFirst()) : rel)
        case "modified":
            cell.textField?.stringValue = MainWindowController.dateFmt.string(from: Date(timeIntervalSince1970: e.modified))
        case "size":
            cell.textField?.stringValue = e.size < 0 ? "--" : MainWindowController.sizeFmt.string(fromByteCount: e.size)
        default:
            cell.textField?.stringValue = Icons.kindName(for: e)
        }
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let tf = NSTextField(labelWithString: "")
        tf.lineBreakMode = .byTruncatingMiddle
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.cell?.truncatesLastVisibleLine = true
        cell.addSubview(tf)
        cell.textField = tf
        switch id.rawValue {
        case "name":
            tf.font = Theme.body; tf.textColor = Theme.ink
            let iv = NSImageView()
            iv.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(iv)
            cell.imageView = iv
            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Theme.Space.s3),
                iv.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                iv.widthAnchor.constraint(equalToConstant: 16), iv.heightAnchor.constraint(equalToConstant: 16),
                tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 8)])
        case "size":
            tf.font = Theme.mono(12); tf.textColor = Theme.inkMuted; tf.alignment = .right
            tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4).isActive = true
            NSLayoutConstraint.activate([tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -Theme.Space.s3),
                                         tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            return cell
        default:
            tf.font = Theme.body; tf.textColor = Theme.inkMuted
            tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Theme.Space.s3).isActive = true
        }
        NSLayoutConstraint.activate([
            tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -Theme.Space.s2),
            tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }

    // MARK: selection read-out

    func tableViewSelectionDidChange(_ notification: Notification) {
        mirrorSelectionToViews()
        updateSelectionStatus()
        pickRefresh()
    }

    /// "120 items · 4 selected · 4.0 GB" in the status bar, like Explorer.
    func updateSelectionStatus() {
        guard !atHome || searching else { return }
        let total = numberOfRows(in: table)
        let rows = table.selectedRowIndexes
        let base = searching ? "\(total) found" : count(model.isLoading ? model.entries.count : total)
        guard !rows.isEmpty else { statusLeft.stringValue = base; return }
        var bytes: Int64 = 0, folders = 0
        for r in rows {
            guard let (_, e) = path(ofRow: r) else { continue }
            if e.isFolder { folders += 1 } else if e.size > 0 { bytes += e.size }
        }
        var s = "\(base) · \(rows.count) selected"
        if bytes > 0 { s += " · " + MainWindowController.sizeFmt.string(fromByteCount: bytes) }
        if folders > 0 && bytes > 0 { s += " + \(folders == 1 ? "1 folder" : "\(folders) folders")" }
        statusLeft.stringValue = s
    }

    // MARK: drag and drop

    let listSpring = SpringLoader()

    func tableView(_ tv: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let (p, _) = path(ofRow: row) else { return nil }
        return URL(fileURLWithPath: p) as NSURL
    }

    /// The folder a row opens into, or nil for files.
    private func folderPath(ofRow row: Int) -> String? {
        guard let (p, e) = path(ofRow: row) else { return nil }
        if e.kind == .folder && !["app", "bundle", "pkg"].contains(e.fileExtension) { return p }
        var isDir: ObjCBool = false
        if e.kind == .link && FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue {
            return (p as NSString).resolvingSymlinksInPath
        }
        return nil
    }

    static func draggedURLs(_ info: NSDraggingInfo) -> [URL] {
        let opts: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: opts) as? [URL]) ?? []
    }

    /// Move on the same volume, copy across volumes or with Option held, like Finder.
    /// Never into itself, and no move into the folder the items are already in.
    func dropOperation(_ info: NSDraggingInfo, into folder: String) -> NSDragOperation {
        let urls = MainWindowController.draggedURLs(info)
        guard !urls.isEmpty else { return [] }
        if urls.contains(where: { folder == $0.path || folder.hasPrefix($0.path + "/") }) { return [] }
        let mask = info.draggingSourceOperationMask
        let wantCopy = NSEvent.modifierFlags.contains(.option) || !FileClipboard.sameVolume(urls[0].path, folder)
        let op: NSDragOperation
        if wantCopy || !mask.contains(.move) {
            op = mask.contains(.copy) ? .copy : []
        } else {
            if urls.allSatisfy({ ($0.path as NSString).deletingLastPathComponent == folder }) { return [] }
            op = .move
        }
        if !op.isEmpty {
            let what = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count)"
            let place = (folder as NSString).lastPathComponent
            flash(op == .copy ? "copy \(what) → \(place)" : "move \(what) → \(place) · ⌥ copies")
        }
        return op
    }

    func tableView(_ tv: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        if dropOperation == .on, let folder = folderPath(ofRow: row) {
            let op = self.dropOperation(info, into: folder)
            if !op.isEmpty {
                listSpring.aim(folder, row: tv.rowView(atRow: row, makeIfNecessary: false) as? LineRowView) { [weak self] f in
                    self?.go(to: f)
                    self?.flash("opened \((f as NSString).lastPathComponent) · keep holding to go deeper")
                }
                return op
            }
        }
        listSpring.cancel()
        // Anywhere else drops into the folder on screen.
        guard !searching, !model.path.isEmpty else { return [] }
        tv.setDropRow(-1, dropOperation: .on)
        return self.dropOperation(info, into: model.path)
    }

    func tableView(_ tv: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        let folder = row >= 0 ? folderPath(ofRow: row) : model.path
        guard let target = folder else { listSpring.cancel(); return false }
        let op = self.dropOperation(info, into: target)
        guard !op.isEmpty else { listSpring.cancel(); return false }
        return drop(MainWindowController.draggedURLs(info), into: target, operation: op) { [weak self] in
            if row >= 0 { self?.listSpring.land() } else { self?.listSpring.cancel() }
        }
    }

    /// Moves or copies dropped files, then reports in the caption.
    @discardableResult
    func drop(_ urls: [URL], into folder: String, operation op: NSDragOperation, landed: @escaping () -> Void) -> Bool {
        guard !urls.isEmpty else { return false }
        let move = op == .move
        FileClipboard.transfer(urls, into: folder, move: move) { [weak self] r in
            guard let self = self else { return }
            landed()
            Feedback.shared.play(r.failed.isEmpty ? (move ? .moved : .copied) : .fail)
            if let f = r.failed.first { self.flash("couldn't \(move ? "move" : "copy") \(f.0): \(f.1)"); return }
            let place = (folder as NSString).lastPathComponent
            let what = r.done.count == 1 ? (r.done[0] as NSString).lastPathComponent : "\(r.done.count)"
            self.flash("\(move ? "moved" : "copied") \(what) → \(place)")
            if self.model.path == folder { self.glow(Set(r.done.map { ($0 as NSString).lastPathComponent })) }
        }
        return true
    }

    func tableView(_ tv: NSTableView, draggingSession session: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) {
        listSpring.cancel()
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}
