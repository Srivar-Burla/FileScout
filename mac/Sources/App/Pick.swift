import AppKit

// File Scout as the file picker for Srivar's other apps (see INTEGRATION.md).
//
// Another app starts a separate File Scout window just for the pick:
//
//   open -n -W -a "File Scout.app" --args --pick file|files|folder|save --reply /tmp/x/reply.json
//        [--from "Clearflow"] [--title "Open a diagram"] [--start <folder or file>]
//        [--types mmd,md,txt] [--name "diagram.svg"]
//
// The window is the whole File Scout (tree, search, Home, new folder), with a bar
// at the bottom: what is being asked for, a name field when saving, Cancel and
// Choose. The answer goes to the reply file as JSON, then this window quits:
//
//   {"ok": true, "paths": ["/Users/me/a.pdf"]}     chosen
//   {"ok": false, "paths": []}                    cancelled or closed
//
// `open -W` waits until it quits, so the caller simply reads the reply file.
// Starting through LaunchServices (not running the binary as a child) keeps
// File Scout its own app for macOS privacy, so its folder access applies.

/// The Settings switch "Use for my other apps". The apps' helpers read this key
/// (`defaults read local.linework.filescout ServeOtherApps`); off sends them back to Finder.
enum OtherApps {
    static let key = "ServeOtherApps"
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

struct PickRequest {
    enum Kind: String { case file, files, folder, save }
    var kind: Kind
    var reply: String
    var from: String?
    var title: String?
    var start: String?
    var types: [String] = []     // lowercased extensions without the dot; empty = any file
    var name: String = ""

    static func parse(_ args: [String]) -> PickRequest? {
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard let k = value("--pick").flatMap(Kind.init(rawValue:)), let reply = value("--reply"), !reply.isEmpty else { return nil }
        var r = PickRequest(kind: k, reply: (reply as NSString).expandingTildeInPath)
        r.from = value("--from").flatMap { $0.isEmpty ? nil : $0 }
        r.title = value("--title").flatMap { $0.isEmpty ? nil : $0 }
        r.start = value("--start").map { ($0 as NSString).expandingTildeInPath }
        r.types = (value("--types") ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty }
        r.name = value("--name") ?? ""
        return r
    }

    /// What the bar says, e.g. "Clearflow wants a file · .mmd, .md or .txt".
    var prompt: String {
        if let t = title { return t }
        let who = from ?? "An app"
        switch kind {
        case .file: return "\(who) wants a file"
        case .files: return "\(who) wants one or more files"
        case .folder: return "\(who) wants a folder"
        case .save: return "\(who) wants a place to save"
        }
    }
    var typesNote: String {
        guard !types.isEmpty else { return "" }
        let dotted = types.map { "." + $0 }
        if dotted.count == 1 { return dotted[0] }
        return dotted.dropLast().joined(separator: ", ") + " or " + dotted.last!
    }
    func accepts(_ path: String) -> Bool {
        types.isEmpty || types.contains((path as NSString).pathExtension.lowercased())
    }

    /// Writes the answer once; later calls do nothing.
    private static var answered = false
    func answer(_ paths: [String]?) {
        guard !PickRequest.answered else { return }
        PickRequest.answered = true
        let body: [String: Any] = ["ok": paths != nil, "paths": paths ?? []]
        if let data = try? JSONSerialization.data(withJSONObject: body, options: []) {
            let tmp = reply + ".part"
            if FileManager.default.createFile(atPath: tmp, contents: data) {
                _ = try? FileManager.default.removeItem(atPath: reply)
                try? FileManager.default.moveItem(atPath: tmp, toPath: reply)
            }
        }
    }
}

/// A Linework input: 34px, radius-md, 1px line border that turns ink while typing.
final class LineField: NSView, NSTextFieldDelegate {
    let field = NSTextField()
    var onEnter: (() -> Void)?
    var onChange: (() -> Void)?
    private var editing = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        field.isBordered = false; field.isBezeled = false; field.drawsBackground = false
        field.focusRingType = .none
        field.font = Theme.sans(13); field.textColor = Theme.ink
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        addSubview(field)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Theme.Size.controlMd),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func controlTextDidBeginEditing(_ obj: Notification) { editing = true }
    func controlTextDidEndEditing(_ obj: Notification) { editing = false }
    func controlTextDidChange(_ obj: Notification) { onChange?() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { onEnter?(); return true }
        return false
    }
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let p = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.md, yRadius: Theme.Radius.md)
        Theme.surface.setFill(); p.fill()
        (editing ? Theme.ink : Theme.line).setStroke(); p.lineWidth = 1; p.stroke()
    }
}

extension MainWindowController {

    /// Turns this window into a picker: the bar at the bottom shows, the title says
    /// who is asking, and opening a file chooses it instead of opening it.
    func beginPick(_ req: PickRequest) {
        pick = req
        window?.setFrameAutosaveName("FileScoutPick")
        if let w = window, w.frame.width > 1000 { w.setContentSize(NSSize(width: 980, height: 640)); w.center() }
        window?.title = req.prompt
        pickPrompt.stringValue = req.prompt
        pickNote.stringValue = req.types.isEmpty ? "" : "Only " + req.typesNote
        pickNameField.isHidden = req.kind != .save
        pickNameField.field.stringValue = req.name
        pickNameField.field.placeholderAttributedString = NSAttributedString(string: "Name",
            attributes: [.foregroundColor: Theme.inkFaint, .font: Theme.sans(13)])
        pickNameField.onEnter = { [weak self] in self?.pickChoose() }
        pickNameField.onChange = { [weak self] in self?.pickRefresh() }
        pickChooseButton.onPress = { [weak self] in self?.pickChoose() }
        pickCancelButton.onPress = { [weak self] in self?.pickCancel() }
        pickBandHeight.constant = 60
        pickBand.isHidden = false
        table.allowsMultipleSelection = req.kind == .files
        pickRefresh()
    }

