import Foundation

/// macOS virtual key codes (Carbon `kVK_*`), duplicated here so the shortcut
/// model has no AppKit dependency and can be tested on any platform.
public enum KeyCode {
    public static let a: UInt16 = 0x00, s: UInt16 = 0x01, d: UInt16 = 0x02, f: UInt16 = 0x03, h: UInt16 = 0x04
    public static let g: UInt16 = 0x05, z: UInt16 = 0x06, x: UInt16 = 0x07, c: UInt16 = 0x08, v: UInt16 = 0x09
    public static let b: UInt16 = 0x0B, q: UInt16 = 0x0C, w: UInt16 = 0x0D, e: UInt16 = 0x0E, r: UInt16 = 0x0F
    public static let y: UInt16 = 0x10, t: UInt16 = 0x11, one: UInt16 = 0x12, two: UInt16 = 0x13, three: UInt16 = 0x14
    public static let four: UInt16 = 0x15, six: UInt16 = 0x16, five: UInt16 = 0x17, equal: UInt16 = 0x18
    public static let nine: UInt16 = 0x19, seven: UInt16 = 0x1A, minus: UInt16 = 0x1B, eight: UInt16 = 0x1C
    public static let zero: UInt16 = 0x1D, rightBracket: UInt16 = 0x1E, o: UInt16 = 0x1F, u: UInt16 = 0x20
    public static let leftBracket: UInt16 = 0x21, i: UInt16 = 0x22, p: UInt16 = 0x23, l: UInt16 = 0x25
    public static let j: UInt16 = 0x26, quote: UInt16 = 0x27, k: UInt16 = 0x28, semicolon: UInt16 = 0x29
    public static let backslash: UInt16 = 0x2A, comma: UInt16 = 0x2B, slash: UInt16 = 0x2C, n: UInt16 = 0x2D
    public static let m: UInt16 = 0x2E, period: UInt16 = 0x2F, grave: UInt16 = 0x32
    public static let `return`: UInt16 = 0x24, tab: UInt16 = 0x30, space: UInt16 = 0x31, delete: UInt16 = 0x33
    public static let escape: UInt16 = 0x35, forwardDelete: UInt16 = 0x75
    public static let left: UInt16 = 0x7B, right: UInt16 = 0x7C, down: UInt16 = 0x7D, up: UInt16 = 0x7E
    public static let home: UInt16 = 0x73, end: UInt16 = 0x77, pageUp: UInt16 = 0x74, pageDown: UInt16 = 0x79
    public static let f1: UInt16 = 0x7A, f2: UInt16 = 0x78, f3: UInt16 = 0x63, f4: UInt16 = 0x76, f5: UInt16 = 0x60
    public static let f6: UInt16 = 0x61, f7: UInt16 = 0x62, f8: UInt16 = 0x64, f9: UInt16 = 0x65, f10: UInt16 = 0x6D
    public static let f11: UInt16 = 0x67, f12: UInt16 = 0x6F, f13: UInt16 = 0x69, f14: UInt16 = 0x6B, f15: UInt16 = 0x71
    public static let f16: UInt16 = 0x6A, f17: UInt16 = 0x40, f18: UInt16 = 0x4F, f19: UInt16 = 0x50, f20: UInt16 = 0x5A

    public static let digits: [UInt16] = [one, two, three, four, five, six, seven, eight, nine]
    public static let functionKeys: Set<UInt16> = [f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12, f13, f14, f15, f16, f17, f18, f19, f20]

    /// Layout-independent fallback names (US layout). The app prefers names
    /// from the active keyboard layout when available.
    public static let fallbackNames: [UInt16: String] = [
        a: "A", s: "S", d: "D", f: "F", h: "H", g: "G", z: "Z", x: "X", c: "C", v: "V", b: "B", q: "Q", w: "W",
        e: "E", r: "R", y: "Y", t: "T", one: "1", two: "2", three: "3", four: "4", six: "6", five: "5", equal: "=",
        nine: "9", seven: "7", minus: "-", eight: "8", zero: "0", rightBracket: "]", o: "O", u: "U", leftBracket: "[",
        i: "I", p: "P", l: "L", j: "J", quote: "'", k: "K", semicolon: ";", backslash: "\\", comma: ",", slash: "/",
        n: "N", m: "M", period: ".", grave: "`",
        `return`: "↩", tab: "⇥", space: "Space", delete: "⌫", escape: "⎋", forwardDelete: "⌦",
        left: "←", right: "→", down: "↓", up: "↑", home: "↖", end: "↘", pageUp: "⇞", pageDown: "⇟",
        f1: "F1", f2: "F2", f3: "F3", f4: "F4", f5: "F5", f6: "F6", f7: "F7", f8: "F8", f9: "F9", f10: "F10",
        f11: "F11", f12: "F12", f13: "F13", f14: "F14", f15: "F15", f16: "F16", f17: "F17", f18: "F18", f19: "F19", f20: "F20",
    ]
}

