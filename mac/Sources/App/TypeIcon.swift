import AppKit
import UniformTypeIdentifiers
import QuickLookThumbnailing

/// What a file is, at a glance: each kind gets its own Linework glyph inside the
/// page outline, and its own colour, so a photo, a song, a PDF and a spreadsheet
/// look different before anyone reads the extension.
enum FileType: String, CaseIterable {
    case image, video, audio, pdf, doc, text, sheet, slides, code, data, archive,
         diskImage, font, design, ebook, script, key, web, generic

    /// The accent: one muted colour per kind, readable on white and on near-black.
    var color: NSColor {
        func c(_ light: UInt32, _ dark: UInt32) -> NSColor {
            NSColor(name: nil) { a in
                let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                               blue: CGFloat(v & 0xff) / 255, alpha: 1)
            }
        }
        switch self {
        case .image: return c(0x12908a, 0x3cc4bc)
        case .video: return c(0x7356db, 0xa08cff)
        case .audio: return c(0xd03f78, 0xf27aa6)
        case .pdf: return c(0xcf3b35, 0xff7b70)
        case .doc: return c(0x2b66d0, 0x7aa2ff)
        case .text: return Theme.inkMuted
        case .sheet: return c(0x1f8446, 0x4cc38a)
        case .slides: return c(0xd9721a, 0xf5a65b)
        case .code: return c(0x4a5a7a, 0x9fb2d6)
        case .data: return c(0x86702a, 0xd8bd6a)
        case .archive: return c(0x9a6420, 0xd9a25e)
        case .diskImage: return c(0x5f6672, 0xa3aab6)
        case .font: return c(0x3f3f46, 0xd4d4d8)
        case .design: return c(0xb4259f, 0xe679d6)
        case .ebook: return c(0x9a5a12, 0xe0a43a)
        case .script: return c(0x222226, 0xe4e4e7)
        case .key: return c(0xa67c00, 0xe8c04a)
        case .web: return c(0x0e8aa8, 0x4fd1e8)
        case .generic: return Theme.inkFaint
        }
    }

    /// Plain words for the kind, used by the read-out and the preview pane.
    var label: String {
        switch self {
        case .image: return "Image"; case .video: return "Video"; case .audio: return "Audio"
        case .pdf: return "PDF"; case .doc: return "Document"; case .text: return "Text"
        case .sheet: return "Spreadsheet"; case .slides: return "Presentation"; case .code: return "Code"
        case .data: return "Data"; case .archive: return "Archive"; case .diskImage: return "Disk image"
        case .font: return "Font"; case .design: return "Design file"; case .ebook: return "Book"
        case .script: return "Script"; case .key: return "Key or certificate"; case .web: return "Web link"
        case .generic: return "File"
        }
    }

    /// Files a thumbnail tells more about than any glyph.
    var wantsThumbnail: Bool { [.image, .video, .pdf, .design].contains(self) }

    private static let byExt: [String: FileType] = {
        var m: [String: FileType] = [:]
        func set(_ t: FileType, _ exts: String) { for e in exts.split(separator: " ") { m[String(e)] = t } }
        set(.image, "png jpg jpeg gif heic heif webp tif tiff bmp svg raw cr2 cr3 nef arw dng orf rw2 ico icns avif jxl")
        set(.video, "mov mp4 m4v avi mkv webm wmv flv mpg mpeg 3gp mts m2ts")
        set(.audio, "mp3 m4a aac wav aif aiff flac ogg opus wma caf alac mid midi m4r")
        set(.pdf, "pdf")
        set(.doc, "doc docx pages rtf rtfd odt dot dotx wpd")
        set(.text, "txt md markdown rst log text tex org")
        set(.sheet, "xls xlsx xlsm numbers csv tsv ods")
        set(.slides, "ppt pptx key odp pps ppsx")
        set(.code, "swift c h m mm cpp hpp cc cs java kt kts go rs py rb php js jsx ts tsx mjs cjs html htm css scss sass less vue svelte lua dart scala r jl hs ex exs erl clj sql gradle cmake make mk dockerfile ipynb")
        set(.data, "json xml yaml yml toml plist ini cfg conf env sqlite sqlite3 db parquet ndjson geojson proto lock")
        set(.archive, "zip gz tgz bz2 xz 7z rar tar zst lz4 lzma cab jar war xip sit")
        set(.diskImage, "dmg iso img sparseimage sparsebundle vmdk vdi qcow2 toast")
        set(.font, "ttf otf woff woff2 ttc dfont")
        set(.design, "psd ai sketch fig xd indd afdesign afphoto afpub eps blend")
        set(.ebook, "epub mobi azw azw3 ibooks djvu")
        set(.script, "sh zsh bash fish command tool ps1 bat cmd applescript scpt")
        set(.key, "pem crt cer der p12 pfx key pub gpg asc sig mobileprovision cert")
        set(.web, "webloc url inetloc")
        return m
    }()
    private static var utCache: [String: FileType] = [:]

    static func of(_ e: Entry) -> FileType { of(ext: e.fileExtension, name: e.name) }

    static func of(ext: String, name: String = "") -> FileType {
        if let t = byExt[ext] { return t }
        if ext.isEmpty {
            switch name.lowercased() {
            case "makefile", "dockerfile", "gemfile", "podfile", "rakefile", "procfile", "brewfile": return .code
            case "readme", "license", "licence", "changelog", "authors", "notice": return .text
            default: return .generic
            }
        }
        if let t = utCache[ext] { return t }
        var t = FileType.generic
        if let u = UTType(filenameExtension: ext) {
            if u.conforms(to: .image) { t = .image }
            else if u.conforms(to: .movie) || u.conforms(to: .video) { t = .video }
            else if u.conforms(to: .audio) { t = .audio }
            else if u.conforms(to: .pdf) { t = .pdf }
            else if u.conforms(to: .archive) { t = .archive }
            else if u.conforms(to: .diskImage) { t = .diskImage }
            else if u.conforms(to: .font) { t = .font }
            else if u.conforms(to: .spreadsheet) { t = .sheet }
            else if u.conforms(to: .presentation) { t = .slides }
            else if u.conforms(to: .script) || u.conforms(to: .shellScript) { t = .script }
            else if u.conforms(to: .sourceCode) { t = .code }
            else if u.conforms(to: .json) || u.conforms(to: .xml) || u.conforms(to: .database) { t = .data }
            else if u.conforms(to: .x509Certificate) || u.conforms(to: .pkcs12) { t = .key }
            else if u.conforms(to: .url) { t = .web }
            else if u.conforms(to: .text) { t = .text }
        }
        utCache[ext] = t
        return t
    }
}

