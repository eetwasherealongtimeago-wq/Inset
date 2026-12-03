import Foundation

// MARK: - Keyboard layout model

public enum Hand: Sendable { case left, right, thumb }

public enum Finger: Int, Sendable {
    case leftPinky, leftRing, leftMiddle, leftIndex, rightIndex, rightMiddle, rightRing, rightPinky, thumb
    public var hand: Hand {
        switch self {
        case .leftPinky, .leftRing, .leftMiddle, .leftIndex: return .left
        case .rightIndex, .rightMiddle, .rightRing, .rightPinky: return .right
        case .thumb: return .thumb
        }
    }
}

/// Where a character sits on the keyboard, for timing purposes.
public struct KeyPlacement: Equatable, Sendable {
    public var row: Int        // 0 = number row … 3 = bottom row, 4 = space
    public var x: Double       // horizontal position in key widths
    public var finger: Finger
    public var shifted: Bool
}

public enum TypingLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case qwerty, colemak, dvorak, qwertz, azerty
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .qwerty: return "QWERTY"
        case .colemak: return "Colemak"
        case .dvorak: return "Dvorak"
        case .qwertz: return "QWERTZ (German)"
        case .azerty: return "AZERTY (French)"
        }
    }

    /// Characters on each physical row, unshifted then shifted (empty = derive from case).
    var rows: [String] {
        switch self {
        case .qwerty: return ["`1234567890-=", "qwertyuiop[]\\", "asdfghjkl;'", "zxcvbnm,./"]
        case .colemak: return ["`1234567890-=", "qwfpgjluy;[]\\", "arstdhneio'", "zxcvbkm,./"]
        case .dvorak: return ["`1234567890[]", "',.pyfgcrl/=\\", "aoeuidhtns-", ";qjkxbmwvz"]
        case .qwertz: return ["^1234567890ß´", "qwertzuiopü+#", "asdfghjklöä", "yxcvbnm,.-"]
        case .azerty: return ["²&é\"'(-è_çà)=", "azertyuiop^$", "qsdfghjklmù*", "wxcvbn,;:!"]
        }
    }

    var shiftedRows: [String] {
        switch self {
        case .qwerty: return ["~!@#$%^&*()_+", "QWERTYUIOP{}|", "ASDFGHJKL:\"", "ZXCVBNM<>?"]
        case .colemak: return ["~!@#$%^&*()_+", "QWFPGJLUY:{}|", "ARSTDHNEIO\"", "ZXCVBKM<>?"]
        case .dvorak: return ["~!@#$%^&*(){}", "\"<>PYFGCRL?+|", "AOEUIDHTNS_", ":QJKXBMWVZ"]
        case .qwertz: return ["°!\"§$%&/()=?`", "QWERTZUIOPÜ*'", "ASDFGHJKLÖÄ", "YXCVBNM;:_"]
        case .azerty: return ["", "AZERTYUIOP¨£", "QSDFGHJKLM%µ", "WXCVBN?./§"]
        }
    }

    /// Standard touch-typing finger for each physical column of each row.
    static let fingers: [[Finger]] = [
        [.leftPinky, .leftPinky, .leftRing, .leftMiddle, .leftIndex, .leftIndex, .rightIndex, .rightIndex, .rightMiddle,
         .rightRing, .rightPinky, .rightPinky, .rightPinky],
        [.leftPinky, .leftRing, .leftMiddle, .leftIndex, .leftIndex, .rightIndex, .rightIndex, .rightMiddle, .rightRing,
         .rightPinky, .rightPinky, .rightPinky, .rightPinky],
        [.leftPinky, .leftRing, .leftMiddle, .leftIndex, .leftIndex, .rightIndex, .rightIndex, .rightMiddle, .rightRing,
         .rightPinky, .rightPinky, .rightPinky],
        [.leftPinky, .leftRing, .leftMiddle, .leftIndex, .leftIndex, .rightIndex, .rightIndex, .rightMiddle, .rightRing,
         .rightPinky, .rightPinky],
    ]

    /// Row stagger of a standard keyboard, in key widths.
    static let rowOffsets: [Double] = [0, 1.5, 1.75, 2.25]

    public func placement(of c: Character) -> KeyPlacement? {
        if c == " " { return KeyPlacement(row: 4, x: 7, finger: .thumb, shifted: false) }
        for (r, row) in rows.enumerated() {
            if let i = Array(row).firstIndex(of: c) { return place(r, i, shifted: false) }
        }
        for (r, row) in shiftedRows.enumerated() {
            if let i = Array(row).firstIndex(of: c) { return place(r, i, shifted: true) }
        }
        // Capitals of letters not listed in the shifted rows.
        let lower = Character(c.lowercased())
        if lower != c {
            for (r, row) in rows.enumerated() {
                if let i = Array(row).firstIndex(of: lower) { return place(r, i, shifted: true) }
            }
        }
        return nil
    }

    private func place(_ r: Int, _ i: Int, shifted: Bool) -> KeyPlacement {
        let fingers = TypingLayout.fingers[r]
        return KeyPlacement(row: r, x: Double(i) + TypingLayout.rowOffsets[r], finger: fingers[min(i, fingers.count - 1)],
                            shifted: shifted)
    }
}

