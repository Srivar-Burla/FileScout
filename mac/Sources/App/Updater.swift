import AppKit

// MARK: - Updates (GitHub Releases)
//
// File Scout asks GitHub for the newest release of the FileScout repository. When its tag (v0.9)
// is newer than this copy, File Scout says so: a note in the corner of the screen, a card on the
// Home page and an "Update to …" item in the File Scout menu. "Update now" downloads that release's
// source, and a small script waits for File Scout to quit, copies the current files into
// "File Scout backups.noindex" next to this folder, swaps in the release's mac/ files, runs
// "Set up File Scout.command" without prompts (it signs with the same File Scout certificate, so
// folder access and Full Disk Access stay) and opens the new File Scout. If the build fails, the
// previous files and app are put back. update.log in this folder records each step.
// Publishing a release: RELEASING.md.

struct Release {
    var version = "", tag = "", notes = "", pageURL = "", zipURL = ""
}

extension Notification.Name {
    static let updateChanged = Notification.Name("FileScoutUpdateChanged")
}

enum Updater {
    static let repo = "Srivar-Burla/FileScout"
    static let autoKey = "checkForUpdates"
    static var available: Release? = nil { didSet { NotificationCenter.default.post(name: .updateChanged, object: nil) } }
    static var folder: URL { Bundle.main.bundleURL.deletingLastPathComponent() }
    static var checking = false
    static var timer: Timer? = nil
    static var lastChecked: Date? = nil
    static var notifiedVersion = "", notifiedAt = Date.distantPast