public struct KeyModifiersSet: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let command = KeyModifiersSet(rawValue: 1 << 0)
    public static let option  = KeyModifiersSet(rawValue: 1 << 1)
    public static let control = KeyModifiersSet(rawValue: 1 << 2)
    public static let shift   = KeyModifiersSet(rawValue: 1 << 3)

    public var symbols: String {
        var s = ""
        if contains(.control) { s += "⌃" }
        if contains(.option) { s += "⌥" }
        if contains(.shift) { s += "⇧" }
        if contains(.command) { s += "⌘" }
        return s
    }
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiersSet

    public init(_ keyCode: UInt16, _ modifiers: KeyModifiersSet = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var fallbackDisplay: String {
        modifiers.symbols + (KeyCode.fallbackNames[keyCode] ?? "Key \(keyCode)")
    }

    /// Global hotkeys need ⌘, ⌥ or ⌃ unless they are function keys.
    public var isValidGlobal: Bool {
        KeyCode.functionKeys.contains(keyCode) || !modifiers.intersection([.command, .option, .control]).isEmpty
    }
}

public enum ShortcutScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case global, general, browser, terminal
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .global: return "Global"
        case .general: return "General"
        case .browser: return "Browser"
        case .terminal: return "Terminal"
        }
    }

    /// Whether two scopes can be active at the same time (and therefore conflict).
    public func overlaps(_ other: ShortcutScope) -> Bool {
        if self == .global || other == .global { return true }
        if self == .general || other == .general { return true }
        return self == other
    }
}

public enum ShortcutAction: String, CaseIterable, Codable, Identifiable, Sendable {
    // Global
    case toggleInset, toggleCollapsed, globalBrowser, globalTerminal
    // General (while the panel is focused)
    case hidePanel, collapsePanel, toggleSection, showBrowser, showTerminal, openSettings, toggleFocusMode,
         toggleAlwaysOnTop, commandPalette
    // Browser
    case newTab, newPrivateTab, closeTab, reopenClosedTab, nextTab, previousTab,
         tab1, tab2, tab3, tab4, tab5, tab6, tab7, tab8, tab9,
         focusAddressBar, back, forward, reload, findInPage, bookmarkPage, showBookmarks, showHistory, showDownloads,
         zoomIn, zoomOut, zoomReset, copyPageURL, searchTabs
    // Terminal
    case newSession, closeSession, nextSession, previousSession, splitRight, splitDown, focusNextPane,
         searchTerminal, clearTerminal, terminalZoomIn, terminalZoomOut, terminalZoomReset, hideFromTerminal

    public var id: String { rawValue }

    public var scope: ShortcutScope {
        switch self {
        case .toggleInset, .toggleCollapsed, .globalBrowser, .globalTerminal: return .global
        case .hidePanel, .collapsePanel, .toggleSection, .showBrowser, .showTerminal, .openSettings,
             .toggleFocusMode, .toggleAlwaysOnTop, .commandPalette: return .general
        case .newSession, .closeSession, .nextSession, .previousSession, .splitRight, .splitDown, .focusNextPane,
             .searchTerminal, .clearTerminal, .terminalZoomIn, .terminalZoomOut, .terminalZoomReset, .hideFromTerminal:
            return .terminal
        default: return .browser
        }
    }

    public var title: String {
        switch self {
        case .toggleInset: return "Show or Hide Inset"
        case .toggleCollapsed: return "Expand or Collapse"
        case .globalBrowser: return "Open Browser"
        case .globalTerminal: return "Open Terminal"
        case .hidePanel: return "Hide"
        case .collapsePanel: return "Collapse"
        case .toggleSection: return "Switch Browser / Terminal"
        case .showBrowser: return "Browser"
        case .showTerminal: return "Terminal"
        case .openSettings: return "Settings"
        case .toggleFocusMode: return "Focus Mode"
        case .toggleAlwaysOnTop: return "Always on Top"
        case .commandPalette: return "Command Palette"
        case .newTab: return "New Tab"
        case .newPrivateTab: return "New Private Tab"
        case .closeTab: return "Close Tab"
        case .reopenClosedTab: return "Reopen Closed Tab"
        case .nextTab: return "Next Tab"
        case .previousTab: return "Previous Tab"
        case .tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8:
            return "Go to Tab \(tabNumber!)"
        case .tab9: return "Go to Last Tab"
        case .focusAddressBar: return "Focus Address Bar"
        case .back: return "Back"
        case .forward: return "Forward"
        case .reload: return "Reload"
        case .findInPage: return "Find in Page"
        case .bookmarkPage: return "Bookmark Page"
        case .showBookmarks: return "Bookmarks"
        case .showHistory: return "History"
        case .showDownloads: return "Downloads"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .zoomReset: return "Actual Size"
        case .copyPageURL: return "Copy Page Address"
        case .searchTabs: return "Search Tabs"
        case .newSession: return "New Session"
        case .closeSession: return "Close Session"
        case .nextSession: return "Next Session"
        case .previousSession: return "Previous Session"
        case .splitRight: return "Split Right"
        case .splitDown: return "Split Down"
        case .focusNextPane: return "Next Pane"
        case .searchTerminal: return "Find in Terminal"
        case .clearTerminal: return "Clear Scrollback"
        case .terminalZoomIn: return "Bigger Text"
        case .terminalZoomOut: return "Smaller Text"
        case .terminalZoomReset: return "Default Text Size"
        case .hideFromTerminal: return "Hide (from Terminal)"
        }
    }

