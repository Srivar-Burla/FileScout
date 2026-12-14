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
    static let sunken = token(0xf5f5f6, 0x1a1a1d)
    static let hover = token(0xefeff1, 0x222226)
    static let ink = token(0x0b0b0c, 0xf2f2f3)
    static let inkMuted = token(0x6b6b72, 0x9d9da6)
    static let inkFaint = token(0xa3a3ab, 0x5c5c64)
    static let line = token(0xe8e8eb, 0x232327)
    static let lineControl = token(0x8a8a92, 0x66666f)
    static let focus = token(0x2b59c3, 0x7aa2ff)
    static let success = token(0x1f7a4a, 0x4cc38a)
    static let warning = token(0xa15c00, 0xe0a43a)
    static let danger = token(0xc2362b, 0xff7b70)

    // Type: Linework's sans is Hanken Grotesk; the system font stands in when it
    // isn't installed. Weights 400 and 500 only.
    static func sans(_ size: CGFloat, medium: Bool = false) -> NSFont {
        if let f = NSFont(name: medium ? "HankenGrotesk-Medium" : "HankenGrotesk-Regular", size: size) { return f }
        return NSFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
    }
    static func mono(_ size: CGFloat) -> NSFont {
        if let f = NSFont(name: "JetBrainsMono-Regular", size: size) { return f }
        return NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    }
    static let body = sans(13)
    static let label = sans(13, medium: true)
    static let caption = sans(12)
}

/// A plain view with a background colour that follows the appearance.
final class FillView: NSView {
    var fill: NSColor { didSet { needsDisplay = true } }
    var bottomLine = false
    var topLine = false
    var rightLine = false
    init(_ fill: NSColor) { self.fill = fill; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        fill.setFill(); dirtyRect.fill()
        Theme.line.setFill()
        let px = 1 / (window?.backingScaleFactor ?? 2)
        if bottomLine { NSRect(x: 0, y: 0, width: bounds.width, height: px).fill() }
        if topLine { NSRect(x: 0, y: bounds.height - px, width: bounds.width, height: px).fill() }
        if rightLine { NSRect(x: bounds.width - px, y: 0, width: px, height: bounds.height).fill() }
    }
}
