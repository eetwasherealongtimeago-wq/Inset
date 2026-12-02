import AppKit
import InsetCore

/// A terminal colour scheme plus resolution of the 256-colour and true-colour spaces.
struct TerminalPalette: Equatable {
    var id: String
    var name: String
    var foreground: NSColor
    var background: NSColor
    var cursor: NSColor
    var cursorText: NSColor
    var selection: NSColor
    var match: NSColor
    var ansi: [NSColor]
    private var cache: [NSColor] = []

    init(id: String, name: String, foreground: UInt32, background: UInt32, cursor: UInt32, cursorText: UInt32,
         selection: UInt32, selectionAlpha: CGFloat = 0.28, ansi: [UInt32]) {
        self.id = id
        self.name = name
        self.foreground = NSColor(hex: foreground)
        self.background = NSColor(hex: background)
        self.cursor = NSColor(hex: cursor)
        self.cursorText = NSColor(hex: cursorText)
        self.selection = NSColor(hex: selection, alpha: selectionAlpha)
        self.match = NSColor(hex: 0xFFC46B, alpha: 0.45)
        self.ansi = ansi.map { NSColor(hex: $0) }
        rebuildCache()
    }

    private mutating func rebuildCache() {
        let a = ansi
        cache = (0..<256).map { TerminalPalette.xterm256($0, ansi: a) }
    }

    /// The same scheme with a translucent default background.
    func withBackgroundAlpha(_ alpha: CGFloat) -> TerminalPalette {
        var p = self
        p.background = background.withAlphaComponent(min(max(alpha, 0), 1))
        return p
    }

    private static func xterm256(_ i: Int, ansi: [NSColor]) -> NSColor {
        if i < 16 { return ansi[i] }
        if i < 232 {
            let n = i - 16
            let steps: [CGFloat] = [0, 95, 135, 175, 215, 255]
            return NSColor(srgbRed: steps[(n / 36) % 6] / 255, green: steps[(n / 6) % 6] / 255,
                           blue: steps[n % 6] / 255, alpha: 1)
        }
        let level = CGFloat(8 + (i - 232) * 10) / 255
        return NSColor(srgbRed: level, green: level, blue: level, alpha: 1)
    }

    func color(_ c: TerminalColor, isForeground: Bool) -> NSColor {
        switch c {
        case .default: return isForeground ? foreground : background
        case .indexed(let i): return cache[Int(i)]
        case .rgb(let r, let g, let b):
            return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        }
    }

    static func == (a: TerminalPalette, b: TerminalPalette) -> Bool {
        a.id == b.id && a.background == b.background && a.foreground == b.foreground
    }

    // MARK: Schemes

    static let insetDark = TerminalPalette(
        id: "inset-dark", name: "Inset Dark", foreground: 0xDCE5F1, background: 0x0B1528, cursor: 0x6FD6E6,
        cursorText: 0x0B1528, selection: 0x6FD6E6, selectionAlpha: 0.24,
        ansi: [0x1A2740, 0xFF7A85, 0x5FDDB0, 0xF5C97A, 0x6AAEF5, 0xB49CFF, 0x6FD6E6, 0xC8D3E2,
               0x4A5A75, 0xFF9BA4, 0x8DEBC9, 0xFADBA2, 0x97C6FA, 0xCDBDFF, 0x9CE5F0, 0xF2F6FB])

    static let insetLight = TerminalPalette(
        id: "inset-light", name: "Inset Light", foreground: 0x23272E, background: 0xF7F8FA, cursor: 0xF07418,
        cursorText: 0xFFFFFF, selection: 0xF07418, selectionAlpha: 0.2,
        ansi: [0x2B2F36, 0xD03A3A, 0x2E8B57, 0xB7791F, 0x2F6FC4, 0x8A4FC7, 0x168A8F, 0xC9CDD4,
               0x6B717C, 0xE45858, 0x3BA76B, 0xD08F2B, 0x4A86D8, 0xA06AD8, 0x23A3A8, 0xF4F5F7])

    static let graphite = TerminalPalette(
        id: "graphite", name: "Graphite", foreground: 0xD9DDE7, background: 0x111317, cursor: 0xAEBBCC,
        cursorText: 0x111317, selection: 0xAEBBCC, selectionAlpha: 0.22,
        ansi: [0x1C1F27, 0xFF6F7D, 0x7FD4A8, 0xFFC46B, 0x7EA8E8, 0xA99CF0, 0x7ACFE0, 0xC9CED9,
               0x4A5061, 0xFF94A0, 0x9DE3C0, 0xFFD794, 0x9CBEF0, 0xC0B6F5, 0x9DDDEA, 0xF4F6FA])

    static let paper = TerminalPalette(
        id: "paper", name: "Paper", foreground: 0x3A3631, background: 0xFAF7F1, cursor: 0xC2571A,
        cursorText: 0xFFFFFF, selection: 0xC2571A, selectionAlpha: 0.18,
        ansi: [0x3A3631, 0xB8402E, 0x4F7D3A, 0x9C6B14, 0x3D6A9E, 0x85508F, 0x2F7F7A, 0xD6D0C4,
               0x7A736A, 0xCF5A47, 0x669A4E, 0xB98425, 0x5584B8, 0x9C67A6, 0x449993, 0xF2EEE6])

    static let contrast = TerminalPalette(
        id: "contrast", name: "High Contrast", foreground: 0xFFFFFF, background: 0x000000, cursor: 0xFFD60A,
        cursorText: 0x000000, selection: 0xFFD60A, selectionAlpha: 0.35,
        ansi: [0x000000, 0xFF5555, 0x55FF55, 0xFFFF55, 0x5599FF, 0xFF55FF, 0x55FFFF, 0xDDDDDD,
               0x777777, 0xFF8888, 0x88FF88, 0xFFFF88, 0x88BBFF, 0xFF88FF, 0x88FFFF, 0xFFFFFF])

    static let all: [TerminalPalette] = [insetDark, insetLight, graphite, paper, contrast]

    static func scheme(id: String, dark: Bool) -> TerminalPalette {
        all.first { $0.id == id } ?? (dark ? insetDark : insetLight)
    }
}