    public var tabNumber: Int? {
        switch self {
        case .tab1: return 1
        case .tab2: return 2
        case .tab3: return 3
        case .tab4: return 4
        case .tab5: return 5
        case .tab6: return 6
        case .tab7: return 7
        case .tab8: return 8
        case .tab9: return 9
        default: return nil
        }
    }

    public var defaultCombo: KeyCombo? {
        typealias K = KeyCode
        let cmd: KeyModifiersSet = .command
        switch self {
        case .toggleInset: return KeyCombo(K.space, [.command, .shift])
        case .toggleCollapsed: return nil
        case .globalBrowser: return nil
        case .globalTerminal: return nil
        case .hidePanel: return KeyCombo(K.escape)
        case .collapsePanel: return KeyCombo(K.m, cmd)
        case .toggleSection: return KeyCombo(K.backslash, cmd)
        case .showBrowser: return KeyCombo(K.one, cmd)
        case .showTerminal: return KeyCombo(K.two, cmd)
        case .openSettings: return KeyCombo(K.comma, cmd)
        case .toggleFocusMode: return KeyCombo(K.f, [.command, .control])
        case .toggleAlwaysOnTop: return KeyCombo(K.p, [.command, .option])
        case .commandPalette: return KeyCombo(K.p, [.command, .shift])
        case .newTab: return KeyCombo(K.t, cmd)
        case .newPrivateTab: return KeyCombo(K.n, [.command, .shift])
        case .closeTab: return KeyCombo(K.w, cmd)
        case .reopenClosedTab: return KeyCombo(K.t, [.command, .shift])
        case .nextTab: return KeyCombo(K.tab, .control)
        case .previousTab: return KeyCombo(K.tab, [.control, .shift])
        case .tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .tab9:
            return KeyCombo(K.digits[tabNumber! - 1], [.command, .option])
        case .focusAddressBar: return KeyCombo(K.l, cmd)
        case .back: return KeyCombo(K.leftBracket, cmd)
        case .forward: return KeyCombo(K.rightBracket, cmd)
        case .reload: return KeyCombo(K.r, cmd)
        case .findInPage: return KeyCombo(K.f, cmd)
        case .bookmarkPage: return KeyCombo(K.d, cmd)
        case .showBookmarks: return KeyCombo(K.b, [.command, .option])
        case .showHistory: return KeyCombo(K.y, cmd)
        case .showDownloads: return KeyCombo(K.l, [.command, .option])
        case .zoomIn: return KeyCombo(K.equal, cmd)
        case .zoomOut: return KeyCombo(K.minus, cmd)
        case .zoomReset: return KeyCombo(K.zero, cmd)
        case .copyPageURL: return KeyCombo(K.c, [.command, .shift])
        case .searchTabs: return KeyCombo(K.a, [.command, .shift])
        case .newSession: return KeyCombo(K.t, cmd)
        case .closeSession: return KeyCombo(K.w, cmd)
        case .nextSession: return KeyCombo(K.tab, .control)
        case .previousSession: return KeyCombo(K.tab, [.control, .shift])
        case .splitRight: return KeyCombo(K.d, cmd)
        case .splitDown: return KeyCombo(K.d, [.command, .shift])
        case .focusNextPane: return KeyCombo(K.rightBracket, cmd)
        case .searchTerminal: return KeyCombo(K.f, cmd)
        case .clearTerminal: return KeyCombo(K.k, cmd)
        case .terminalZoomIn: return KeyCombo(K.equal, cmd)
        case .terminalZoomOut: return KeyCombo(K.minus, cmd)
        case .terminalZoomReset: return KeyCombo(K.zero, cmd)
        case .hideFromTerminal: return KeyCombo(K.escape, .shift)
        }
    }
}

public struct ShortcutBinding: Codable, Hashable, Sendable {
    /// nil means the shortcut is disabled.
    public var combo: KeyCombo?
    public init(combo: KeyCombo?) { self.combo = combo }
}

