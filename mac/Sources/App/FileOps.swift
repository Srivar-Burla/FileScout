import AppKit

/// New Folder, Rename, Duplicate, Move to Trash (with Put Back), Empty Trash,
/// Show in Finder and the list's right-click menu.
extension MainWindowController: NSMenuDelegate, NSTextFieldDelegate {

    static let trashPath = NSHomeDirectory() + "/.Trash"
    private static let trashLogKey = "trashLog"     // trashed path -> where it came from

    var inTrash: Bool { !atHome && model.path == MainWindowController.trashPath }
    private var canWriteHere: Bool { !atHome && !searching && !model.path.isEmpty && !inTrash }

    // MARK: new folder

    @objc func newFolder(_ sender: Any?) {
        guard canWriteHere else { flash("open a folder to make one in"); Feedback.shared.play(.fail); return }
        let dest = FileClipboard.freeName(for: "untitled folder", in: model.path, copy: false)
        do {
            try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: false)
            Feedback.shared.play(.clip)
            let name = (dest as NSString).lastPathComponent
            if let r = model.entries.firstIndex(where: { $0.name == name }) { beginRename(row: r) } else { renameAfterChange = name }
            flash("new folder · type a name, Return to keep it")
        } catch {
            flash("couldn't make a folder: \((error as NSError).localizedDescription)")
            Feedback.shared.play(.fail)
        }
    }

    // MARK: rename, in place

    @objc func renameSelection(_ sender: Any?) {
        let row = clickedItem >= 0 ? clickedItem : table.selectedRow
        guard row >= 0, !inTrash else { Feedback.shared.play(.fail); return }
        beginRename(row: row)
    }

    func beginRename(row: Int) {
        guard row < table.numberOfRows else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        guard let tf = renameField(row: row), let (p, _) = path(ofRow: row) else { return }
        renaming = p
        tf.stringValue = (p as NSString).lastPathComponent
        tf.isEditable = true
        tf.isSelectable = true
        tf.delegate = self
        window?.makeFirstResponder(tf)
        // Select the name without its extension, like Finder.
        let name = tf.stringValue as NSString
        let ext = name.pathExtension
        let len = ext.isEmpty || name.hasPrefix(".") ? name.length : name.length - ext.count - 1
        tf.currentEditor()?.selectedRange = NSRange(location: 0, length: max(0, len))
    }

    func controlTextDidEndEditing(_ note: Notification) {
        guard let tf = note.object as? NSTextField, let old = renaming else { return }
        renaming = nil
        tf.isEditable = false
        tf.isSelectable = false
        let movement = (note.userInfo?["NSTextMovement"] as? Int) ?? 0
        let newName = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        focusList()
        let oldName = (old as NSString).lastPathComponent
        guard movement != NSTextMovement.cancel.rawValue, !newName.isEmpty, newName != oldName else {
            tf.stringValue = oldName; return
        }
        guard !newName.contains("/"), !newName.contains(":") else {
            tf.stringValue = oldName; flash("names can't contain / or :"); Feedback.shared.play(.fail); return
        }
        let dest = ((old as NSString).deletingLastPathComponent as NSString).appendingPathComponent(newName)
        if FileManager.default.fileExists(atPath: dest) && newName.lowercased() != oldName.lowercased() {
            tf.stringValue = oldName; flash("\(newName) is already here"); Feedback.shared.play(.fail); return
        }
        do {
            try FileManager.default.moveItem(atPath: old, toPath: dest)
            selectAfterChange = [newName]
            flash("renamed → \(newName)")
            Feedback.shared.play(.clip)
        } catch {
            tf.stringValue = oldName
            flash("couldn't rename: \((error as NSError).localizedDescription)")
            Feedback.shared.play(.fail)
        }
    }

    // MARK: duplicate

    @objc func duplicateSelection(_ sender: Any?) {
        let paths = actionPaths(sender)
        guard !paths.isEmpty, canWriteHere || searching else { Feedback.shared.play(.fail); return }
        let groups = Dictionary(grouping: paths) { ($0 as NSString).deletingLastPathComponent }
        for (folder, items) in groups {
            FileClipboard.transfer(items.map { URL(fileURLWithPath: $0) }, into: folder, move: false) { [weak self] r in
                guard let self = self else { return }
                if let f = r.failed.first { self.flash("couldn't duplicate \(f.0): \(f.1)"); Feedback.shared.play(.fail); return }
                Feedback.shared.play(.copied)
                let names = Set(r.done.map { ($0 as NSString).lastPathComponent })
                self.selectAfterChange = names
                self.flash(r.done.count == 1 ? "duplicated → \((r.done[0] as NSString).lastPathComponent)" : "duplicated \(r.done.count)")
            }
        }
    }

    // MARK: Trash

    @objc func moveToTrash(_ sender: Any?) {
        let paths = actionPaths(sender)
        guard !paths.isEmpty, !inTrash else { Feedback.shared.play(.fail); return }
        NSWorkspace.shared.recycle(paths.map { URL(fileURLWithPath: $0) }) { moved, error in
          DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            var log = UserDefaults.standard.dictionary(forKey: MainWindowController.trashLogKey) as? [String: String] ?? [:]
            var batch: [String: String] = [:]
            for (from, to) in moved { log[to.path] = from.path; batch[to.path] = from.path }
            UserDefaults.standard.set(log, forKey: MainWindowController.trashLogKey)
            self.lastTrashed = batch
            if let e = error, moved.isEmpty {
                self.flash("couldn't move to Trash: \(e.localizedDescription)"); Feedback.shared.play(.fail); return
            }
            Feedback.shared.play(.moved)
            let what = paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(moved.count)"
            self.flash("moved \(what) to Trash · ⌘Z puts back")
          }
        }
    }

    /// ⌘Z after Move to Trash: puts that batch back.
    @objc func undoTrash(_ sender: Any?) {
        guard !lastTrashed.isEmpty else { Feedback.shared.play(.fail); return }
        putBack(Array(lastTrashed.keys))
        lastTrashed = [:]
    }

    @objc func putBackSelection(_ sender: Any?) { putBack(actionPaths(sender)) }

    /// Moves trashed items back where File Scout trashed them from. Items that
    /// Finder or another app trashed have no record here; those say so.
    func putBack(_ trashed: [String]) {
        var log = UserDefaults.standard.dictionary(forKey: MainWindowController.trashLogKey) as? [String: String] ?? [:]
        var back = 0, unknown = 0, failed: String?
        for t in trashed {
            guard let original = log[t] else { unknown += 1; continue }
            let folder = (original as NSString).deletingLastPathComponent
            let dest = FileManager.default.fileExists(atPath: original)
                ? FileClipboard.freeName(for: (original as NSString).lastPathComponent, in: folder, copy: true) : original
            do {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                try FileManager.default.moveItem(atPath: t, toPath: dest)
                log[t] = nil; back += 1
            } catch { failed = (error as NSError).localizedDescription }
        }
        UserDefaults.standard.set(log, forKey: MainWindowController.trashLogKey)
        if let f = failed { flash("couldn't put back: \(f)"); Feedback.shared.play(.fail); return }
        if back > 0 { Feedback.shared.play(.moved); flash(back == 1 ? "put back 1" : "put back \(back)") }
        if unknown > 0 {
            flash("\(back > 0 ? "put back \(back) · " : "")\(unknown) trashed outside File Scout: use Put Back in Finder")
            if back == 0 { Feedback.shared.play(.fail) }
        }
    }

    @objc func emptyTrash(_ sender: Any?) {
        let trash = MainWindowController.trashPath
        let items: [String]
        do {
            items = try FileManager.default.contentsOfDirectory(atPath: trash)
        } catch {
            go(to: trash)    // shows the Full Disk Access state
            return
        }
        guard !items.isEmpty else { flash("Trash is already empty"); return }
        let a = NSAlert()
        a.messageText = "Erase \(items.count == 1 ? "the item" : "all \(items.count) items") in the Trash?"
        a.informativeText = "They are deleted for good. This can't be undone."
        a.alertStyle = .warning
        a.addButton(withTitle: "Empty Trash")
        a.addButton(withTitle: "Cancel")
        a.buttons.first?.hasDestructiveAction = true
        guard let win = window else { return }
        a.beginSheetModal(for: win) { [weak self] r in
            guard r == .alertFirstButtonReturn else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                var failed = 0
                for n in items {
                    do { try FileManager.default.removeItem(atPath: trash + "/" + n) } catch { failed += 1 }
                }
                DispatchQueue.main.async {
                    UserDefaults.standard.removeObject(forKey: MainWindowController.trashLogKey)
                    self?.lastTrashed = [:]
                    if failed > 0 { self?.flash("erased \(items.count - failed) · \(failed) couldn't be erased"); Feedback.shared.play(.fail) }
                    else { self?.flash("Trash emptied"); Feedback.shared.play(.moved) }
                }
            }
        }
    }

    @objc func openPrivacySettings(_ sender: Any?) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
        NSWorkspace.shared.open(url)
    }

    // MARK: Finder

    @objc func showInFinder(_ sender: Any?) {
        let paths = actionPaths(sender)
        // When File Scout is the Mac's file viewer, the usual calls would come straight back
        // here, so Finder is asked by name: it opens the folder (a file's own folder).
        if DefaultViewer.isOn, let finder = DefaultViewer.finderURL {
            let target = paths.first.map { p -> String in
                var d: ObjCBool = false
                return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue ? p : (p as NSString).deletingLastPathComponent
            } ?? model.path
            NSWorkspace.shared.open([URL(fileURLWithPath: target)], withApplicationAt: finder, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        if paths.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: model.path)); return }
        NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
    }

    // MARK: right-click menu

    /// The right-clicked row when it isn't part of the selection, else the selection.
    func actionPaths(_ sender: Any? = nil) -> [String] {
        if let p = payload(sender)?.paths { return p }
        let r = clickedItem
        if r >= 0 && !table.selectedRowIndexes.contains(r) { return path(ofRow: r).map { [$0.0] } ?? [] }
        return selectedPaths()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let r = clickedItem
        if r >= 0 && !table.selectedRowIndexes.contains(r) { table.selectRowIndexes([r], byExtendingSelection: false) }
        func add(_ t: String, _ a: Selector) { menu.addItem(withTitle: t, action: a, keyEquivalent: "").target = self }
        let onItem = r >= 0
        if inTrash {
            if onItem { add("Put Back", #selector(putBackSelection(_:))); add("Show in Finder", #selector(showInFinder(_:))); menu.addItem(.separator()) }
            add("Empty Trash…", #selector(emptyTrash(_:)))
            return
        }
        if onItem {
            let paths = actionPaths()
            add("Open", #selector(openSelection))
            addSharedItems(to: menu, paths: paths, fromList: true)
            if !FileClipboard.fileURLs().isEmpty {
                let i = menu.items.firstIndex { $0.action == #selector(copyName(_:)) } ?? menu.items.count - 1
                let paste = NSMenuItem(title: "Paste here", action: #selector(paste(_:)), keyEquivalent: "v")
                paste.target = self
                menu.insertItem(paste, at: i + 1)
            }
        } else {
            let here = atHome || model.path.isEmpty ? [] : [model.path]
            add("New Folder", #selector(newFolder(_:)))
            if !FileClipboard.fileURLs().isEmpty { add("Paste", #selector(paste(_:))) }
            menu.addItem(.separator())
            if !here.isEmpty {
                addItem(menu, "Get Info", #selector(getInfo(_:)), here, key: "i")
                addItem(menu, "Copy path", #selector(copyPath(_:)), here, key: "c", mods: [.command, .option])
                addItem(menu, "Open in Terminal", #selector(openInTerminal(_:)), here)
                addItem(menu, "Show in Finder", #selector(showInFinder(_:)), here, key: "r", mods: [.command, .option])
            }
            menu.addItem(.separator())
            if !atHome {
                let view = NSMenuItem(title: "View as", action: nil, keyEquivalent: "")
                let vm = NSMenu()
                for m in ViewMode.ordered {
                    let sel: Selector
                    switch m {
                    case .icons: sel = #selector(showAsIcons(_:)); case .list: sel = #selector(showAsList(_:))
                    case .details: sel = #selector(showAsDetails(_:)); case .columns: sel = #selector(showAsColumns(_:))
                    }
                    let i = vm.addItem(withTitle: m.title, action: sel, keyEquivalent: m.key)
                    i.target = self
                    i.state = choice.mode == m ? .on : .off
                }
                view.submenu = vm
                menu.addItem(view)
                menu.addItem(sortMenu())
            }
            let hidden = menu.addItem(withTitle: "Show hidden items", action: #selector(toggleHidden(_:)), keyEquivalent: ".")
            hidden.keyEquivalentModifierMask = [.command, .shift]
            hidden.target = self
            hidden.state = model.showHidden ? .on : .off
        }
    }

    @objc func pinSelection(_ sender: Any?) {
        for p in actionPaths(sender) { Home.pin(p) }
        flash("pinned to Quick access on Home")
        Feedback.shared.play(.clip)
    }
}
