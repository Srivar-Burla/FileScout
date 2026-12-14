import AppKit
import UniformTypeIdentifiers

/// Icons by type, cached. Rows ask for an icon only when they are drawn, so a 100,000
/// item folder costs one lookup per file type on screen, not one per file.
enum Icons {
    private static var byExt: [String: NSImage] = [:]
    private static var byPath: [String: NSImage] = [:]
    static let folder: NSImage = { let i = NSWorkspace.shared.icon(for: .folder); i.size = NSSize(width: 16, height: 16); return i }()
    static let link: NSImage = { let i = NSWorkspace.shared.icon(for: .symbolicLink); i.size = NSSize(width: 16, height: 16); return i }()
    static let file: NSImage = { let i = NSWorkspace.shared.icon(for: .data); i.size = NSSize(width: 16, height: 16); return i }()

    static func icon(for e: Entry, in folder: String) -> NSImage {
        switch e.kind {
        case .link: return link
        case .folder:
            let ext = e.fileExtension
            // Bundles (apps, packages) have their own icons.
            if ext == "app" || ext == "bundle" || ext == "pkg" || ext == "photoslibrary" {
                let p = (folder as NSString).appendingPathComponent(e.name)
                if let i = byPath[p] { return i }
                let i = NSWorkspace.shared.icon(forFile: p); i.size = NSSize(width: 16, height: 16)
                byPath[p] = i
                return i
            }
            return Icons.folder
        default:
            let ext = e.fileExtension
            if ext.isEmpty { return file }
            if let i = byExt[ext] { return i }
            let t = UTType(filenameExtension: ext) ?? .data
            let i = NSWorkspace.shared.icon(for: t); i.size = NSSize(width: 16, height: 16)
            byExt[ext] = i
            return i
        }
    }

    static func kindName(for e: Entry) -> String {
        switch e.kind {
        case .folder: return e.fileExtension == "app" ? "Application" : "Folder"
        case .link: return "Alias"
        case .other: return "Item"
        case .file:
            let ext = e.fileExtension
            if ext.isEmpty { return "Document" }
            if let k = kindCache[ext] { return k }
            let k = UTType(filenameExtension: ext)?.localizedDescription ?? ext.uppercased() + " file"
            kindCache[ext] = k
            return k
        }
    }
    private static var kindCache: [String: String] = [:]
}