    /// Where the window starts: the asked-for folder (a file there is selected), else Home.
    func pickStart(_ req: PickRequest) -> String? {
        guard let s = req.start, FileManager.default.fileExists(atPath: s) else { return nil }
        return s
    }

    /// What Choose would answer right now, or nil when it can't yet.
    private func pickCandidate() -> [String]? {
        guard let req = pick else { return nil }
        let sel = selectedPaths()
        func isFolder(_ p: String) -> Bool {
            var d: ObjCBool = false
            return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue
                && !["app", "bundle", "pkg"].contains((p as NSString).pathExtension.lowercased())
        }
        switch req.kind {
        case .file, .files:
            let files = sel.filter { !isFolder($0) }
            guard !files.isEmpty, files.count == sel.count, files.allSatisfy(req.accepts) else { return nil }
            return req.kind == .file ? [files[0]] : files
        case .folder:
            if sel.count == 1, isFolder(sel[0]) { return sel }
            return atHome || searching ? nil : [model.path]
        case .save:
            let name = pickNameField.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !name.contains("/"), !atHome else { return nil }
            return [(model.path as NSString).appendingPathComponent(name)]
        }
    }

    /// Keeps the Choose button's words and state in step with the selection.
    func pickRefresh() {
        guard let req = pick else { return }
        let c = pickCandidate()
        switch req.kind {
        case .file, .files: pickChooseButton.title = "Choose"
        case .folder:
            let name = c.map { (($0[0]) as NSString).lastPathComponent } ?? ""
            pickChooseButton.title = name.isEmpty ? "Choose folder" : "Choose “\(name)”"
        case .save: pickChooseButton.title = "Save"
        }
        pickChooseButton.isEnabled = c != nil
        pickChooseWidth.constant = min(260, max(96, pickChooseButton.preferredWidth))
    }

    /// Open (double-click, Return, ⌘↓) on files while picking: choose them, or in
    /// save mode take the name, so saving over a file is one click away.
    func pickOpened(_ files: [String]) {
        guard let req = pick else { return }
        if req.kind == .save {
            if let f = files.first { pickNameField.field.stringValue = (f as NSString).lastPathComponent; pickRefresh() }
            return
        }
        if req.kind == .folder { return }
        let plain = files.filter { var d: ObjCBool = false; return !(FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue) }
        let ok = req.kind == .file ? Array(plain.prefix(1)) : plain
        guard !ok.isEmpty, ok.allSatisfy(req.accepts) else {
            flash(req.types.isEmpty ? "Choose a file" : "Choose a \(req.typesNote) file")
            Feedback.shared.play(.fail)
            return
        }
        finishPick(ok)
    }

    func pickChoose() {
        guard let req = pick, let c = pickCandidate() else { NSSound.beep(); return }
        if req.kind == .save, FileManager.default.fileExists(atPath: c[0]), let w = window {
            let a = NSAlert()
            a.messageText = "Replace “\((c[0] as NSString).lastPathComponent)”?"
            a.informativeText = "A file with this name is already in \((model.path as NSString).lastPathComponent). Saving replaces it."
            a.addButton(withTitle: "Replace")
            a.addButton(withTitle: "Cancel")
            a.beginSheetModal(for: w) { [weak self] r in if r == .alertFirstButtonReturn { self?.finishPick(c) } }
            return
        }
        finishPick(c)
    }

    @objc func pickCancel() {
        pick?.answer(nil)
        NSApp.terminate(nil)
    }

    private func finishPick(_ paths: [String]) {
        pick?.answer(paths)
        NSApp.terminate(nil)
    }
}

/// "Default for folders" (Settings): makes File Scout the Mac's file viewer, the way
/// Path Finder and ForkLift do it. Two settings, both undone by turning it off:
///   - Launch Services' default app for public.folder (folders opened by other apps,
///     `open ~/Documents` in Terminal), set back to Finder when off;
///   - the global NSFileViewer preference, which apps' "Show in Finder"
///     (activateFileViewerSelecting) follows once they are restarted; removed when off.
/// Finder's own windows and the Desktop still open folders in Finder.
/// Undo: turn the switch off. By hand: `defaults delete -g NSFileViewer`, then choose
/// Finder for folders (the switch, or duti / any default-apps tool).
enum DefaultViewer {
    static let me = "local.linework.filescout"
    static let finder = "com.apple.finder"

    static var isOn: Bool {
        let folder = (LSCopyDefaultRoleHandlerForContentType("public.folder" as CFString, .all)?.takeRetainedValue() as String?)?.lowercased()
        let viewer = UserDefaults.standard.string(forKey: "NSFileViewer")?.lowercased()   // reads the global domain too
        return folder == me || viewer == me
    }

    static func set(_ on: Bool) {
        _ = LSSetDefaultRoleHandlerForContentType("public.folder" as CFString, .all, (on ? me : finder) as CFString)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = on ? ["write", "-g", "NSFileViewer", "-string", me] : ["delete", "-g", "NSFileViewer"]
        p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
    }

    /// Finder itself, for File Scout's own "Show in Finder" (the file viewer may be File Scout now).
    static var finderURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: finder) }
}