    static var auto: Bool {
        get { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoKey); schedule() }
    }

    static var pendingFile: URL { folder.appendingPathComponent("update-pending.txt") }
    static var logFile: URL { folder.appendingPathComponent("update.log") }
    static var canSelfUpdate: Bool {
        FileManager.default.isWritableFile(atPath: folder.path) &&
        FileManager.default.fileExists(atPath: folder.appendingPathComponent("Set up File Scout.command").path)
    }

    static func log(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let text = f.string(from: Date()) + "  File Scout \(appVersion): " + line + "\n"
        if let h = try? FileHandle(forWritingTo: logFile) {
            h.seekToEndOfFile(); h.write(text.data(using: .utf8)!); h.closeFile()
        } else {
            try? text.write(to: logFile, atomically: true, encoding: .utf8)
        }
    }

    /// At launch: report how the last update went, then check shortly after and every 6 hours.
    static func start() {
        reportLastUpdate()
        schedule()
        if auto { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { check(manual: false) } }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            checkIfStale()
        }
    }

    static func schedule() {
        timer?.invalidate(); timer = nil
        guard auto else { return }
        let t = Timer(timeInterval: 6 * 60 * 60, repeats: true) { _ in check(manual: false) }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Coming back to File Scout: check again if the last check is over an hour old.
    static func checkIfStale() {
        guard auto else { return }
        if Date().timeIntervalSince(lastChecked ?? .distantPast) > 3600 { check(manual: false) }
    }

    static func clean(_ tag: String) -> String {
        var t = tag.trimmingCharacters(in: .whitespaces)
        if t.lowercased().hasPrefix("v") { t.removeFirst() }
        if let i = t.firstIndex(where: { $0 == "-" || $0 == "+" || $0 == " " }) { t = String(t[..<i]) }
        return t
    }

    static func compare(_ a: String, _ b: String) -> Int {
        let x = clean(a).split(separator: ".").map { Int($0) ?? 0 }
        let y = clean(b).split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q ? -1 : 1 }
        }
        return 0
    }

    static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.setValue("FileScout-Updater", forHTTPHeaderField: "User-Agent")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return r
    }

    /// manual = the person chose "Check for Updates…", so always say what happened.
    static func check(manual: Bool) {
        if checking { return }
        checking = true
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
        URLSession.shared.dataTask(with: request(url)) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            var rel: Release? = nil
            if let d = data, code == 200, let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                var r = Release()
                r.tag = j["tag_name"] as? String ?? ""
                r.version = clean(r.tag)
                r.notes = j["body"] as? String ?? ""
                r.pageURL = j["html_url"] as? String ?? ""
                r.zipURL = j["zipball_url"] as? String ?? ""
                if !r.version.isEmpty && !r.zipURL.isEmpty { rel = r }
            }
            // 404: the repository has no published release yet, so there is nothing newer.
            let none = rel == nil && code == 404
            if rel == nil && !none { log("check failed: " + (err?.localizedDescription ?? "HTTP \(code)")) }
            DispatchQueue.main.async {
                checking = false
                if rel == nil && !none {
                    if manual { Toast.show("Could not check for updates", "GitHub didn't answer. Check your internet connection and try again.", error: true) }
                    return
                }
                lastChecked = Date()
                let newer = rel.map { compare($0.version, appVersion) > 0 } ?? false
                available = newer ? rel : nil
                if let r = rel, newer {
                    if manual { UpdateWindow.open(r) }
                    else if r.version != notifiedVersion || Date().timeIntervalSince(notifiedAt) > 20 * 3600 {
                        notifiedVersion = r.version; notifiedAt = Date()
                        Toast.show("File Scout \(r.version) is ready", "Click here to see what's new and update. It takes about a minute.", seconds: 20) {
                            if let a = Updater.available { UpdateWindow.open(a) }
                        }
                    }
                } else if manual {
                    Toast.show("File Scout is up to date", "You have the newest version, \(appVersion).")
                }
            }
        }.resume()
    }

    /// After a restart, say whether the update went in.
    static func reportLastUpdate() {
        guard let want = try? String(contentsOf: pendingFile, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: pendingFile)
        let w = want.trimmingCharacters(in: .whitespacesAndNewlines)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if compare(appVersion, w) >= 0 {
                Toast.show("Updated to File Scout \(appVersion)", "Your favorites, views and settings are unchanged.")
            } else {
                log("the update to \(w) did not finish; \(appVersion) is still installed")
                Toast.show("The update didn't finish", "File Scout \(appVersion) is still installed. update.log in the File Scout folder says why.", seconds: 12, error: true)
            }
        }
    }

    static func run(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Download and unpack the release, then start the script that waits for File Scout to quit and
    /// installs it. progress and done run on the main thread; done(nil) = File Scout is about to quit.
    static func install(_ r: Release, progress: @escaping (String) -> Void, done: @escaping (String?) -> Void) {
        let dir = folder
        guard canSelfUpdate else {
            done("File Scout can only update itself when it runs from its own folder (the one with \"Set up File Scout.command\"). Update by hand this time.")
            return
        }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = f.string(from: Date())
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("FileScout-update-\(r.version)-\(stamp)")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        progress("Downloading File Scout \(r.version) …")
        URLSession.shared.downloadTask(with: request(URL(string: r.zipURL)!)) { tmp, resp, err in
            func fail(_ why: String) {
                log("install failed: " + why)
                DispatchQueue.main.async { done("The download didn't work (\(why)). Nothing was changed. Try again later.") }
            }
            guard let tmp = tmp, (resp as? HTTPURLResponse)?.statusCode == 200 else {
                fail(err?.localizedDescription ?? "HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)"); return
            }
            let zip = work.appendingPathComponent("source.zip")
            do { try FileManager.default.moveItem(at: tmp, to: zip) } catch { fail("could not save it"); return }
            DispatchQueue.main.async { progress("Unpacking …") }
            let src = work.appendingPathComponent("src")
            guard run("/usr/bin/ditto", ["-x", "-k", zip.path, src.path]) == 0 else { fail("could not unzip it"); return }
            let tops = (try? FileManager.default.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? []
            guard let mac = tops.map({ $0.appendingPathComponent("mac") }).first(where: {
                FileManager.default.fileExists(atPath: $0.appendingPathComponent("Set up File Scout.command").path) &&
                FileManager.default.fileExists(atPath: $0.appendingPathComponent("Sources").path)
            }) else { fail("it has no mac/Sources"); return }

            // Backups go in "File Scout backups.noindex" beside this folder, so Spotlight and Launch
            // Services never offer an old copy.
            let bak = dir.deletingLastPathComponent()
                .appendingPathComponent("File Scout backups.noindex")
                .appendingPathComponent("\(appVersion) before \(r.version) \(stamp)")
            let script = work.appendingPathComponent("update.sh")
            let text = scriptText(dir: dir.path, new: mac.path, bak: bak.path, pid: ProcessInfo.processInfo.processIdentifier)
            do {
                try text.write(to: script, atomically: true, encoding: .utf8)
                try r.version.write(to: pendingFile, atomically: true, encoding: .utf8)
            } catch { fail("could not write the installer"); return }
            log("downloaded \(r.tag) to \(work.path)")

            DispatchQueue.main.async {
                // Start the installer detached, so it keeps running after File Scout quits.
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/bash")
                p.arguments = ["-c", "nohup /bin/bash \"$0\" >/dev/null 2>&1 &", script.path]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch {
                    try? FileManager.default.removeItem(at: pendingFile)
                    done("File Scout couldn't start the installer. Nothing was changed.")
                    return
                }
                log("installer started; quitting")
                progress("Building the new version. File Scout opens again in about a minute …")
                done(nil)
            }
        }.resume()
    }

    static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func scriptText(dir: String, new: String, bak: String, pid: Int32) -> String {
        return """
#!/bin/bash
# File Scout updater: waits for File Scout to quit, swaps the files, rebuilds, reopens.
DIR=\(q(dir))
NEW=\(q(new))
BAK=\(q(bak))
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
exec >>"$DIR/update.log" 2>&1
say() { echo "$(date '+%Y-%m-%d %H:%M:%S')  installer: $1"; }
say "waiting for File Scout to quit"
n=0
while kill -0 \(pid) 2>/dev/null; do
  n=$((n+1)); [ $n -ge 60 ] && kill -9 \(pid) 2>/dev/null
  sleep 0.5
done
# Everything the release brings, plus what setup builds.
ITEMS=()
for f in "$NEW"/*; do ITEMS+=("$(basename "$f")"); done
ITEMS+=("File Scout.app" "filescout-bench")
say "keeping a copy of the current version in $BAK"
mkdir -p "$BAK"
for f in "${ITEMS[@]}"; do [ -e "$DIR/$f" ] && cp -Rp "$DIR/$f" "$BAK/"; done
[ -d "$BAK/File Scout.app" ] && "$LSREG" -u "$BAK/File Scout.app" 2>/dev/null
restore() {
  say "the update failed, putting the previous version back"
  for f in "${ITEMS[@]}"; do
    if [ -e "$BAK/$f" ]; then rm -rf "$DIR/$f"; cp -Rp "$BAK/$f" "$DIR/"; fi
  done
  open "$DIR/File Scout.app"
  exit 1
}
say "copying the new files"
for f in "$NEW"/*; do
  name="$(basename "$f")"
  rm -rf "$DIR/$name"; cp -Rp "$f" "$DIR/" || restore
done
chmod +x "$DIR/Set up File Scout.command" "$DIR/Make File Scout signing certificate.command" 2>/dev/null
say "building"
FILESCOUT_UNATTENDED=1 FILESCOUT_NO_OPEN=1 /bin/bash "$DIR/Set up File Scout.command" </dev/null || restore
[ -x "$DIR/File Scout.app/Contents/MacOS/FileScout" ] || restore
say "done, opening the new version"
open "$DIR/File Scout.app"
exit 0

"""
    }
}

// MARK: - Toast: a small note in the corner of the screen

final class Toast: NSObject {
    private static var current: NSPanel?
    private static var action: (() -> Void)?

    static func show(_ title: String, _ body: String, seconds: Double = 6, error: Bool = false, onClick: (() -> Void)? = nil) {
        current?.orderOut(nil)
        let w: CGFloat = 340
        let view = ToastView(title: title, body: body, error: error)
        let h = view.height(for: w)
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let panel = NSPanel(contentRect: NSRect(x: area.maxX - w - 20, y: area.minY + 20, width: w, height: h),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        view.frame = NSRect(x: 0, y: 0, width: w, height: h)
        view.onClick = {
            hide()
            onClick?()
        }
        panel.contentView = view
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { c in c.duration = 0.24; panel.animator().alphaValue = 1 }
        current = panel
        let shown = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if current === shown { hide() } }
    }

    static func hide() {
        guard let p = current else { return }
        current = nil
        NSAnimationContext.runAnimationGroup({ c in c.duration = 0.16; p.animator().alphaValue = 0 }) { p.orderOut(nil) }
    }
}

private final class ToastView: NSView {
    let title: String, body: String, error: Bool
    var onClick: (() -> Void)?
    override var isFlipped: Bool { true }
    init(title: String, body: String, error: Bool) {
        self.title = title; self.body = body; self.error = error
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    private var bodyAttrs: [NSAttributedString.Key: Any] { [.font: Theme.sans(13), .foregroundColor: Theme.inkMuted] }
    func height(for w: CGFloat) -> CGFloat {
        let r = (body as NSString).boundingRect(with: NSSize(width: w - 32, height: 400), options: [.usesLineFragmentOrigin], attributes: bodyAttrs)
        return ceil(r.height) + 12 + 20 + 14
    }
    override func draw(_ dirtyRect: NSRect) {
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: Theme.Radius.lg, yRadius: Theme.Radius.lg)
        Theme.surface.setFill(); card.fill()
        Theme.line.setStroke(); card.lineWidth = 1; card.stroke()
        (title as NSString).draw(at: NSPoint(x: 16, y: 12), withAttributes: [.font: Theme.sans(13, medium: true), .foregroundColor: error ? Theme.danger : Theme.ink])
        (body as NSString).draw(with: NSRect(x: 16, y: 32, width: bounds.width - 32, height: bounds.height - 40),
                                options: [.usesLineFragmentOrigin], attributes: bodyAttrs)
    }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

// MARK: - Buttons for the update window (Linework primary, secondary and ghost)

final class PillButton: NSButton {
    enum Kind { case primary, secondary, ghost }
    let kind: Kind
    private var hovering = false { didSet { needsDisplay = true } }
    var onPress: (() -> Void)?

    init(_ title: String, _ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .none
        target = self; action = #selector(press)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func press() { onPress?() }
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    var preferredWidth: CGFloat {
        ceil((title as NSString).size(withAttributes: [.font: Theme.sans(13, medium: true)]).width) + 28
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.userInfo?["lw"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: ["lw": true]))
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: Theme.Radius.sm, yRadius: Theme.Radius.sm)
        var ink = Theme.ink
        switch kind {
        case .primary:
            Theme.ink.withAlphaComponent(isEnabled ? (isHighlighted ? 0.8 : 1) : 0.35).setFill(); path.fill()
            ink = Theme.bg
        case .secondary:
            (isHighlighted ? Theme.sunken : (hovering && isEnabled ? Theme.hover : Theme.surface)).setFill(); path.fill()
            Theme.line.setStroke(); path.lineWidth = 1; path.stroke()
            ink = isEnabled ? Theme.ink : Theme.inkFaint
        case .ghost:
            if hovering && isEnabled { Theme.hover.setFill(); path.fill() }
            ink = isEnabled ? (hovering ? Theme.ink : Theme.inkMuted) : Theme.inkFaint
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Theme.sans(13, medium: true), .foregroundColor: ink]
        let s = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2), withAttributes: attrs)
    }
}

