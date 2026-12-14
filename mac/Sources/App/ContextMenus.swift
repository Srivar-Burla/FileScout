import AppKit
import Quartz

/// The paths a menu item acts on, carried with the item so the same actions work
/// from the list, the tree and Home (where nothing is selected in the list).
final class MenuPayload: NSObject {
    let paths: [String]
    let app: URL?
    init(_ paths: [String], app: URL? = nil) { self.paths = paths; self.app = app }
}

/// Right-click menus modelled on Finder and Windows Explorer: Open With, Quick Look,
/// Get Info, Compress, Make Alias, New Folder with Selection, Open in Terminal,
/// Share, Copy name, Eject. Shared by the list, the tree and Home.
extension MainWindowController {

    func payload(_ sender: Any?) -> MenuPayload? { (sender as? NSMenuItem)?.representedObject as? MenuPayload }

    /// One menu item that carries its paths. The shortcut is shown as a reminder.
    @discardableResult
    func addItem(_ menu: NSMenu, _ title: String, _ action: Selector, _ paths: [String],
                 key: String = "", mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        i.target = self
        i.representedObject = MenuPayload(paths)
        return i
    }

    static func isFolder(_ p: String) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue
            && !["app", "bundle", "pkg"].contains((p as NSString).pathExtension.lowercased())
    }

    static func isVolume(_ p: String) -> Bool {
        let u = URL(fileURLWithPath: p)
        let v = try? u.resourceValues(forKeys: [.isVolumeKey, .volumeIsRootFileSystemKey, .volumeIsEjectableKey, .volumeIsRemovableKey])
        return v?.isVolume == true && v?.volumeIsRootFileSystem != true
    }

    /// Open With: the default app first, then the others that can open it, then Other…
    func openWithMenu(_ paths: [String]) -> NSMenuItem {
        let top = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        if let first = paths.first {
            let url = URL(fileURLWithPath: first)
            let def = NSWorkspace.shared.urlForApplication(toOpen: url)
            var apps = NSWorkspace.shared.urlsForApplications(toOpen: url)
            if let d = def { apps.removeAll { $0.standardizedFileURL == d.standardizedFileURL }; apps.insert(d, at: 0) }
            var seen = Set<String>()
            for (k, a) in apps.prefix(16).enumerated() {
                let name = FileManager.default.displayName(atPath: a.path).replacingOccurrences(of: ".app", with: "")
                guard seen.insert(name).inserted else { continue }
                let i = sub.addItem(withTitle: k == 0 && def != nil ? "\(name) (default)" : name,
                                    action: #selector(openWithApp(_:)), keyEquivalent: "")
                i.target = self
                i.representedObject = MenuPayload(paths, app: a)
                let icon = NSWorkspace.shared.icon(forFile: a.path)
                icon.size = NSSize(width: 16, height: 16)
                i.image = icon
                if k == 0 && def != nil && apps.count > 1 { sub.addItem(.separator()) }
            }
        }
        if !sub.items.isEmpty { sub.addItem(.separator()) }
        addItem(sub, "Other…", #selector(openWithOther(_:)), paths)
        top.submenu = sub
        return top
    }

    /// The items every menu shares, for paths that exist.
    func addSharedItems(to m: NSMenu, paths: [String], fromList: Bool) {
        guard let first = paths.first else { return }
        let one = paths.count == 1
        let name = (first as NSString).lastPathComponent
        let folder = one && MainWindowController.isFolder(first)

        if !folder { m.addItem(openWithMenu(paths)) }
        addItem(m, one ? "Quick Look “\(name)”" : "Quick Look \(paths.count) items", #selector(quickLook(_:)), paths, key: "y")
        addItem(m, "Show in Finder", #selector(showInFinder(_:)), paths, key: "r", mods: [.command, .option])
        if !fromList { addItem(m, "Show in enclosing folder", #selector(showInEnclosing(_:)), [first]) }
        m.addItem(.separator())
        addItem(m, "Get Info", #selector(getInfo(_:)), paths, key: "i")
        if fromList && !inTrash {
            addItem(m, "Rename", #selector(renameSelection(_:)), paths)
                .keyEquivalent = ""
            addItem(m, "Duplicate", #selector(duplicateSelection(_:)), paths, key: "d", mods: [.command, .shift])
        }
        addItem(m, "Make Alias", #selector(makeAlias(_:)), paths)
        addItem(m, one ? "Compress “\(name)”" : "Compress \(paths.count) items", #selector(compress(_:)), paths)
        if fromList && paths.count > 1 && !inTrash {
            addItem(m, "New Folder with Selection (\(paths.count) items)", #selector(newFolderWithSelection(_:)), paths)
        }
        m.addItem(.separator())
        addItem(m, paths.allSatisfy(Home.isFavorite) ? "Remove from Favorites" : "Add to Favorites", #selector(toggleFavorite(_:)), paths, key: "d")
        if folder && !Home.quickAccess.contains(first) { addItem(m, "Pin to Quick access", #selector(pinSelection(_:)), paths) }
        m.addItem(.separator())
        addItem(m, "Copy", #selector(copy(_:)), paths, key: "c")
        if fromList { addItem(m, "Cut", #selector(cut(_:)), paths, key: "x") }
        addItem(m, one ? "Copy path" : "Copy \(paths.count) paths", #selector(copyPath(_:)), paths, key: "c", mods: [.command, .option])
        addItem(m, one ? "Copy name" : "Copy names", #selector(copyName(_:)), paths)
        let share = NSSharingServicePicker(items: paths.map { URL(fileURLWithPath: $0) }).standardShareMenuItem
        m.addItem(share)
        addItem(m, "Open in Terminal", #selector(openInTerminal(_:)), [first])
        if one && MainWindowController.isVolume(first) {
            m.addItem(.separator())
            addItem(m, "Eject “\(name)”", #selector(eject(_:)), [first], key: "e")
        }
        if fromList || !(paths.contains { $0 == NSHomeDirectory() || MainWindowController.isVolume($0) }) {
            m.addItem(.separator())
            addItem(m, "Move to Trash", #selector(moveToTrash(_:)), paths,
                    key: String(Character(UnicodeScalar(NSBackspaceCharacter)!)))
        }
    }

    /// The tree's menu, for one folder in it.
    func treeMenu(for p: String) -> NSMenu? {
        let m = NSMenu()
        if p == Home.key {
            addItem(m, "Open Home", #selector(openPaths(_:)), [Home.key])
            return m
        }
        if p == MainWindowController.trashPath {
            addItem(m, "Open", #selector(openPaths(_:)), [p])
            addItem(m, "Empty Trash…", #selector(emptyTrash(_:)), [p])
            return m
        }
        guard FileManager.default.fileExists(atPath: p) else { return nil }
        addItem(m, "Open", #selector(openPaths(_:)), [p])
        addItem(m, "New Folder inside", #selector(newFolderInside(_:)), [p])
        addSharedItems(to: m, paths: [p], fromList: false)
        return m
    }

    /// Appended to Home's own tile, row and drive menus.
    func extendHomeMenu(_ m: NSMenu, _ p: String) {
        guard FileManager.default.fileExists(atPath: p) else { return }
        m.addItem(.separator())
        addSharedItems(to: m, paths: [p], fromList: false)
    }

    // MARK: actions

    @objc func openPaths(_ sender: Any?) {
        for p in payload(sender)?.paths ?? actionPaths() {
            if p == Home.key { go(to: p) } else { openFromHome(p) }
        }
    }

    @objc func openWithApp(_ sender: Any?) {
        guard let pl = payload(sender), let app = pl.app else { return }
        NSWorkspace.shared.open(pl.paths.map { URL(fileURLWithPath: $0) }, withApplicationAt: app,
                                configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let e = error { DispatchQueue.main.async { [weak self] in self?.flash("couldn't open: \(e.localizedDescription)"); Feedback.shared.play(.fail) } }
        }
        Feedback.shared.play(.open)
    }

    @objc func openWithOther(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? actionPaths()
        guard !paths.isEmpty, let window = window else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Open"
        panel.message = "Choose an app to open \(paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count) items")"
        panel.beginSheetModal(for: window) { r in
            guard r == .OK, let app = panel.url else { return }
            NSWorkspace.shared.open(paths.map { URL(fileURLWithPath: $0) }, withApplicationAt: app,
                                    configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }

    @objc func showInEnclosing(_ sender: Any?) {
        guard let p = payload(sender)?.paths.first else { return }
        if MainWindowController.isFolder(p) {
            go(to: (p as NSString).deletingLastPathComponent)      // the folder, selected in its parent
            selectAfterChange = [(p as NSString).lastPathComponent]
        } else {
            goToPath(p)                                            // opens the parent and selects the file
        }
    }

    // MARK: Quick Look

    @objc func quickLook(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? actionPaths()
        guard !paths.isEmpty, let panel = QLPreviewPanel.shared() else { Feedback.shared.play(.fail); return }
        quickLookURLs = paths.map { URL(fileURLWithPath: $0) }
        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible && sender == nil {
            panel.orderOut(nil); return
        }
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    // MARK: Get Info

    @objc func getInfo(_ sender: Any?) {
        var paths = payload(sender)?.paths ?? actionPaths()
        if paths.isEmpty && !atHome && !model.path.isEmpty { paths = [model.path] }
        guard !paths.isEmpty else { Feedback.shared.play(.fail); return }
        for p in paths.prefix(8) { InfoPanel.show(p) }
    }

    // MARK: Make Alias, Compress, New Folder with Selection

    @objc func makeAlias(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? actionPaths()
        var made: [String] = []
        for p in paths {
            let src = URL(fileURLWithPath: p)
            let folder = (p as NSString).deletingLastPathComponent
            var dest = FileClipboard.freeName(for: src.lastPathComponent + " alias", in: folder, copy: false)
            if !FileManager.default.isWritableFile(atPath: folder) {
                dest = FileClipboard.freeName(for: src.lastPathComponent + " alias", in: NSHomeDirectory() + "/Desktop", copy: false)
            }
            do {
                let data = try src.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
                try URL.writeBookmarkData(data, to: URL(fileURLWithPath: dest))
                made.append(dest)
            } catch {
                flash("couldn't make an alias: \((error as NSError).localizedDescription)"); Feedback.shared.play(.fail); return
            }
        }
        guard !made.isEmpty else { return }
        Feedback.shared.play(.copied)
        selectAfterChange = Set(made.map { ($0 as NSString).lastPathComponent })
        let where_ = (made[0] as NSString).deletingLastPathComponent
        flash(made.count == 1 ? "made \((made[0] as NSString).lastPathComponent)\(where_ == model.path ? "" : " in \((where_ as NSString).lastPathComponent)")" : "made \(made.count) aliases")
    }

    @objc func compress(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? actionPaths()
        guard let first = paths.first else { return }
        let folder = (first as NSString).deletingLastPathComponent
        let out = folder.isEmpty || !FileManager.default.isWritableFile(atPath: folder) ? NSHomeDirectory() + "/Desktop" : folder
        let base = paths.count == 1 ? (first as NSString).lastPathComponent + ".zip" : "Archive.zip"
        let dest = FileClipboard.freeName(for: base, in: out, copy: false)
        flash("compressing \(paths.count == 1 ? (first as NSString).lastPathComponent : "\(paths.count) items")…")
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            if paths.count == 1 {
                task.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                task.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", first, dest]
            } else {
                // zip keeps several items side by side, the way Finder's Archive.zip does.
                task.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                task.currentDirectoryURL = URL(fileURLWithPath: folder)
                task.arguments = ["-r", "-y", "-q", dest] + paths.map { ($0 as NSString).lastPathComponent }
            }
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            var ok = false
            do { try task.run(); task.waitUntilExit(); ok = task.terminationStatus == 0 } catch {}
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if ok {
                    Feedback.shared.play(.copied)
                    self.selectAfterChange = [(dest as NSString).lastPathComponent]
                    self.flash("made \((dest as NSString).lastPathComponent)")
                } else {
                    try? FileManager.default.removeItem(atPath: dest)
                    self.flash("couldn't compress"); Feedback.shared.play(.fail)
                }
            }
        }
    }

    @objc func newFolderWithSelection(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? actionPaths()
        guard !paths.isEmpty, !atHome, !searching, !inTrash else { Feedback.shared.play(.fail); return }
        let dest = FileClipboard.freeName(for: "New Folder With Items", in: model.path, copy: false)
        do {
            try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: false)
            for p in paths {
                try FileManager.default.moveItem(atPath: p, toPath: (dest as NSString).appendingPathComponent((p as NSString).lastPathComponent))
            }
            Feedback.shared.play(.moved)
            let name = (dest as NSString).lastPathComponent
            renameAfterChange = name
            flash("moved \(paths.count) into a new folder · type a name, Return to keep it")
        } catch {
            flash("couldn't make the folder: \((error as NSError).localizedDescription)"); Feedback.shared.play(.fail)
        }
    }

    @objc func newFolderInside(_ sender: Any?) {
        guard let p = payload(sender)?.paths.first else { return }
        go(to: p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.newFolder(nil) }
    }

    // MARK: copy name, Terminal, eject

    @objc func copyName(_ sender: Any?) {
        let paths = payload(sender)?.paths ?? actionPaths()
        guard !paths.isEmpty else { return }
        let names = paths.map { ($0 as NSString).lastPathComponent }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(names.joined(separator: "\n"), forType: .string)
        Feedback.shared.play(.clip)
        flash(names.count == 1 ? "copied name \(names[0])" : "copied \(names.count) names")
    }

    @objc func openInTerminal(_ sender: Any?) {
        var p = payload(sender)?.paths.first ?? (actionPaths().first ?? model.path)
        if !MainWindowController.isFolder(p) { p = (p as NSString).deletingLastPathComponent }
        guard !p.isEmpty else { return }
        let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
            ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([URL(fileURLWithPath: p)], withApplicationAt: terminal,
                                configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    @objc func eject(_ sender: Any?) {
        guard let p = payload(sender)?.paths.first else { return }
        let name = (p as NSString).lastPathComponent
        if model.path.hasPrefix(p) { go(to: Home.key) }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: p))
                DispatchQueue.main.async { [weak self] in Feedback.shared.play(.moved); self?.flash("ejected \(name)") }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    self?.flash("couldn't eject \(name): \((error as NSError).localizedDescription)"); Feedback.shared.play(.fail)
                }
            }
        }
    }
}

// MARK: Quick Look data

extension MainWindowController: QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { quickLookURLs.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        quickLookURLs[index] as NSURL
    }
}