// MARK: - Typing settings

public enum TypingRhythm: String, Codable, CaseIterable, Identifiable, Sendable {
    case steady, natural
    public var id: String { rawValue }
    public var title: String { self == .steady ? "Steady" : "Natural" }
    public var detail: String {
        self == .steady ? "Even pace, short gaps between words." : "Varied pace with pauses between words, sentences and paragraphs."
    }
}

public enum NewlineKey: String, Codable, CaseIterable, Identifiable, Sendable {
    case returnKey, shiftReturn
    public var id: String { rawValue }
    public var title: String { self == .returnKey ? "Return" : "Shift-Return" }
}

public struct TypingSettings: Codable, Hashable, Sendable {
    /// Words per minute (a word is five characters).
    public var wordsPerMinute = 60.0
    /// How much individual key gaps vary, 0...1.
    public var variation = 0.35
    public var rhythm: TypingRhythm = .natural
    /// Extra pause after punctuation, 0...1.
    public var punctuationPause = 0.5
    /// Pause between paragraphs, seconds.
    public var paragraphPause = 1.2
    public var layout: TypingLayout = .qwerty
    /// Seconds to wait before typing starts (time to click into the target).
    public var startDelay = 3.0
    public var newline: NewlineKey = .returnKey
    public init() {}
}

public struct TypedKey: Equatable, Sendable {
    public var character: Character
    /// Seconds to wait before typing this character.
    public var delay: Double
}

/// A timing model for natural typing, based on keyboard geometry and well-known
/// findings from typing research: alternating hands is faster than one hand,
/// the same finger twice is slowest, longer reaches take longer, Shift and the
/// number row add time, common letter pairs are fast, and pauses cluster at word
/// and sentence boundaries. Average speed is calibrated to the chosen WPM.
public enum HumanTyping {
    static let fastBigrams: Set<String> = ["th", "he", "in", "er", "an", "re", "on", "at", "en", "nd", "ti", "es", "or",
                                           "te", "of", "ed", "is", "it", "al", "ar", "st", "to", "nt", "ng", "se", "ha",
                                           "as", "ou", "io", "le", "ve", "co", "me", "de", "hi", "ri", "ro", "ic", "ne",
                                           "ea", "ra", "ce"]

    /// The relative difficulty of typing `c` after `prev` (1 = average).
    public static func keyFactor(_ prev: Character?, _ c: Character, layout: TypingLayout) -> Double {
        guard let p = layout.placement(of: c) else { return 1.4 }   // unusual character: a little slower
        var f = 1.0
        if let prev, let q = layout.placement(of: prev) {
            if prev == c {
                f *= 0.9
            } else if p.finger == q.finger {
                f *= 1.35
            } else if p.finger.hand == q.finger.hand && p.finger.hand != .thumb {
                f *= 1.0
            } else {
                f *= 0.82
            }
            if p.finger.hand == q.finger.hand && p.finger.hand != .thumb {
                let dx = p.x - q.x, dy = Double(p.row - q.row)
                f += 0.05 * sqrt(dx * dx + dy * dy)
            }
            if fastBigrams.contains(String(prev).lowercased() + String(c).lowercased()) { f *= 0.8 }
        }
        if p.shifted { f += 0.3 }
        if p.row == 0 { f += 0.15 }
        return f
    }