// MARK: - The update window: what's new, then Update now / Later

final class UpdateWindow: NSObject, NSWindowDelegate {
    private static var current: UpdateWindow? = nil
    private let window: NSPanel
    private let release: Release
    private let status = NSTextField(wrappingLabelWithString: "")
    private let update = PillButton("Update now", .primary)
    private let later = PillButton("Later", .secondary)
    private let page = PillButton("Release page", .ghost)
    private var busy = false

    static func open(_ r: Release) {
        if let c = current, c.release.version == r.version { c.window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        current?.window.close()
        let w = UpdateWindow(r)
        current = w
        w.window.center()
        w.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(_ r: Release) {
        release = r
        let W: CGFloat = 480, H: CGFloat = 400
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "Update File Scout"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = Theme.surface
        window.delegate = self

        let root = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        func label(_ s: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
            let t = NSTextField(labelWithString: s); t.font = font; t.textColor = color; return t
        }
        let title = label("File Scout \(r.version) is ready", Theme.sans(17, medium: true), Theme.ink)
        let sub = label("You have \(appVersion). Updating takes about a minute, then File Scout opens again.", Theme.sans(13), Theme.inkMuted)
        let what = label("WHAT'S NEW", Theme.mono(11), Theme.inkFaint)

        let notes = NSTextView()
        notes.isEditable = false
        notes.isSelectable = true
        notes.drawsBackground = false
        notes.textContainerInset = NSSize(width: 12, height: 10)
        let body = r.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        notes.textStorage?.setAttributedString(NSAttributedString(string: body.isEmpty ? "No notes for this release." : body,
            attributes: [.font: Theme.sans(13), .foregroundColor: Theme.ink]))
        let scroll = NSScrollView()
        scroll.documentView = notes
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.sunken
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = Theme.Radius.md
        notes.autoresizingMask = [.width]
        notes.isVerticallyResizable = true
        notes.textContainer?.widthTracksTextView = true

        status.font = Theme.sans(13)
        status.textColor = Theme.inkMuted
        status.stringValue = Updater.canSelfUpdate
            ? "File Scout keeps its signature, so folder access and Full Disk Access stay. Your favorites and views stay as they are."
            : "File Scout can only update itself when it runs from its own folder. Update by hand this time."
        if !Updater.canSelfUpdate { status.textColor = Theme.danger; update.isEnabled = false }

        let pad: CGFloat = 24
        // AppKit's y grows upwards here: lay out from the top.
        title.frame = NSRect(x: pad, y: H - 30 - 26, width: W - pad * 2, height: 24)
        sub.frame = NSRect(x: pad, y: title.frame.minY - 22, width: W - pad * 2, height: 20)
        what.frame = NSRect(x: pad, y: sub.frame.minY - 34, width: 200, height: 16)
        scroll.frame = NSRect(x: pad, y: what.frame.minY - 8 - 150, width: W - pad * 2, height: 150)
        notes.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: 150)
        notes.minSize = NSSize(width: 0, height: 150)
        notes.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        status.frame = NSRect(x: pad, y: scroll.frame.minY - 12 - 40, width: W - pad * 2, height: 40)
        let by: CGFloat = pad
        update.frame = NSRect(x: W - pad - update.preferredWidth, y: by, width: update.preferredWidth, height: 32)
        later.frame = NSRect(x: update.frame.minX - 8 - later.preferredWidth, y: by, width: later.preferredWidth, height: 32)
        page.frame = NSRect(x: pad - 12, y: by, width: page.preferredWidth, height: 32)
        for v in [title, sub, what, scroll, status, update, later, page] as [NSView] { root.addSubview(v) }
        window.contentView = root

        update.onPress = { [weak self] in self?.start() }
        later.onPress = { [weak self] in self?.window.close() }
        page.onPress = { if let u = URL(string: r.pageURL) { NSWorkspace.shared.open(u) } }
        window.defaultButtonCell = nil
    }

    private func start() {
        guard !busy else { return }
        busy = true
        update.isEnabled = false; later.isEnabled = false
        status.textColor = Theme.inkMuted
        Updater.install(release, progress: { [weak self] p in self?.status.stringValue = p }, done: { [weak self] err in
            guard let self = self else { return }
            if err == nil {
                // The installer waits for this process to end.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { NSApp.terminate(nil) }
                return
            }
            self.busy = false
            self.status.stringValue = err!
            self.status.textColor = Theme.danger
            self.update.title = "Try again"
            self.update.isEnabled = true; self.later.isEnabled = true
            self.update.needsDisplay = true
        })
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !busy }
    func windowWillClose(_ n: Notification) { if UpdateWindow.current === self { UpdateWindow.current = nil } }
}