/// Draws the type icons, at any size, and caches them. Below 40 points it is the
/// page and glyph alone; from 40 up a coloured tag with the extension sits at
/// the foot of the page, the way people already read file icons.
enum TypeIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(_ t: FileType, ext: String, size: CGFloat) -> NSImage {
        let tag = size >= 40 ? String(ext.prefix(5)).uppercased() : ""
        let key = "\(t.rawValue)|\(tag)|\(Int(size))"
        if let i = cache[key] { return i }
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { r in
            drawPage(t, tag: tag, in: r)
            return true
        }
        img.accessibilityDescription = t.label
        cache[key] = img
        return img
    }

    /// A folder drawn the Linework way for the larger views: a back plate with
    /// its tab, and a front flap in a lighter tone.
    static func folder(size: CGFloat) -> NSImage {
        let key = "folder|\(Int(size))"
        if let i = cache[key] { return i }
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { r in
            let s = r.width / 16
            func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.minX + x * s, y: r.minY + y * s) }
            let lw = max(1, size / 40)
            let back = NSBezierPath()
            back.move(to: pt(1.5, 3.4)); back.line(to: pt(6.0, 3.4)); back.line(to: pt(7.4, 4.9))
            back.line(to: pt(14.5, 4.9)); back.line(to: pt(14.5, 13.4)); back.line(to: pt(1.5, 13.4)); back.close()
            back.lineJoinStyle = .round; back.lineWidth = lw
            Theme.figSoft.setFill(); back.fill()
            Theme.figStrong.setStroke(); back.stroke()
            let front = NSBezierPath(roundedRect: NSRect(x: r.minX + 1.5 * s, y: r.minY + 6.4 * s, width: 13 * s, height: 7 * s),
                                     xRadius: 0.8 * s, yRadius: 0.8 * s)
            front.lineWidth = lw
            Theme.surface.setFill(); front.fill()
            Theme.figStrong.setStroke(); front.stroke()
            // One dim crease along the top of the flap.
            let crease = NSBezierPath()
            crease.move(to: pt(2.6, 7.6)); crease.line(to: pt(13.4, 7.6))
            crease.lineWidth = lw * 0.8
            Theme.fig.setStroke(); crease.stroke()
            return true
        }
        cache[key] = img
        return img
    }

    private static func drawPage(_ t: FileType, tag: String, in r: NSRect) {
        let s = r.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: r.minX + x * s, y: r.minY + y * s) }
        let small = r.width < 40
        let lw: CGFloat = small ? max(1.1, r.width / 15) : max(1.2, r.width / 34)
        let col = t.color

        // The page with its folded corner.
        let page = NSBezierPath()
        page.move(to: pt(3.4, 1.5)); page.line(to: pt(9.6, 1.5)); page.line(to: pt(12.6, 4.5))
        page.line(to: pt(12.6, 14.5)); page.line(to: pt(3.4, 14.5)); page.close()
        page.lineJoinStyle = .round; page.lineWidth = lw
        Theme.surface.setFill(); page.fill()
        col.withAlphaComponent(t == .generic ? 0.06 : 0.12).setFill(); page.fill()
        col.withAlphaComponent(t == .generic ? 1 : 0.85).setStroke(); page.stroke()
        let fold = NSBezierPath()
        fold.move(to: pt(9.6, 1.5)); fold.line(to: pt(9.6, 4.5)); fold.line(to: pt(12.6, 4.5))
        fold.lineJoinStyle = .round; fold.lineWidth = lw
        fold.stroke()

        // The glyph. With a tag it moves up to make room.
        NSGraphicsContext.saveGraphicsState()
        if !tag.isEmpty {
            let x = NSAffineTransform()
            x.translateX(by: r.minX + 8 * s, yBy: r.minY + 7.2 * s)
            x.scale(by: 0.82)
            x.translateX(by: -(r.minX + 8 * s), yBy: -(r.minY + 9.6 * s))
            x.concat()
        }
        drawGlyph(t, s: s, origin: r.origin, lw: lw * (tag.isEmpty ? 1 : 1.1), color: col, small: small)
        NSGraphicsContext.restoreGraphicsState()

        guard !tag.isEmpty else { return }
        let band = NSRect(x: r.minX + 4.3 * s, y: r.minY + 10.6 * s, width: 7.4 * s, height: 2.7 * s)
        col.setFill()
        NSBezierPath(roundedRect: band, xRadius: 0.6 * s, yRadius: 0.6 * s).fill()
        let font = NSFont.monospacedSystemFont(ofSize: max(6, min(band.height * 0.62, band.width / (CGFloat(tag.count) * 0.68))), weight: .semibold)
        // Pale tags (script and font in dark mode) take dark text.
        let rgb = col.usingColorSpace(.sRGB) ?? col
        let lum = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        let text: NSColor = lum > 0.6 ? NSColor(white: 0.08, alpha: 1) : .white
        let str = NSAttributedString(string: tag, attributes: [.font: font, .foregroundColor: text, .kern: tag.count > 4 ? 0 : 0.4])
        let sz = str.size()
        str.draw(at: NSPoint(x: band.midX - sz.width / 2, y: band.midY - sz.height / 2))
    }

    private static func drawGlyph(_ t: FileType, s: CGFloat, origin o: NSPoint, lw: CGFloat, color: NSColor, small: Bool) {
        let p = NSBezierPath()
        p.lineWidth = lw; p.lineCapStyle = .round; p.lineJoinStyle = .round
        func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: o.x + x * s, y: o.y + y * s) }
        func m(_ x: CGFloat, _ y: CGFloat) { p.move(to: P(x, y)) }
        func l(_ x: CGFloat, _ y: CGFloat) { p.line(to: P(x, y)) }
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { p.appendOval(in: NSRect(x: o.x + x * s, y: o.y + y * s, width: w * s, height: h * s)) }
        var fill: NSBezierPath?
        switch t {
        case .image:
            m(5, 12.4); l(7.3, 9.2); l(8.8, 11); l(9.8, 10); l(11, 12.4); p.close()
            oval(9.2, 6.6, 1.6, 1.6)
        case .video:
            let f = NSBezierPath()
            f.move(to: P(6.6, 7.4)); f.line(to: P(10.6, 9.8)); f.line(to: P(6.6, 12.2)); f.close()
            f.lineWidth = lw; f.lineJoinStyle = .round
            fill = f
        case .audio:
            m(9.6, 11.2); l(9.6, 6.9); l(11.2, 7.8)
            oval(7.1, 10.2, 2.5, 2)
        case .pdf:
            m(5.6, 7.3); l(10.4, 7.3)
            m(5.6, 9.2); l(10.4, 9.2)
            let f = NSBezierPath(roundedRect: NSRect(x: o.x + 5.3 * s, y: o.y + 10.6 * s, width: 5.4 * s, height: 2 * s), xRadius: 0.4 * s, yRadius: 0.4 * s)
            fill = small ? f : nil
            if !small { m(5.6, 11.1); l(9, 11.1) }
        case .doc:
            m(5.6, 7.3); l(10.4, 7.3)
            m(5.6, 9.3); l(10.4, 9.3)
            m(5.6, 11.3); l(8.8, 11.3)
        case .text:
            m(5.6, 7.5); l(10.4, 7.5)
            m(5.6, 9.8); l(8.4, 9.8)
            if !small { m(5.6, 12.1); l(9.6, 12.1) }
        case .sheet:
            p.appendRect(NSRect(x: o.x + 5.2 * s, y: o.y + 7 * s, width: 5.6 * s, height: 5.4 * s))
            m(5.2, 9.7); l(10.8, 9.7)
            m(8, 7); l(8, 12.4)
        case .slides:
            // A wide slide with rising bars: reads as a deck at every size.
            p.appendRoundedRect(NSRect(x: o.x + 4.8 * s, y: o.y + 7 * s, width: 6.4 * s, height: 4.6 * s), xRadius: 0.4 * s, yRadius: 0.4 * s)
            m(6.6, 10.6); l(6.6, 9.6)
            m(8, 10.6); l(8, 8.4)
            m(9.4, 10.6); l(9.4, 9)
        case .code:
            m(6.6, 7.6); l(5, 9.7); l(6.6, 11.8)
            m(9.4, 7.6); l(11, 9.7); l(9.4, 11.8)
            if !small { m(8.6, 7.3); l(7.4, 12.1) }
        case .data:
            m(7, 7.2); l(6.3, 7.4); l(6.3, 9.2); l(5.4, 9.7); l(6.3, 10.2); l(6.3, 12); l(7, 12.2)
            m(9, 7.2); l(9.7, 7.4); l(9.7, 9.2); l(10.6, 9.7); l(9.7, 10.2); l(9.7, 12); l(9, 12.2)
        case .archive:
            // A zipper down the page, with its pull.
            for k in 0..<3 {
                let y = 2.6 + CGFloat(k) * 2
                m(7.4, y); l(8, y)
                m(8, y + 1); l(8.6, y + 1)
            }
            p.appendRect(NSRect(x: o.x + 6.9 * s, y: o.y + 9 * s, width: 2.2 * s, height: 3 * s))
        case .diskImage:
            oval(5, 7.4, 6, 4.8)
            oval(7.3, 9.1, 1.4, 1.4)
        case .font:
            m(5.4, 12.4); l(8, 6.8); l(10.6, 12.4)
            m(6.5, 10.3); l(9.5, 10.3)
        case .design:
            m(8, 6.9); l(10.6, 9.8); l(8, 12.6); l(5.4, 9.8); p.close()
            m(8, 6.9); l(8, 9.2)
            oval(7.45, 9.25, 1.1, 1.1)
        case .ebook:
            m(8, 8.2); l(5, 7.4); l(5, 11.8); l(8, 12.6); l(11, 11.8); l(11, 7.4); p.close()
            m(8, 8.2); l(8, 12.6)
        case .script:
            m(5.4, 7.8); l(7.4, 9.7); l(5.4, 11.6)
            m(8.4, 11.6); l(10.8, 11.6)
        case .key:
            oval(4.9, 8.1, 2.8, 2.8)
            m(7.7, 9.5); l(11.2, 9.5); l(11.2, 11)
            m(9.9, 9.5); l(9.9, 10.7)
        case .web:
            oval(5.4, 7.1, 5.2, 5.2)
            m(5.4, 9.7); l(10.6, 9.7)
            p.appendOval(in: NSRect(x: o.x + 6.9 * s, y: o.y + 7.1 * s, width: 2.2 * s, height: 5.2 * s))
        case .generic:
            // A quiet question mark: a kind File Scout doesn't know.
            guard !small else { return }
            m(6.6, 8.3)
            p.curve(to: P(9.4, 8.3), controlPoint1: P(6.6, 6.4), controlPoint2: P(9.4, 6.4))
            p.curve(to: P(8, 10.4), controlPoint1: P(9.4, 9.5), controlPoint2: P(8, 9.4))
            l(8, 10.9)
            oval(7.65, 11.9, 0.7, 0.7)
        }
        color.setStroke()
        p.stroke()
        if let f = fill { color.setFill(); f.fill(); color.setStroke(); f.stroke() }
    }
}

/// Real previews for photos, videos, PDFs and design files in the icon views,
/// made by Quick Look in the background and kept for as long as the file is the same.
final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, NSImage>()
    private var pending: Set<String> = []
    private var misses: Set<String> = []
    private init() { cache.countLimit = 1500 }

    private func key(_ path: String, _ e: Entry, _ size: CGFloat) -> String {
        "\(path)|\(e.modified)|\(e.size)|\(Int(size))"
    }

    /// The thumbnail if it is ready; otherwise starts one and calls `ready` on
    /// the main thread when it is.
    func thumbnail(for path: String, entry e: Entry, size: CGFloat, ready: @escaping (NSImage) -> Void) -> NSImage? {
        let k = key(path, e, size)
        if let i = cache.object(forKey: k as NSString) { return i }
        guard !misses.contains(k), !pending.contains(k) else { return nil }
        pending.insert(k)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let req = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: size, height: size),
                                               scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pending.remove(k)
                guard let rep = rep else { self.misses.insert(k); return }
                let img = rep.nsImage
                self.cache.setObject(img, forKey: k as NSString)
                ready(img)
            }
        }
        return nil
    }
}
