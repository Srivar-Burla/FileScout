import AppKit

/// "About & how to use File Scout": a Linework guide in its own window, opened from
/// File Scout › About File Scout, the Help menu (File Scout Help, Keyboard Shortcuts ⌘/)
/// and from Home's tips card. It starts with what File Scout is and the first steps,
/// and ends with the version, licence and source link.
final class HelpWindow: NSWindowController {
    static let shared = HelpWindow()
    private let text = NSTextView()
    private var shortcutsRange = NSRange(location: 0, length: 0)

    private init() {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 720),
                           styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        win.title = "File Scout Help"
        win.backgroundColor = Theme.bg
        win.minSize = NSSize(width: 460, height: 360)
        win.setFrameAutosaveName("FileScoutHelp")
        if win.frame.origin == .zero { win.center() }
        super.init(window: win)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.bg
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = true
        text.backgroundColor = Theme.bg
        text.textContainerInset = NSSize(width: 36, height: 32)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        scroll.documentView = text
        win.contentView = scroll
        text.textStorage?.setAttributedString(build())
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(shortcuts: Bool = false) {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        let target = shortcuts ? shortcutsRange : NSRange(location: 0, length: 0)
        text.scrollRangeToVisible(target)
        if shortcuts, let clip = text.enclosingScrollView?.contentView, let lm = text.layoutManager, let tc = text.textContainer {
            // Put the Shortcuts heading at the top rather than just in view.
            let glyphs = lm.glyphRange(forCharacterRange: target, actualCharacterRange: nil)
            let r = lm.boundingRect(forGlyphRange: glyphs, in: tc)
            clip.scroll(to: NSPoint(x: 0, y: max(0, r.minY + text.textContainerInset.height - 8)))
            text.enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }

    // MARK: the guide

    private func build() -> NSAttributedString {
        let out = NSMutableAttributedString()
        let para = NSMutableParagraphStyle(); para.lineSpacing = 3; para.paragraphSpacing = 8
        let body: [NSAttributedString.Key: Any] = [.font: Theme.sans(13), .foregroundColor: Theme.inkMuted, .paragraphStyle: para]
        let strong: [NSAttributedString.Key: Any] = [.font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink, .paragraphStyle: para]
        func title(_ s: String) {
            let p = NSMutableParagraphStyle(); p.paragraphSpacing = 6
            let t = NSMutableAttributedString(string: "File ", attributes: [.font: Theme.sans(22, medium: true), .foregroundColor: Theme.ink, .paragraphStyle: p])
            t.append(NSAttributedString(string: s + "\n", attributes: [.font: Theme.serifItalic(25), .foregroundColor: Theme.ink, .paragraphStyle: p]))
            out.append(t)
        }
        func heading(_ s: String) {
            let p = NSMutableParagraphStyle(); p.paragraphSpacingBefore = 18; p.paragraphSpacing = 6
            out.append(NSAttributedString(string: s + "\n", attributes: [.font: Theme.sans(15, medium: true), .foregroundColor: Theme.ink, .paragraphStyle: p]))
        }
        func line(_ lead: String, _ rest: String) {
            out.append(NSAttributedString(string: lead, attributes: strong))
            out.append(NSAttributedString(string: (lead.isEmpty ? "" : " ") + rest + "\n", attributes: body))
        }
        func keys(_ rows: [(String, String)]) {
            let p = NSMutableParagraphStyle()
            p.tabStops = [NSTextTab(textAlignment: .left, location: 130)]
            p.headIndent = 130
            p.lineSpacing = 2; p.paragraphSpacing = 4
            for (k, what) in rows {
                out.append(NSAttributedString(string: k + "\t", attributes: [.font: Theme.mono(12), .foregroundColor: Theme.ink, .paragraphStyle: p]))
                out.append(NSAttributedString(string: what + "\n", attributes: [.font: Theme.sans(13), .foregroundColor: Theme.inkMuted, .paragraphStyle: p]))
            }
        }

        title("Scout")
        out.append(NSAttributedString(string: "A file explorer for your Mac that is easier and quicker to use than Finder: a folder tree on the left, the folder's files on the right, and a Home page to start from. Version \(appVersion).\n", attributes: body))

        heading("What it does")
        line("Shows where you are.", "The folder tree and the list always follow each other, so you never lose your place.")
        line("Gets you there fast.", "Paste any path to jump to it, hold Back to pick from where you have been, and search a folder and everything inside it as you type.")
        line("Handles files like you expect.", "Copy, cut and paste, drag onto folders that spring open, rename, duplicate, trash and put back, with ⌘Z for mistakes.")
        line("Works with your other apps.", "SnapNote, DeckDrop, Clearflow and Sutreum can show and pick files here instead of in Finder.")

        heading("Start here")
        line("1. Open a folder", "from a Home tile, the tree on the left, or by pasting a path with ⌘V.")
        line("2. Pick a view", "with the four buttons in the top bar: Icons, Details, Columns or List (⌘1 to ⌘4). Each folder remembers it.")
        line("3. Move files", "by dragging them onto a folder, or with ⌘C, ⌘X and ⌘V. Hold ⌥ while dragging to copy.")
        line("4. Star what you use", "with ⌘D so it shows under Favorites on Home, and press ⇧⌘H to get back to Home.")
        line("", "The rest of this guide covers each part in more detail. ⌘/ jumps to the shortcuts.")

        heading("Home")
        line("Quick access tiles", "open your main folders. Drop files on a tile to move them there. Right-click a tile to unpin it; right-click a folder under Recent or Favorites to pin it.")
        line("Recent", "lists files you used in the last week. Favorites lists what you starred with ⌘D.")
        line("Drives", "shows each disk with its free space, and your cloud drives.")
        line("", "Press ⇧⌘H to come back to Home from anywhere.")

        heading("Moving around")
        line("The tree and the list follow each other.", "Pick a folder in the tree and it opens on the right; open a folder on the right and the tree follows.")
        line("Paste a path to go there.", "Copy any path (from Terminal, a message, anywhere; ~ means your home folder) and press ⌘V in File Scout, or click the path bar, paste or type, and press Return. Esc or a click elsewhere puts the current folder back. A file opens its folder with the file selected.")
        line("Hold Back for history.", "Click Back to go back one folder. Press and hold it to see a stack of the folders you came through; slide down to pick one and let go to jump there. ⌥⌘[ opens the same stack for the keyboard (arrows, Return, Esc).")
        line("Look before you open.", "Rest the pointer on a folder in the list: its place in the tree is outlined and the path bar shows where a double-click would take you.")

        heading("Files")
        line("Copy, cut and paste", "work like Finder and Windows: ⌘C and ⌘V copy, ⌘X then ⌘V moves. Cut files stay dashed until they are pasted. ⌥⌘C copies just the path.")
        line("Drag onto folders.", "Drag files onto a folder in the list, the tree or a Home tile. Resting on a folder springs it open after a moment (a small ring fills), so you can go deeper before letting go. Hold ⌥ to copy instead of move. Across drives, files are copied.")
        line("New Folder", "is ⇧⌘N, the folder-plus button in the top bar, or right-click on empty space. Type its name and press Return.")
        line("Rename", "with F2 or right-click › Rename; Duplicate is ⇧⌘D; Show in Finder is ⌥⌘R. Right-click any file for the full list.")
        line("Move to Trash", "is ⌘⌫, and ⌘Z puts it back. The Trash is in the tree under Places: Put Back works for anything File Scout moved there, and Empty Trash asks before erasing anything. Seeing inside the Trash needs Full Disk Access (Help › Open Full Disk Access Settings).")
        line("Select several", "by dragging a rectangle from empty space or from the Date, Size or Kind columns (dragging on a name moves the files instead). Shift-click selects a range, Command-click adds one; hold either while dragging the rectangle to add to what is already selected. The status bar shows how many are selected and their total size.")
        line("Favorites:", "select files or folders and press ⌘D to star them for Home. ⌘D again unstars them.")
        line("Views:", "the four buttons in the top bar show a folder as Icons (⌘1, with photo and video previews; ⌘+ and ⌘− change the size), Details (⌘2), Columns (⌘3, each folder in its own column with a preview of what's selected) or List (⌘4). Each folder remembers its view, and folders full of photos open as large icons.")
        line("Search", "starts as you type in the search box (⌘F) and covers this folder and everything inside it. On Home it covers your whole home folder.")

        heading("Cloud drives")
        line("", "iCloud Drive and drives from apps like Google Drive, OneDrive, Dropbox and Box show up by themselves, under Cloud in the tree and on Home, once their Mac app is installed and signed in. No account or setup is needed in File Scout.")

        heading("Sounds and haptics")
        line("Turn them on or off", "with the settings button (two sliders) in the top bar, next to Copy path, or in the Mac menu bar at the top of the screen: View › Sounds and View › Haptics. Haptics start on and sounds start off.")
        line("Haptics", "need a Force Touch trackpad, with \u{201C}Force Click and haptic feedback\u{201D} on in System Settings › Trackpad. You feel them while your finger is on the trackpad: a light tick as the pointer moves onto each file or folder, holding Back, picking a folder from the history stack, dragging onto a folder, and dropping.")
        line("Sounds", "are short and quiet: a soft tap as the pointer moves onto a file or folder; in the tree a light click when you pick a folder, a rising chirp as one opens and a falling one as it closes, and a low knock for the Places, Cloud and Drives sections; a drop, a folder springing open, copy and paste, a jump back, and a low tone when something can't be done. They also follow System Settings › Sound › \u{201C}Play user interface sound effects\u{201D}.")

        heading("The status bar")
        line("", "The words at the bottom say what just happened or what the pointer is on: \u{201C}copied 3\u{201D}, \u{201C}moved report.pdf → Documents\u{201D}. The small bars show how fast recent folders opened.")

        shortcutsRange = NSRange(location: out.length, length: 9)
        heading("Shortcuts")
        keys([
            ("⇧⌘H", "Home"), ("⌥⇧⌘H", "Your home folder"),
            ("⌘[  ⌘]", "Back, forward"), ("⌥⌘[", "Back history stack"), ("⌘↑  ⌫", "Enclosing folder"),
            ("⌘↓  Return", "Open"), ("⌘L  ⇧⌘G", "Type or paste a path"), ("⌘F", "Search"),
            ("⌘1  ⌘2  ⌘3  ⌘4", "Icons, Details, Columns, List"), ("⌘+  ⌘−", "Bigger, smaller icons"),
            ("⌘C  ⌘X  ⌘V", "Copy, cut, paste files"), ("⌥⌘C", "Copy path"), ("⌥⌘V", "Move the copied files here"),
            ("⌘D", "Add to (or remove from) Favorites"), ("⌘A", "Select all"),
            ("⇧⌘N", "New folder"), ("F2", "Rename"), ("⇧⌘D", "Duplicate"), ("⌥⌘R", "Show in Finder"),
            ("⌘⌫", "Move to Trash"), ("⌘Z", "Put back what was just trashed"), ("⇧⌘⌫", "Empty Trash"),
            ("⇧⌘.", "Show hidden files (Shift, Command, full stop)"), ("⌘R", "Reload"), ("⌘/", "This guide, at Shortcuts"),
            ("⌥ while dragging", "Copy instead of move"),
        ])

        heading("About")
        line("File Scout \(appVersion).", "Free and open source under the MIT licence. Fonts: Hanken Grotesk, Newsreader and JetBrains Mono (SIL Open Font License).")
        line("Updates:", "File Scout looks for new versions on GitHub a few times a day. File Scout › Check for Updates… looks right now.")
        let repo = "https://github.com/Srivar-Burla/FileScout"
        out.append(NSAttributedString(string: "Source code: ", attributes: strong))
        var linkAttrs = body
        linkAttrs[.link] = URL(string: repo)!
        out.append(NSAttributedString(string: "github.com/Srivar-Burla/FileScout\n", attributes: linkAttrs))
        return out
    }
}

/// The top bar's settings button opens this: switches for sounds and haptics
/// (the same as View › Sounds and View › Haptics) and the way to the guide.
final class SettingsPanel: NSViewController {
    private let sounds = NSSwitch(), haptics = NSSwitch(), updates = NSSwitch(), others = NSSwitch(), viewer = NSSwitch()

