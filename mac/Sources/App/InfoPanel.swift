import AppKit
import UniformTypeIdentifiers

/// Get Info: a small Linework panel per item. Name, kind, size (a folder's size is
/// added up off the main thread, live), where, dates, permissions. Like Finder's
/// Get Info and Explorer's Properties, without changing anything.
final class InfoPanel: NSPanel {
    private static var panels: [String: InfoPanel] = [:]
    private let path: String
    private var values: [String: NSTextField] = [:]
    private var cancelled = false

    static func show(_ p: String) {
        if let w = panels[p] { w.makeKeyAndOrderFront(nil); return }
        let w = InfoPanel(p)
        panels[p] = w
        _ = w.cascadeTopLeft(from: NSPoint(x: 120 + CGFloat(panels.count) * 24, y: (NSScreen.main?.visibleFrame.maxY ?? 800) - 80 - CGFloat(panels.count) * 24))
        w.makeKeyAndOrderFront(nil)
    }

    private init(_ p: String) {
        path = p
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 360),
                   styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        title = "\((p as NSString).lastPathComponent) Info"
        isReleasedWhenClosed = false
        backgroundColor = Theme.bg
        hidesOnDeactivate = false
        build()
        fill()
    }

    override func close() {
        cancelled = true
        InfoPanel.panels[path] = nil
        super.close()
    }

    private func label(_ s: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
        let f = NSTextField(wrappingLabelWithString: s)
        f.font = font; f.textColor = color
        f.isSelectable = true
        f.translatesAutoresizingMaskIntoConstraints = false
        return f
    }

    private func build() {
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: path))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let name = label(FileManager.default.displayName(atPath: path), Theme.sans(15, medium: true), Theme.ink)
        let head = NSStackView(views: [icon, name])
        head.spacing = 12
        let rows = NSStackView()
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 8
        for k in ["Kind", "Size", "Where", "Created", "Modified", "Last opened", "Permissions"] {
            let key = label(k, Theme.sans(12), Theme.inkMuted)
            key.alignment = .right
            key.widthAnchor.constraint(equalToConstant: 84).isActive = true
            let v = label("…", k == "Where" ? Theme.mono(11) : Theme.sans(12), Theme.ink)
            v.preferredMaxLayoutWidth = 220
            values[k] = v
            let row = NSStackView(views: [key, v])
            row.alignment = .firstBaseline
            row.spacing = 12
            rows.addArrangedSubview(row)
        }
        let stack = NSStackView(views: [head, rows])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: 360),
        ])
        contentView = content
    }

    private static let dates: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short; return f
    }()

    private func set(_ k: String, _ v: String) { values[k]?.stringValue = v }

    private func fill() {
        let url = URL(fileURLWithPath: path)
        let keys: Set<URLResourceKey> = [.localizedTypeDescriptionKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                                         .creationDateKey, .contentModificationDateKey, .isDirectoryKey,
                                         .isPackageKey, .isVolumeKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        let r = try? url.resourceValues(forKeys: keys)
        set("Kind", r?.localizedTypeDescription ?? "—")
        set("Where", (path as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
        set("Created", r?.creationDate.map { InfoPanel.dates.string(from: $0) } ?? "—")
        set("Modified", r?.contentModificationDate.map { InfoPanel.dates.string(from: $0) } ?? "—")
        let opened = NSMetadataItem(url: url)?.value(forAttribute: kMDItemLastUsedDate as String) as? Date
        set("Last opened", opened.map { InfoPanel.dates.string(from: $0) } ?? "—")
        if let a = try? FileManager.default.attributesOfItem(atPath: path), let perm = a[.posixPermissions] as? Int {
            let w = FileManager.default.isWritableFile(atPath: path)
            set("Permissions", (w ? "You can read and write" : "Read only") + String(format: " · %o", perm))
        } else { set("Permissions", "—") }

        let fmt = ByteCountFormatter()
        if r?.isVolume == true, let total = r?.volumeTotalCapacity, let free = r?.volumeAvailableCapacity {
            set("Size", "\(fmt.string(fromByteCount: Int64(total - free))) used of \(fmt.string(fromByteCount: Int64(total))) · \(fmt.string(fromByteCount: Int64(free))) free")
        } else if r?.isDirectory == true {
            set("Size", "Adding up…")
            let p = path
            DispatchQueue.global(qos: .utility).async { [weak self] in
                var bytes: Int64 = 0, count = 0
                var last = Date()
                let e = FileManager.default.enumerator(at: URL(fileURLWithPath: p), includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey], options: [], errorHandler: { _, _ in true })
                while let u = e?.nextObject() as? URL {
                    if self?.cancelled ?? true { return }
                    let v = try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
                    bytes += Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
                    count += 1
                    if Date().timeIntervalSince(last) > 0.25 {
                        last = Date()
                        let s = "\(fmt.string(fromByteCount: bytes)) · \(count) items so far…"
                        DispatchQueue.main.async { self?.set("Size", s) }
                    }
                }
                let s = "\(fmt.string(fromByteCount: bytes)) on disk · \(count) items"
                DispatchQueue.main.async { self?.set("Size", s) }
            }
        } else {
            let n = Int64(r?.fileSize ?? 0)
            set("Size", "\(fmt.string(fromByteCount: n)) (\(NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal)) bytes)")
        }
    }
}
