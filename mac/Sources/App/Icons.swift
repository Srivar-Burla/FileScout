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
                let i = NSWorkspace.shared.icon(forFile: p).copy() as! NSImage; i.size = NSSize(width: 16, height: 16)
                byPath[p] = i
                return i
            }
            return Icons.folder
        case .file:
            return TypeIcon.image(FileType.of(e), ext: e.fileExtension, size: 16)
        case .other:
            return file
        }
    }

    /// Whether the row should tint the icon (line icons are templates; type icons
    /// carry their own colour).
    static func isTemplate(_ e: Entry) -> Bool { e.kind != .file && !isBundle(e) }

    static func isBundle(_ e: Entry) -> Bool {
        e.kind == .folder && ["app", "bundle", "pkg", "photoslibrary"].contains(e.fileExtension)
    }

    /// The icon for the bigger views: a drawn folder, the app's own icon, or the
    /// type icon at that size. Thumbnails are layered on top by the caller.
    static func large(for e: Entry, path: String, size: CGFloat) -> NSImage {
        if isBundle(e) {
            let k = "\(path)|\(Int(size))"
            if let i = bySize[k] { return i }
            let i = NSWorkspace.shared.icon(forFile: path).copy() as! NSImage
            i.size = NSSize(width: size, height: size)
            bySize[k] = i
            return i
        }
        switch e.kind {
        case .folder: return TypeIcon.folder(size: size)
        case .link:
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { return TypeIcon.folder(size: size) }
            let target = (path as NSString).resolvingSymlinksInPath
            return TypeIcon.image(FileType.of(ext: (target as NSString).pathExtension.lowercased(), name: e.name), ext: (target as NSString).pathExtension, size: size)
        default: return TypeIcon.image(FileType.of(e), ext: e.fileExtension, size: size)
        }
    }
    private static var bySize: [String: NSImage] = [:]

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