    override func loadView() {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 450))
        func label(_ t: String, _ sub: String) -> NSStackView {
            let a = NSTextField(labelWithString: t); a.font = Theme.sans(13, medium: true); a.textColor = Theme.ink
            let b = NSTextField(wrappingLabelWithString: sub); b.font = Theme.sans(12); b.textColor = Theme.inkMuted
            b.preferredMaxLayoutWidth = 200
            let s = NSStackView(views: [a, b]); s.orientation = .vertical; s.alignment = .leading; s.spacing = 2
            return s
        }
        func row(_ l: NSStackView, _ sw: NSSwitch) -> NSStackView {
            let r = NSStackView(views: [l, NSView(), sw]); r.orientation = .horizontal; r.alignment = .top
            return r
        }
        sounds.target = self; sounds.action = #selector(flip(_:))
        haptics.target = self; haptics.action = #selector(flip(_:))
        updates.target = self; updates.action = #selector(flip(_:))
        others.target = self; others.action = #selector(flip(_:))
        viewer.target = self; viewer.action = #selector(flip(_:))
        let checkNow = NSButton(title: "", target: self, action: #selector(checkUpdates))
        checkNow.isBordered = false
        checkNow.attributedTitle = NSAttributedString(string: "Check for updates now", attributes: [
            .font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink,
            .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.line])
        let guide = NSButton(title: "", target: self, action: #selector(openGuide))
        guide.isBordered = false
        guide.attributedTitle = NSAttributedString(string: "How to use File Scout  ⌘?", attributes: [
            .font: Theme.sans(13, medium: true), .foregroundColor: Theme.ink,
            .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.line])
        let stack = NSStackView(views: [
            row(label("Sounds", "Short, quiet sounds for drops, copy and paste. Also follows your Mac's sound effects setting."), sounds),
            row(label("Haptics", "Felt on a Force Touch trackpad while holding Back or dragging files."), haptics),
            row(label("Updates", "Look for a new version on GitHub a few times a day. Version \(appVersion)."), updates),
            row(label("Use for my other apps", "SnapNote, DeckDrop, Clearflow and Sutreum show and pick files here instead of in Finder."), others),
            row(label("Default for folders", "Folders opened by other apps, and their Show in Finder, come here. Off puts Finder back."), viewer),
            checkNow,
            guide,
        ])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = Theme.Space.s4
        stack.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: Theme.Space.s4),
            stack.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -Theme.Space.s4),
            stack.topAnchor.constraint(equalTo: v.topAnchor, constant: Theme.Space.s4),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: v.bottomAnchor, constant: -Theme.Space.s4),
            stack.arrangedSubviews[0].widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.arrangedSubviews[1].widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.arrangedSubviews[2].widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.arrangedSubviews[3].widthAnchor.constraint(equalTo: stack.widthAnchor),
            stack.arrangedSubviews[4].widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        view = v
        sync()
    }

    func sync() {
        guard isViewLoaded else { return }
        sounds.state = Feedback.shared.soundsOn ? .on : .off
        haptics.state = Feedback.shared.hapticsOn ? .on : .off
        updates.state = Updater.auto ? .on : .off
        others.state = OtherApps.on ? .on : .off
        viewer.state = DefaultViewer.isOn ? .on : .off
    }

    @objc private func flip(_ sender: NSSwitch) {
        if sender === others { OtherApps.on = sender.state == .on; return }
        if sender === viewer { DefaultViewer.set(sender.state == .on); sync(); return }
        if sender === updates {
            Updater.auto = sender.state == .on
            if Updater.auto { Updater.checkIfStale() }
            return
        }
        if sender === sounds {
            Feedback.shared.soundsOn = sender.state == .on
            if Feedback.shared.soundsOn { Feedback.shared.preview() }
        } else {
            Feedback.shared.hapticsOn = sender.state == .on
            if Feedback.shared.hapticsOn { Feedback.shared.play(.spring) }
        }
    }
    @objc private func openGuide() { HelpWindow.shared.show() }
    @objc private func checkUpdates() {
        view.window?.performClose(nil)
        if let r = Updater.available { UpdateWindow.open(r) } else { Updater.check(manual: true) }
    }
}