    /// Delay before each character of `text`. Deterministic for a given random generator.
    public static func schedule<G: RandomNumberGenerator>(_ text: String, settings s: TypingSettings,
                                                          using rng: inout G) -> [TypedKey] {
        let chars = Array(text)
        guard !chars.isEmpty else { return [] }
        let base = 60.0 / (max(s.wordsPerMinute, 1) * 5)
        // Raw factors, then normalised so the average matches the requested speed.
        var factors: [Double] = []
        factors.reserveCapacity(chars.count)
        for (i, c) in chars.enumerated() {
            factors.append(keyFactor(i > 0 ? chars[i - 1] : nil, c, layout: s.layout))
        }
        let mean = factors.reduce(0, +) / Double(factors.count)
        let sigma = min(max(s.variation, 0), 1) * 0.35
        var out: [TypedKey] = []
        out.reserveCapacity(chars.count)
        for (i, c) in chars.enumerated() {
            var d = base * factors[i] / max(mean, 0.01)
            // Log-normal jitter keeps delays positive and right-skewed, like real keystrokes.
            d *= exp(gaussian(&rng) * sigma - sigma * sigma / 2)
            let prev: Character? = i > 0 ? chars[i - 1] : nil
            if let prev {
                if ".!?".contains(prev) && (c == " " || c == "\n") {
                    d += base * (1 + 6 * s.punctuationPause)
                } else if ",;:".contains(prev) && c == " " {
                    d += base * (1 + 3 * s.punctuationPause)
                }
                if prev == "\n" && c != "\n" {
                    d += s.paragraphPause * (0.7 + 0.6 * Double.random(in: 0...1, using: &rng))
                }
                if s.rhythm == .natural && prev == " " {
                    // Word starts are a little slower, and now and then there's a longer pause.
                    d *= 1.12
                    if Double.random(in: 0...1, using: &rng) < 0.05 {
                        d += base * Double.random(in: 2...6, using: &rng)
                    }
                }
            }
            out.append(TypedKey(character: c, delay: min(max(d, 0.012), 8)))
        }
        return out
    }

    public static func schedule(_ text: String, settings: TypingSettings) -> [TypedKey] {
        var g = SystemRandomNumberGenerator()
        return schedule(text, settings: settings, using: &g)
    }

    /// Roughly how long typing will take (without the start delay).
    public static func estimatedDuration(_ text: String, settings: TypingSettings) -> Double {
        var g = SplitMix(seed: 42)
        return schedule(text, settings: settings, using: &g).reduce(0) { $0 + $1.delay }
    }

    static func gaussian<G: RandomNumberGenerator>(_ rng: inout G) -> Double {
        let u1 = max(Double.random(in: 0..<1, using: &rng), 1e-12)
        let u2 = Double.random(in: 0..<1, using: &rng)
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }
}

/// Small deterministic generator (for estimates and tests).
public struct SplitMix: RandomNumberGenerator, Sendable {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Macros

public struct MacroEvent: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case keyDown, keyUp, flagsChanged }
    public var kind: Kind
    public var keyCode: UInt16
    /// Raw CGEventFlags bits.
    public var flags: UInt64
    /// Text the key produced (for display only).
    public var characters: String
    /// Seconds since the previous event.
    public var delay: Double

    public init(kind: Kind, keyCode: UInt16, flags: UInt64 = 0, characters: String = "", delay: Double = 0) {
        self.kind = kind
        self.keyCode = keyCode
        self.flags = flags
        self.characters = characters
        self.delay = delay
    }

    // CGEventFlags bits (duplicated so this file has no CoreGraphics dependency).
    public static let shiftMask: UInt64 = 0x20000
    public static let controlMask: UInt64 = 0x40000
    public static let optionMask: UInt64 = 0x80000
    public static let commandMask: UInt64 = 0x100000

    public var modifiers: KeyModifiersSet {
        var m: KeyModifiersSet = []
        if flags & MacroEvent.commandMask != 0 { m.insert(.command) }
        if flags & MacroEvent.optionMask != 0 { m.insert(.option) }
        if flags & MacroEvent.controlMask != 0 { m.insert(.control) }
        if flags & MacroEvent.shiftMask != 0 { m.insert(.shift) }
        return m
    }
}

