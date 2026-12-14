import AppKit
import UniformTypeIdentifiers

/// Row icons. Line icons are drawn once and shared; bundle icons are cached per path
/// and fetched only when their row is drawn.
enum Icons {
    private static var byPath: [String: NSImage] = [:]
    // Linework line icons (template images, tinted by the row). Apps and other
    // bundles keep their own icon, since that is how people recognise them.
    static let folder = LineIcon.folder.image
    static let link = LineIcon.link.image
    static let file = LineIcon.file.image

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
            return file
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
