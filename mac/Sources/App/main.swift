import AppKit

let appVersion = "0.9.1"   // also VERSION in "Set up File Scout.command"; see RELEASING.md

final class AppDelegate: NSObject, NSApplicationDelegate {
    var main: MainWindowController!
    /// Set when another app started this window to pick a file (Pick.swift).
    let pick = PickRequest.parse(CommandLine.arguments)
    /// Paths handed over by `open -a "File Scout" <path>` before the window existed.
    private var pendingOpen: String?

    func applicationDidFinishLaunching(_ n: Notification) {
        Theme.registerFonts()
        buildMenu()
        let args = CommandLine.arguments
        main = MainWindowController()
        let support = (NSSearchPathForDirectoriesInDomains(.applicationSupportDirectory, .userDomainMask, true).first ?? NSHomeDirectory())
        main.index = try? NameIndex(file: support + "/File Scout/names.sqlite")
        if pick == nil { main.index?.watchAll() }   // the main window keeps the index fresh; a picker only reads it

        var start = Home.key       // the Home page, unless a folder was asked for
        if let i = args.firstIndex(of: "--measure"), i + 1 < args.count {
            main.measure = true
            start = args[i + 1]
        } else if args.count > 1, !args[1].hasPrefix("-"), FileManager.default.fileExists(atPath: args[1]) {
            start = args[1]
        }
        // Debug helpers: --appearance light|dark, --snapshot out.png (renders the
        // window's own views to a PNG, no screen recording needed), --dump-layout.
        if let i = args.firstIndex(of: "--write-sounds"), i + 1 < args.count {
            Feedback.writeSounds(to: args[i + 1]); exit(0)
        }
        if let i = args.firstIndex(of: "--appearance"), i + 1 < args.count {
            NSApp.appearance = NSAppearance(named: args[i + 1] == "dark" ? .darkAqua : .aqua)
        }
        let snapshot = args.firstIndex(of: "--snapshot").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        let dump = args.contains("--dump-layout")
        if snapshot != nil || dump {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self = self, let win = self.main.window, let content = win.contentView else { return }
                if dump {
                    print("window frame=\(win.frame) fullscreen=\(win.styleMask.contains(.fullScreen)) contentLayoutRect=\(win.contentLayoutRect)")
                    func walk(_ v: NSView, _ depth: Int) {
                        let pad = String(repeating: "  ", count: depth)
                        var extra = ""
                        if let t = v as? NSTextField { extra = " text=\"\(t.stringValue)\"" }
                        print("\(pad)\(type(of: v)) frame=\(v.frame) hidden=\(v.isHidden) alpha=\(v.alphaValue) ambiguous=\(v.hasAmbiguousLayout)\(extra)")
                        if depth < 6 && !(v is NSTableView) { v.subviews.forEach { walk($0, depth + 1) } }
                    }
                    walk(win.contentView!.superview ?? content, 0)
                }
                if let out = snapshot, let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                    content.cacheDisplay(in: content.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                    print("snapshot=\(out)")
                }
                fflush(stdout)
                NSApp.terminate(nil)
            }
        }
        if let req = pick {
            main.beginPick(req)
            pendingOpen = nil
            start = main.pickStart(req) ?? Home.key
        }
        main.showWindow(nil)
        main.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if start == Home.key || main.measure { main.go(to: start) } else { main.goToPath(start) }
        if let p = pendingOpen { pendingOpen = nil; main.goToPath(p) }
        main.focusList()
        if args.contains("--sync-check") { main.runSyncCheck() }
        // In-app updates from GitHub Releases (Updater.swift); not during test and measuring runs,
        // and not in a picker window, which quits as soon as a file is chosen.
        if snapshot == nil && !dump && !main.measure && !args.contains("--sync-check") && pick == nil { Updater.start() }
    }

    /// As the Mac's file viewer (DefaultViewer), apps' "Show in Finder" arrives as a
    /// "make objects visible" Apple event: show the first item, selected.
    func applicationWillFinishLaunching(_ n: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(reveal(_:reply:)),
            forEventClass: AEEventClass(kAEMiscStandards), andEventID: AEEventID(kAEMakeObjectsVisible))
    }
    @objc func reveal(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let list = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) else { return }
        var urls: [URL] = []
        let count = list.numberOfItems
        if count == 0 { if let u = list.fileURLValue { urls.append(u) } }
        else { for i in 1...count { if let u = list.atIndex(i)?.fileURLValue { urls.append(u) } } }
        application(NSApp, open: urls)
    }

    /// `open -a "File Scout" <folder or file>`: other apps' "Show in folder" lands here.
    /// A folder opens; a file opens its folder with the file selected.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let u = urls.first(where: { $0.isFileURL }) else { return }
        // A picker window is only for its caller. When it is the only File Scout running,
        // macOS hands it folders opened elsewhere: start a normal File Scout for those.
        if pick != nil {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.createsNewApplicationInstance = true
            NSWorkspace.shared.open([u], withApplicationAt: Bundle.main.bundleURL, configuration: cfg, completionHandler: nil)
            return
        }
        guard let main = main else { pendingOpen = u.path; return }
        main.goToPath(u.path)
        main.showWindow(nil)
        if main.window?.isMiniaturized == true { main.window?.deminiaturize(nil) }
        main.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A picker closed any way other than Choose (red button, ⌘Q, ⌘W) answers "cancelled".
    func applicationWillTerminate(_ n: Notification) { pick?.answer(nil) }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            bar.addItem(top)
        }
        func item(_ t: String, _ a: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods
            return i
        }
        let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        menu("File Scout", [
            item("About File Scout", #selector(about), ""),
            item("Check for Updates…", #selector(checkForUpdates), ""),
            .separator(),
            item("Hide File Scout", #selector(NSApplication.hide(_:)), "h"),
            item("Quit File Scout", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("File", [
            item("Open", #selector(MainWindowController.openSelection), down),
            item("New Folder", #selector(MainWindowController.newFolder(_:)), "n", [.command, .shift]),
            item("Find", #selector(MainWindowController.focusSearch), "f"),
            .separator(),
            item("Rename", #selector(MainWindowController.renameSelection(_:)), String(Character(UnicodeScalar(NSF2FunctionKey)!)), []),
            item("Duplicate", #selector(MainWindowController.duplicateSelection(_:)), "d", [.command, .shift]),
            item("Show in Finder", #selector(MainWindowController.showInFinder(_:)), "r", [.command, .option]),
            item("Get Info", #selector(MainWindowController.getInfo(_:)), "i"),
            item("Quick Look", #selector(MainWindowController.quickLook(_:)), "y"),
            item("Make Alias", #selector(MainWindowController.makeAlias(_:)), ""),
            item("Compress", #selector(MainWindowController.compress(_:)), ""),
            item("Open in Terminal", #selector(MainWindowController.openInTerminal(_:)), ""),
            .separator(),
            item("Move to Trash", #selector(MainWindowController.moveToTrash(_:)), String(Character(UnicodeScalar(NSBackspaceCharacter)!)), [.command]),
            item("Put Back", #selector(MainWindowController.putBackSelection(_:)), ""),
            item("Empty Trash…", #selector(MainWindowController.emptyTrash(_:)), String(Character(UnicodeScalar(NSBackspaceCharacter)!)), [.command, .shift]),
            .separator(),
            item("Close window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("Edit", [
            item("Undo Move to Trash", #selector(MainWindowController.undoTrash(_:)), "z"),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Copy path", #selector(MainWindowController.copyPath(_:)), "c", [.command, .option]),
            item("Add to Favorites", #selector(MainWindowController.toggleFavorite(_:)), "d"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Move item here", #selector(MainWindowController.pasteMove(_:)), "v", [.command, .option]),
            .separator(),
            item("Select all", #selector(NSText.selectAll(_:)), "a"),
        ])
        menu("View", [
            item("as Icons", #selector(MainWindowController.showAsIcons(_:)), "1"),
            item("as Details", #selector(MainWindowController.showAsDetails(_:)), "2"),
            item("as Columns", #selector(MainWindowController.showAsColumns(_:)), "3"),
            item("as List", #selector(MainWindowController.showAsList(_:)), "4"),
            item("Bigger icons", #selector(MainWindowController.biggerIcons(_:)), "="),
            item("Smaller icons", #selector(MainWindowController.smallerIcons(_:)), "-"),
            item("Use this view for new folders", #selector(MainWindowController.useViewAsDefault(_:)), ""),
            .separator(),
            item("Show hidden files", #selector(MainWindowController.toggleHidden(_:)), ".", [.command, .shift]),
            item("Reload", #selector(MainWindowController.reload), "r"),
            .separator(),
            item("Sounds", #selector(MainWindowController.toggleSounds(_:)), ""),
            item("Haptics", #selector(MainWindowController.toggleHaptics(_:)), ""),
        ])
        menu("Go", [
            item("Back", #selector(MainWindowController.goBack), "["),
            item("Back history…", #selector(MainWindowController.showBackHistory(_:)), "[", [.command, .option]),
            item("Forward", #selector(MainWindowController.goForward), "]"),
            item("Enclosing folder", #selector(MainWindowController.goUp), up),
            item("Home", #selector(MainWindowController.goHomePage), "h", [.command, .shift]),
            item("Home folder", #selector(MainWindowController.goHome), "h", [.command, .option, .shift]),
            .separator(),
            item("Go to path…", #selector(MainWindowController.editPath(_:)), "l"),
            item("Go to folder…", #selector(MainWindowController.editPath(_:)), "g", [.command, .shift]),
        ])
        menu("Help", [
            item("File Scout Help", #selector(showHelp), "?"),
            item("Keyboard Shortcuts", #selector(showShortcuts), "/"),
            .separator(),
            item("Open Full Disk Access Settings", #selector(MainWindowController.openPrivacySettings(_:)), ""),
        ])
        NSApp.mainMenu = bar
    }

    @objc func checkForUpdates() {
        if let r = Updater.available { UpdateWindow.open(r) } else { Updater.check(manual: true) }
    }

    @objc func showHelp() { HelpWindow.shared.show() }
    @objc func showShortcuts() { HelpWindow.shared.show(shortcuts: true) }

    @objc func about() {
        let a = NSAlert()
        a.messageText = "File Scout \(appVersion)"
        a.informativeText = "A fast file explorer with a folder tree. Open source, MIT licence."
        a.runModal()
    }
}

/// Debug: `--figures out.png` draws every empty-state figure, at rest and
/// answering a pointer, in light and dark, to one PNG, and quits. It draws into a
/// bitmap directly, so it needs no window and no screen recording.
func renderFigureSheet(to path: String) {
    let cw = 400, ch = 320, cols = EmptyKind.allCases.count, rows = 4
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: cw * cols, pixelsHigh: ch * rows, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.translateBy(x: 0, y: CGFloat(ch * rows))
    cg.scaleBy(x: 1, y: -1)
    let states: [(dark: Bool, pointed: Bool)] = [(false, false), (false, true), (true, false), (true, true)]
    for (r, st) in states.enumerated() {
        NSAppearance(named: st.dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            for (c, kind) in EmptyKind.allCases.enumerated() {
                let rect = CGRect(x: c * cw, y: r * ch, width: cw, height: ch)
                cg.setFillColor(Theme.bg.cgColor)
                cg.fill(rect)
                let s = kind.make()
                if st.pointed {
                    s.point(CGPoint(x: 270, y: 110))
                    for _ in 0..<240 { _ = s.tick(1.0 / 60) }
                }
                SketchView.render(s, in: cg, box: rect)
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

/// Debug: `--icon-sheet out.png` draws every file type icon (and the folder) at
/// each size used by the views, light on the left and dark on the right.
func renderIconSheet(to path: String) {
    let samples: [(String, FileType?)] = FileType.allCases.map { t in
        let ext: String
        switch t {
        case .image: ext = "jpg"; case .video: ext = "mp4"; case .audio: ext = "mp3"; case .pdf: ext = "pdf"
        case .doc: ext = "docx"; case .text: ext = "md"; case .sheet: ext = "xlsx"; case .slides: ext = "pptx"
        case .code: ext = "swift"; case .data: ext = "json"; case .archive: ext = "zip"; case .diskImage: ext = "dmg"
        case .font: ext = "otf"; case .design: ext = "psd"; case .ebook: ext = "epub"; case .script: ext = "sh"
        case .key: ext = "pem"; case .web: ext = "webloc"; case .generic: ext = "bin"
        }
        return (ext, t)
    } + [("", nil)]
    let sizes: [CGFloat] = [16, 32, 56, 96, 160]
    let scale: CGFloat = 2, labelW: CGFloat = 170, gap: CGFloat = 28, rowH: CGFloat = 176
    let panelW = labelW + sizes.reduce(0, +) + gap * CGFloat(sizes.count + 1)
    let W = panelW * 2, H = rowH * CGFloat(samples.count) + 40
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale), bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: scale, y: scale)
    for (panel, dark) in [false, true].enumerated() {
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            let x0 = CGFloat(panel) * panelW
            Theme.bg.setFill(); NSRect(x: x0, y: 0, width: panelW, height: H).fill()
            let head = NSAttributedString(string: dark ? "Dark" : "Light", attributes: [.font: Theme.sans(14, medium: true), .foregroundColor: Theme.inkMuted])
            head.draw(at: NSPoint(x: x0 + 20, y: H - 30))
            for (r, (ext, t)) in samples.enumerated() {
                let top = H - 40 - CGFloat(r) * rowH
                let mid = top - rowH / 2
                let name = t.map { "\($0.label)  .\(ext)" } ?? "Folder"
                NSAttributedString(string: name, attributes: [.font: Theme.sans(13), .foregroundColor: Theme.ink])
                    .draw(at: NSPoint(x: x0 + 20, y: mid - 8))
                var x = x0 + labelW + gap
                for sz in sizes {
                    let img: NSImage
                    if let t = t { img = sz <= 16 ? TypeIcon.image(t, ext: ext, size: 16) : TypeIcon.image(t, ext: ext, size: sz) }
                    else { img = sz <= 16 ? tinted(LineIcon.folder.image, Theme.inkMuted) : TypeIcon.folder(size: sz) }
                    img.draw(in: NSRect(x: x, y: mid - sz / 2, width: sz, height: sz))
                    x += sz + gap
                }
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

if let i = CommandLine.arguments.firstIndex(of: "--icon-sheet"), i + 1 < CommandLine.arguments.count {
    renderIconSheet(to: CommandLine.arguments[i + 1])
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--figures"), i + 1 < CommandLine.arguments.count {
    renderFigureSheet(to: CommandLine.arguments[i + 1])
    exit(0)
}

// Tooltips show sooner than macOS's default (about a second), so the top bar
// explains itself while the pointer rests on it.
UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 350])

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