public struct ShortcutSettings: Codable, Hashable, Sendable {
    /// Only actions the user changed are stored; everything else uses its default.
    public var overrides: [String: ShortcutBinding]

    public init(overrides: [String: ShortcutBinding] = [:]) { self.overrides = overrides }

    public func combo(for action: ShortcutAction) -> KeyCombo? {
        if let o = overrides[action.rawValue] { return o.combo }
        return action.defaultCombo
    }

    public func isCustomized(_ action: ShortcutAction) -> Bool {
        guard let o = overrides[action.rawValue] else { return false }
        return o.combo != action.defaultCombo
    }

    public mutating func set(_ combo: KeyCombo?, for action: ShortcutAction) {
        if combo == action.defaultCombo {
            overrides.removeValue(forKey: action.rawValue)
        } else {
            overrides[action.rawValue] = ShortcutBinding(combo: combo)
        }
    }

    public mutating func reset(_ action: ShortcutAction) {
        overrides.removeValue(forKey: action.rawValue)
    }

    public mutating func resetAll() { overrides.removeAll() }

    public mutating func reset(scope: ShortcutScope) {
        for a in ShortcutAction.allCases where a.scope == scope { overrides.removeValue(forKey: a.rawValue) }
    }

    /// The action bound to `combo` among the active scopes. More specific scopes win
    /// (terminal/browser before general before global).
    public func action(for combo: KeyCombo, activeScopes: [ShortcutScope]) -> ShortcutAction? {
        for scope in activeScopes {
            for a in ShortcutAction.allCases where a.scope == scope && self.combo(for: a) == combo {
                return a
            }
        }
        return nil
    }

    public struct Conflict: Hashable, Sendable {
        public var first: ShortcutAction
        public var second: ShortcutAction
        public var combo: KeyCombo
    }

    /// Pairs of actions sharing a key combination in scopes that can be active together.
    public func conflicts() -> [Conflict] {
        var result: [Conflict] = []
        let all = ShortcutAction.allCases
        for (i, a) in all.enumerated() {
            guard let ca = combo(for: a) else { continue }
            for b in all[(i + 1)...] {
                guard let cb = combo(for: b), ca == cb, a.scope.overlaps(b.scope) else { continue }
                result.append(Conflict(first: a, second: b, combo: ca))
            }
        }
        return result
    }

    /// Conflicts that would arise if `combo` were assigned to `action`.
    public func conflicts(assigning combo: KeyCombo, to action: ShortcutAction) -> [ShortcutAction] {
        ShortcutAction.allCases.filter { other in
            other != action && self.combo(for: other) == combo && other.scope.overlaps(action.scope)
        }
    }

    /// Why a combination is a poor choice, or nil if it is fine.
    public static func warning(for combo: KeyCombo, scope: ShortcutScope) -> String? {
        let m = combo.modifiers
        if scope == .global && !combo.isValidGlobal {
            return "Global shortcuts need ⌘, ⌥ or ⌃ (or a function key)."
        }
        if let reserved = reservedBySystem[combo] {
            return "macOS uses this for \(reserved)."
        }
        if scope == .terminal || scope == .general {
            if m == [.control] || m == [.control, .option] {
                return "Programs in the terminal use this key. Inset will take it from the shell."
            }
        }
        if m.isEmpty && scope != .general && !KeyCode.functionKeys.contains(combo.keyCode) {
            return "A key without modifiers would stop you typing it."
        }
        return nil
    }

    public static let reservedBySystem: [KeyCombo: String] = [
        KeyCombo(KeyCode.space, .command): "Spotlight",
        KeyCombo(KeyCode.space, [.command, .option]): "Finder search",
        KeyCombo(KeyCode.space, .control): "switching input sources",
        KeyCombo(KeyCode.space, [.control, .command]): "Emoji & Symbols",
        KeyCombo(KeyCode.tab, .command): "the app switcher",
        KeyCombo(KeyCode.q, .command): "quitting apps",
        KeyCombo(KeyCode.h, .command): "hiding apps",
        KeyCombo(KeyCode.three, [.command, .shift]): "screenshots",
        KeyCombo(KeyCode.four, [.command, .shift]): "screenshots",
        KeyCombo(KeyCode.five, [.command, .shift]): "screenshots",
        KeyCombo(KeyCode.grave, .command): "cycling windows",
        KeyCombo(KeyCode.q, [.command, .control]): "locking the screen",
    ]
}

/// File format for exported shortcuts.
public struct ShortcutBundle: Codable, Sendable {
    public var format: String = "inset.shortcuts"
    public var version: Int = 1
    public var shortcuts: ShortcutSettings
    public init(shortcuts: ShortcutSettings) { self.shortcuts = shortcuts }
}
