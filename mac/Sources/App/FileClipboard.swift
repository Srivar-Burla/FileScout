import AppKit

/// Copy, cut and paste of files through the system pasteboard, so it works both ways
/// with Finder. Cut works like Windows Explorer: the items are marked, and the next
/// paste moves them instead of copying. Nothing is ever overwritten: a name that is
/// taken gets " copy", " copy 2", like Finder.
enum FileClipboard {
    /// Set when File Scout cut items; cleared once they are pasted or the pasteboard changes.
    private(set) static var cutPaths: Set<String> = []
    private static var cutChangeCount = -1

    static var hasPendingCut: Bool {
        if NSPasteboard.general.changeCount != cutChangeCount { cutPaths = [] }
        return !cutPaths.isEmpty
    }

    /// Puts the files on the pasteboard as file URLs, plus their paths as text.
    static func copy(_ paths: [String], cut: Bool = false) {
        guard !paths.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        pb.addTypes([.string], owner: nil)
        pb.setString(paths.joined(separator: "\n"), forType: .string)
        cutPaths = cut ? Set(paths) : []
        cutChangeCount = pb.changeCount
    }

    /// Only the paths, as text (Option-Command-C).
    static func copyPaths(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(paths.joined(separator: "\n"), forType: .string)
        cutPaths = []
    }

    /// File URLs on the pasteboard (from File Scout or Finder).
    static func fileURLs() -> [URL] {
        let opts: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: opts) as? [URL]) ?? []
    }

    /// Text on the pasteboard that reads as a path, if any.
    static func pastedPath() -> String? {
        guard let s = NSPasteboard.general.string(forType: .string), looksLikePath(s) else { return nil }
        return normalizePath(s)
    }

    struct Result { var done: [String] = []; var failed: [(String, String)] = [] }

    /// Copies (or moves, after a cut or with `move`) the pasteboard's files into
    /// `folder`, off the main thread. `done` gets the new paths on the main thread.
    static func paste(into folder: String, move forceMove: Bool = false, done: @escaping (Result, Bool) -> Void) {
        let urls = fileURLs()
        guard !urls.isEmpty else { done(Result(), false); return }
        let move = forceMove || (hasPendingCut && urls.allSatisfy { cutPaths.contains($0.path) })
        transfer(urls, into: folder, move: move) { r in
            if move { cutPaths = []; NSPasteboard.general.clearContents() }
            done(r, move)
        }
    }

    /// Copies or moves `urls` into `folder` off the main thread (paste and drop
    /// share it). `done` gets the new paths on the main thread.
    static func transfer(_ urls: [URL], into folder: String, move: Bool, done: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var r = Result()
            let fm = FileManager.default
            for src in urls {
                let srcPath = src.standardizedFileURL.path
                let parent = (srcPath as NSString).deletingLastPathComponent
                if move && parent == folder { r.done.append(srcPath); continue }     // already here
                if folder == srcPath || folder.hasPrefix(srcPath + "/") {
                    r.failed.append((src.lastPathComponent, "can't go inside itself")); continue
                }
                let dest = freeName(for: src.lastPathComponent, in: folder, copy: !move || parent == folder)
                do {
                    if move { try fm.moveItem(atPath: srcPath, toPath: dest) } else { try fm.copyItem(atPath: srcPath, toPath: dest) }
                    r.done.append(dest)
                } catch {
                    r.failed.append((src.lastPathComponent, (error as NSError).localizedDescription))
                }
            }
            DispatchQueue.main.async { done(r) }
        }
    }

    /// Whether two paths are on the same volume (a drop there moves, elsewhere copies).
    static func sameVolume(_ a: String, _ b: String) -> Bool {
        func vol(_ p: String) -> NSObject? {
            (try? URL(fileURLWithPath: p).resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        }
        guard let x = vol(a), let y = vol(b) else { return false }
        return x.isEqual(y)
    }

    /// "name.ext" if free, else "name copy.ext", "name copy 2.ext", ...
    static func freeName(for name: String, in folder: String, copy: Bool) -> String {
        let fm = FileManager.default
        let first = (folder as NSString).appendingPathComponent(name)
        if !fm.fileExists(atPath: first) { return first }
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        let word = copy ? " copy" : ""
        var n = copy ? 1 : 2
        while true {
            let candidate = stem + word + (n == 1 ? "" : " \(n)") + (ext.isEmpty ? "" : "." + ext)
            let full = (folder as NSString).appendingPathComponent(candidate)
            if !fm.fileExists(atPath: full) { return full }
            n += 1
        }
    }
}
