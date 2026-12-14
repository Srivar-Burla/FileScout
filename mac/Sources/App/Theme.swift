import AppKit

/// Linework tokens (design-system/linework/tokens.json) as dynamic AppKit colours,
/// so light and dark follow the system appearance.
enum Theme {
    private static func token(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let v = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255,
                           green: CGFloat((v >> 8) & 0xff) / 255,
                           blue: CGFloat(v & 0xff) / 255, alpha: 1)
        }
    }

    static let bg = token(0xffffff, 0x0b0b0c)
    static let surface = token(0xffffff, 0x131315)
    /// The afterglow behind a row that just changed or was just pasted.
    static let glow = token(0xe6edfb, 0x17233d)
    static let sunken = token(0xf5f5f6, 0x1a1a1d)
    static let hover = token(0xefeff1, 0x222226)
    static let ink = token(0x0b0b0c, 0xf2f2f3)
    static let inkMuted = token(0x6b6b72, 0x9d9da6)
    static let inkFaint = token(0xa3a3ab, 0x5c5c64)
    static let line = token(0xe8e8eb, 0x232327)
    static let figStrong = token(0x9f9fa8, 0x7a7a84)
    static let fig = token(0xc4c4cb, 0x4a4a52)
    static let figSoft = token(0xe2e2e6, 0x2c2c32)
    static let lineControl = token(0x8a8a92, 0x66666f)
    static let focus = token(0x2b59c3, 0x7aa2ff)
    static let success = token(0x1f7a4a, 0x4cc38a)
    static let warning = token(0xa15c00, 0xe0a43a)
    static let danger = token(0xc2362b, 0xff7b70)

    // Linework type: Hanken Grotesk for everything, JetBrains Mono for numbers.
    // Both are bundled (OFL) and registered at launch; weights 400 and 500 only.
    static func registerFonts() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts") else { return }
        for name in ["HankenGrotesk.ttf", "JetBrainsMono.ttf", "Newsreader-Italic.ttf"] {
            CTFontManagerRegisterFontsForURL(dir.appendingPathComponent(name) as CFURL, .process, nil)
        }
    }

    private static let wghtAxis = NSNumber(value: 0x7767_6874)   // 'wght'
    private static var fontCache: [String: NSFont] = [:]

    private static func font(_ family: String, _ size: CGFloat, weight: Int, fallback: () -> NSFont) -> NSFont {
        let key = "\(family)-\(size)-\(weight)"
        if let f = fontCache[key] { return f }
        var attrs: [NSFontDescriptor.AttributeName: Any] = [.family: family]
        if weight != 400 {
            attrs[NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)] = [wghtAxis: NSNumber(value: weight)]
        }
        let desc = NSFontDescriptor(fontAttributes: attrs)
        var f = NSFont(descriptor: desc, size: size)
        if f?.familyName != family { f = nil }
        let result = f ?? fallback()
        fontCache[key] = result
        return result
    }

    static func sans(_ size: CGFloat, medium: Bool = false) -> NSFont {
        font("Hanken Grotesk", size, weight: medium ? 500 : 400) {
            NSFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
        }
    }
    /// Newsreader italic: Linework's one accent word (here, "Scout" in the wordmark).
    static func serifItalic(_ size: CGFloat) -> NSFont {
        NSFont(name: "Newsreader16pt-Italic", size: size) ?? NSFont(name: "Georgia-Italic", size: size) ?? sans(size)
    }
    static func mono(_ size: CGFloat) -> NSFont {
        font("JetBrains Mono", size, weight: 400) { NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular) }
    }

    // Type styles (tokens: label 13/18, body 14/22, caption 12/16, mono 12/16, heading 14/20).
    static var body: NSFont { sans(13) }          // list rows use label size for density
    static var label: NSFont { sans(13, medium: true) }
    static var caption: NSFont { sans(12) }
    static var heading: NSFont { sans(14, medium: true) }

    // Spacing, radius and size tokens.
    enum Space { static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 24, s6: CGFloat = 32, s7: CGFloat = 48 }
    enum Radius { static let xs: CGFloat = 4, sm: CGFloat = 6, md: CGFloat = 8, lg: CGFloat = 12 }
    enum Size { static let controlSm: CGFloat = 28, controlMd: CGFloat = 34, topbar: CGFloat = 54 }
    static let focusWidth: CGFloat = 2
}

/// A plain view with a background colour that follows the appearance.
final class FillView: NSView {
    var fill: NSColor { didSet { needsDisplay = true } }
    var bottomLine = false
    var topLine = false
    var rightLine = false
    init(_ fill: NSColor) {
        self.fill = fill
        super.init(frame: .zero)
        // Since the macOS 14 SDK views don't clip by default, and AppKit can hand
        // draw(_:) a dirty rect far bigger than the view. Filling that rect painted
        // this band's colour over the whole window and hid the top and status bars.
        if #available(macOS 14.0, *) { clipsToBounds = true }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        fill.setFill(); dirtyRect.intersection(bounds).fill()
        Theme.line.setFill()
        let px = 1 / (window?.backingScaleFactor ?? 2)
        if bottomLine { NSRect(x: 0, y: 0, width: bounds.width, height: px).fill() }
        if topLine { NSRect(x: 0, y: bounds.height - px, width: bounds.width, height: px).fill() }
        if rightLine { NSRect(x: bounds.width - px, y: 0, width: px, height: bounds.height).fill() }
    }
}