public enum MacroTiming: String, Codable, CaseIterable, Identifiable, Sendable {
    case recorded, even
    public var id: String { rawValue }
    public var title: String { self == .recorded ? "As Recorded" : "Even" }
}

public struct Macro: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var events: [MacroEvent]
    /// Playback speed multiplier (2 = twice as fast).
    public var speed: Double
    public var timing: MacroTiming
    /// Gap between keys when timing is even, seconds.
    public var evenDelay: Double
    public var repeatCount: Int
    public var startDelay: Double
    public var shortcut: KeyCombo?
    public var global: Bool
    public var recorded: Date

    public init(id: UUID = UUID(), name: String = "Macro", events: [MacroEvent] = [], speed: Double = 1,
                timing: MacroTiming = .recorded, evenDelay: Double = 0.06, repeatCount: Int = 1, startDelay: Double = 0,
                shortcut: KeyCombo? = nil, global: Bool = true, recorded: Date = Date()) {
        self.id = id
        self.name = name
        self.events = events
        self.speed = speed
        self.timing = timing
        self.evenDelay = evenDelay
        self.repeatCount = repeatCount
        self.startDelay = startDelay
        self.shortcut = shortcut
        self.global = global
        self.recorded = recorded
    }

    /// Delay before each event during playback.
    public var playbackDelays: [Double] {
        let s = min(max(speed, 0.1), 10)
        return events.enumerated().map { i, e in
            if i == 0 { return 0 }
            switch timing {
            case .recorded: return min(max(e.delay / s, 0), 30)
            case .even: return e.kind == .keyDown ? evenDelay / s : 0.008
            }
        }
    }

    public var duration: Double {
        Double(max(repeatCount, 1)) * playbackDelays.reduce(0, +)
    }

    public var keyPressCount: Int { events.filter { $0.kind == .keyDown }.count }

    /// Human-readable version: plain text for typing, symbols for shortcuts.
    public var readable: String {
        var out = ""
        for e in events where e.kind == .keyDown {
            let m = e.modifiers
            if m.contains(.command) || m.contains(.control) {
                out += " " + KeyCombo(e.keyCode, m).fallbackDisplay + " "
            } else if e.keyCode == KeyCode.return {
                out += "⏎"
            } else if e.keyCode == KeyCode.tab {
                out += "⇥"
            } else if e.keyCode == KeyCode.delete {
                out += "⌫"
            } else if e.keyCode == KeyCode.escape {
                out += "⎋"
            } else if [KeyCode.left, KeyCode.right, KeyCode.up, KeyCode.down].contains(e.keyCode) {
                out += KeyCode.fallbackNames[e.keyCode] ?? ""
            } else {
                out += e.characters.filter { !$0.isNewline }
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Removes the stop shortcut (and any modifier changes after it) from the end of a recording.
    public static func trimmingStop(_ events: [MacroEvent], stop: KeyCombo) -> [MacroEvent] {
        var list = events
        while let last = list.last {
            if last.kind == .flagsChanged || (last.keyCode == stop.keyCode && (last.kind == .keyUp || last.modifiers == stop.modifiers)) {
                list.removeLast()
            } else {
                break
            }
        }
        return list
    }
}

public struct MacroSettings: Codable, Hashable, Sendable {
    public var macros: [Macro] = []
    public var typing = TypingSettings()
    /// The auto typer's saved text.
    public var typerText = ""
    /// Types the saved text (from any app).
    public var typerShortcut: KeyCombo?
    /// Stops recording, playback and typing from anywhere.
    public var stopShortcut = KeyCombo(KeyCode.period, [.command, .option])
    /// Countdown before recording starts.
    public var recordCountdown = 3.0
    public init() {}
}
