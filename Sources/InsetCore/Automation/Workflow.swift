import Foundation

/// Groups blocks in the editor's palette, each with its own colour.
public enum StepCategory: String, CaseIterable, Identifiable, Sendable {
    case browser, terminal, inset, system, flow
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .browser: return "Browser"
        case .terminal: return "Terminal"
        case .inset: return "Inset"
        case .system: return "Mac"
        case .flow: return "Flow"
        }
    }
}

/// What one block does.
public enum StepKind: String, Codable, CaseIterable, Identifiable, Sendable {
    // Browser
    case openWebsite, searchWeb, reloadPage, goBack, closeTab
    // Terminal
    case runCommand, typeText, newTerminalSession, interruptCommand, clearTerminal
    // Inset
    case showInset, hideInset, collapseInset, showBrowser, showTerminal, toggleFocusMode, setAppearance,
         applyPreset, applyBackground
    // Mac
    case openApp, openFile, copyText, showMessage, autoType, playMacro
    // Flow
    case wait, askInput, repeatSteps, ifCondition, runAction, stop

    public var id: String { rawValue }

    public var category: StepCategory {
        switch self {
        case .openWebsite, .searchWeb, .reloadPage, .goBack, .closeTab: return .browser
        case .runCommand, .typeText, .newTerminalSession, .interruptCommand, .clearTerminal: return .terminal
        case .showInset, .hideInset, .collapseInset, .showBrowser, .showTerminal, .toggleFocusMode, .setAppearance,
             .applyPreset, .applyBackground: return .inset
        case .openApp, .openFile, .copyText, .showMessage, .autoType, .playMacro: return .system
        case .wait, .askInput, .repeatSteps, .ifCondition, .runAction, .stop: return .flow
        }
    }

    public var title: String {
        switch self {
        case .openWebsite: return "Open Website"
        case .searchWeb: return "Search the Web"
        case .reloadPage: return "Reload Page"
        case .goBack: return "Go Back"
        case .closeTab: return "Close Tab"
        case .runCommand: return "Run Command"
        case .typeText: return "Type in Terminal"
        case .newTerminalSession: return "New Terminal Session"
        case .interruptCommand: return "Stop Running Command (⌃C)"
        case .clearTerminal: return "Clear Terminal"
        case .showInset: return "Show Inset"
        case .hideInset: return "Hide Inset"
        case .collapseInset: return "Collapse Inset"
        case .showBrowser: return "Switch to Browser"
        case .showTerminal: return "Switch to Terminal"
        case .toggleFocusMode: return "Toggle Focus Mode"
        case .setAppearance: return "Set Light or Dark"
        case .applyPreset: return "Apply Theme Preset"
        case .applyBackground: return "Apply Background"
        case .openApp: return "Open App"
        case .openFile: return "Open File or Folder"
        case .copyText: return "Copy Text"
        case .showMessage: return "Show Message"
        case .autoType: return "Auto-Type Text"
        case .playMacro: return "Play Macro"
        case .wait: return "Wait"
        case .askInput: return "Ask for Text"
        case .repeatSteps: return "Repeat"
        case .ifCondition: return "If"
        case .runAction: return "Run Another Action"
        case .stop: return "Stop"
        }
    }

    public var symbol: String {
        switch self {
        case .openWebsite: return "globe"
        case .searchWeb: return "magnifyingglass"
        case .reloadPage: return "arrow.clockwise"
        case .goBack: return "chevron.left"
        case .closeTab: return "xmark.square"
        case .runCommand: return "terminal"
        case .typeText: return "keyboard"
        case .newTerminalSession: return "plus.rectangle"
        case .interruptCommand: return "stop.circle"
        case .clearTerminal: return "clear"
        case .showInset: return "rectangle.righthalf.inset.filled"
        case .hideInset: return "eye.slash"
        case .collapseInset: return "rectangle.compress.vertical"
        case .showBrowser: return "globe"
        case .showTerminal: return "terminal"
        case .toggleFocusMode: return "arrow.up.left.and.arrow.down.right"
        case .setAppearance: return "circle.lefthalf.filled"
        case .applyPreset: return "paintpalette"
        case .applyBackground: return "photo"
        case .openApp: return "app.badge"
        case .openFile: return "folder"
        case .copyText: return "doc.on.clipboard"
        case .showMessage: return "text.bubble"
        case .autoType: return "keyboard.badge.ellipsis"
        case .playMacro: return "record.circle"
        case .wait: return "hourglass"
        case .askInput: return "character.cursor.ibeam"
        case .repeatSteps: return "repeat"
        case .ifCondition: return "arrow.triangle.branch"
        case .runAction: return "play.square.stack"
        case .stop: return "stop.fill"
        }
    }

    public var help: String {
        switch self {
        case .openWebsite: return "Opens an address in Inset's browser."
        case .searchWeb: return "Searches with your default engine (or one you pick)."
        case .reloadPage: return "Reloads the current tab."
        case .goBack: return "Goes back in the current tab."
        case .closeTab: return "Closes the current tab."
        case .runCommand: return "Types a command into a terminal session and presses Return."
        case .typeText: return "Types text into the terminal without running it."
        case .newTerminalSession: return "Opens a new session, optionally in a folder."
        case .interruptCommand: return "Sends Control-C to the running program."
        case .clearTerminal: return "Clears the terminal's scrollback."
        case .showInset, .hideInset, .collapseInset: return "Controls the panel."
        case .showBrowser, .showTerminal: return "Switches section."
        case .toggleFocusMode: return "Hides or shows most of the interface."
        case .setAppearance: return "Follow the system, or force light or dark."
        case .applyPreset: return "Applies a built-in or saved look."
        case .applyBackground: return "Uses a saved custom background (or the theme's)."
        case .openApp: return "Opens a Mac app by name, like Notes."
        case .openFile: return "Opens a file or folder with its usual app."
        case .copyText: return "Puts text on the clipboard."
        case .showMessage: return "Shows a short message in Inset."
        case .autoType: return "Types text into the frontmost app at a natural human pace."
        case .playMacro: return "Replays one of your recorded macros."
        case .wait: return "Pauses before the next step."
        case .askInput: return "Asks you for text; use it later as {input}."
        case .repeatSteps: return "Runs the steps inside several times."
        case .ifCondition: return "Runs the steps inside only when something is true."
        case .runAction: return "Runs one of your other actions."
        case .stop: return "Ends the action here."
        }
    }

    /// Blocks that contain other blocks.
    public var isContainer: Bool { self == .repeatSteps || self == .ifCondition }

    public static func kinds(in category: StepCategory) -> [StepKind] {
        allCases.filter { $0.category == category }
    }
}

public enum OpenTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case newTab, currentTab, privateTab
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .newTab: return "a new tab"
        case .currentTab: return "the current tab"
        case .privateTab: return "a private tab"
        }
    }
}

public enum SessionTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case current, newSession
    public var id: String { rawValue }
    public var title: String { self == .current ? "the current session" : "a new session" }
}

public enum ConditionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case inputContains, clipboardContains, pageAddressContains, inBrowser, inTerminal, insetVisible, darkMode
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .inputContains: return "the text I typed contains"
        case .clipboardContains: return "the clipboard contains"
        case .pageAddressContains: return "the page address contains"
        case .inBrowser: return "the browser is showing"
        case .inTerminal: return "the terminal is showing"
        case .insetVisible: return "Inset is open"
        case .darkMode: return "dark mode is on"
        }
    }
    public var needsText: Bool {
        self == .inputContains || self == .clipboardContains || self == .pageAddressContains
    }
}

/// One block. Fields are generic so the file format stays stable as blocks are added;
/// each kind documents which ones it uses.
public struct WorkflowStep: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: StepKind
    public var enabled: Bool
    /// Address, query, command, message, path, app name, prompt or condition text.
    public var text: String
    /// Secondary choice: engine id, preset id, background id, action id, appearance mode.
    public var choice: String
    /// Seconds (wait), count (repeat), timeout (run command).
    public var number: Double
    /// Open target, session target or condition kind.
    public var option: String
    /// Wait for the command to finish / press Return after typing / negate condition.
    public var flag: Bool
    public var children: [WorkflowStep]
    /// "Otherwise" branch of an If block.
    public var otherwise: [WorkflowStep]

    public init(id: UUID = UUID(), kind: StepKind, enabled: Bool = true, text: String = "", choice: String = "",
                number: Double? = nil, option: String? = nil, flag: Bool? = nil,
                children: [WorkflowStep] = [], otherwise: [WorkflowStep] = []) {
        self.id = id
        self.kind = kind
        self.enabled = enabled
        self.text = text
        self.choice = choice
        self.number = number ?? WorkflowStep.defaultNumber(kind)
        self.option = option ?? WorkflowStep.defaultOption(kind)
        self.flag = flag ?? (kind == .typeText ? false : false)
        self.children = children
        self.otherwise = otherwise
    }

    static func defaultNumber(_ k: StepKind) -> Double {
        switch k {
        case .wait: return 1
        case .repeatSteps: return 3
        case .runCommand: return 0
        default: return 0
        }
    }

    static func defaultOption(_ k: StepKind) -> String {
        switch k {
        case .openWebsite, .searchWeb: return OpenTarget.newTab.rawValue
        case .runCommand, .typeText: return SessionTarget.current.rawValue
        case .ifCondition: return ConditionKind.clipboardContains.rawValue
        case .setAppearance: return "system"
        default: return ""
        }
    }

    public var openTarget: OpenTarget { OpenTarget(rawValue: option) ?? .newTab }
    public var sessionTarget: SessionTarget { SessionTarget(rawValue: option) ?? .current }
    public var condition: ConditionKind { ConditionKind(rawValue: option) ?? .clipboardContains }

    /// One-line description used in lists and confirmation prompts.
    public var summary: String {
        switch kind {
        case .openWebsite: return "Open \(text.isEmpty ? "…" : text) in \(openTarget.title)"
        case .searchWeb: return "Search for \(text.isEmpty ? "…" : "“\(text)”")"
        case .runCommand: return "Run: \(text)"
        case .typeText: return "Type: \(text)"
        case .newTerminalSession: return text.isEmpty ? "New terminal session" : "New session in \(text)"
        case .openApp: return "Open \(text)"
        case .openFile: return "Open \(text)"
        case .copyText: return "Copy “\(text)”"
        case .showMessage: return "Show “\(text)”"
        case .autoType: return "Type “\(text.prefix(40))”"
        case .wait: return "Wait \(Int(number)) s"
        case .repeatSteps: return "Repeat \(Int(number)) times"
        case .ifCondition: return "If \(condition.title)\(condition.needsText ? " “\(text)”" : "")"
        case .askInput: return "Ask: \(text)"
        default: return kind.title
        }
    }
}

public struct Workflow: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var color: RGBA
    public var shortcut: KeyCombo?
    /// Shortcut works from any app (true) or only while Inset is focused.
    public var global: Bool
    public var showInPalette: Bool
    public var showInMenuBar: Bool
    public var steps: [WorkflowStep]
    /// Imported actions must be reviewed before their first run.
    public var needsReview: Bool
    /// Run without revealing or focusing the panel: commands run and tabs open
    /// silently, and the view the user is looking at is left undisturbed.
    /// Optional so older files still decode; nil means off.
    public var quiet: Bool?

    public init(id: UUID = UUID(), name: String = "New Action", symbol: String = "bolt", color: RGBA = RGBA(hex: 0xF07418),
                shortcut: KeyCombo? = nil, global: Bool = false, showInPalette: Bool = true, showInMenuBar: Bool = false,
                steps: [WorkflowStep] = [], needsReview: Bool = false, quiet: Bool = false) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.color = color
        self.shortcut = shortcut
        self.global = global
        self.showInPalette = showInPalette
        self.showInMenuBar = showInMenuBar
        self.steps = steps
        self.needsReview = needsReview
        self.quiet = quiet ? true : nil
    }

    /// Whether this action runs in the background (no panel reveal, no focus steal).
    public var runsQuietly: Bool { quiet ?? false }

    /// Every step, depth first (including those inside Repeat / If blocks).
    public var allSteps: [WorkflowStep] { WorkflowTree.flatten(steps) }

    /// Things worth showing someone before running an action they didn't write.
    public var sensitiveSummary: [String] {
        allSteps.filter { [.runCommand, .typeText, .openApp, .openFile, .openWebsite, .autoType, .playMacro].contains($0.kind) }.map(\.summary)
    }

    // MARK: Templates

    public static var templates: [(String, Workflow)] {
        [
            ("Blank", Workflow(name: "New Action")),
            ("Open my websites", Workflow(name: "Morning Sites", symbol: "sun.max", steps: [
                WorkflowStep(kind: .showBrowser),
                WorkflowStep(kind: .openWebsite, text: "news.ycombinator.com"),
                WorkflowStep(kind: .openWebsite, text: "github.com"),
            ])),
            ("Run a command in a new session", Workflow(name: "Update Homebrew", symbol: "terminal", color: RGBA(hex: 0x3CCFA6), steps: [
                WorkflowStep(kind: .showTerminal),
                WorkflowStep(kind: .runCommand, text: "brew update && brew upgrade", option: SessionTarget.newSession.rawValue),
            ])),
            ("Search what I type", Workflow(name: "Quick Search", symbol: "magnifyingglass", color: RGBA(hex: 0x3E9BE0), steps: [
                WorkflowStep(kind: .askInput, text: "Search for"),
                WorkflowStep(kind: .searchWeb, text: "{input}"),
            ])),
            ("Search the clipboard", Workflow(name: "Search Clipboard", symbol: "doc.on.clipboard", color: RGBA(hex: 0x9C94FF), steps: [
                WorkflowStep(kind: .ifCondition, text: "", option: ConditionKind.clipboardContains.rawValue,
                             children: [WorkflowStep(kind: .searchWeb, text: "{clipboard}")],
                             otherwise: [WorkflowStep(kind: .showMessage, text: "The clipboard is empty")]),
            ])),
        ]
    }
}

public struct WorkflowBundle: Codable, Sendable {
    public var format: String = "inset.actions"
    public var version: Int = 1
    public var workflows: [Workflow]
    public init(workflows: [Workflow]) { self.workflows = workflows }
}

// MARK: - Tree editing

/// Editing helpers for nested blocks. Every operation finds a step by id at any depth.
public enum WorkflowTree {
    public static func flatten(_ steps: [WorkflowStep]) -> [WorkflowStep] {
        steps.flatMap { [$0] + flatten($0.children) + flatten($0.otherwise) }
    }

    public static func find(_ id: UUID, in steps: [WorkflowStep]) -> WorkflowStep? {
        flatten(steps).first { $0.id == id }
    }

    /// Applies `body` to the list that contains `id` (at any depth). Returns true if found.
    @discardableResult
    static func withContainingList(_ id: UUID, in steps: inout [WorkflowStep],
                                   _ body: (inout [WorkflowStep], Int) -> Void) -> Bool {
        if let i = steps.firstIndex(where: { $0.id == id }) {
            body(&steps, i)
            return true
        }
        for i in steps.indices {
            if withContainingList(id, in: &steps[i].children, body) { return true }
            if withContainingList(id, in: &steps[i].otherwise, body) { return true }
        }
        return false
    }

    public static func update(_ id: UUID, in steps: inout [WorkflowStep], _ body: (inout WorkflowStep) -> Void) {
        withContainingList(id, in: &steps) { list, i in body(&list[i]) }
    }

    public static func remove(_ id: UUID, in steps: inout [WorkflowStep]) {
        withContainingList(id, in: &steps) { list, i in list.remove(at: i) }
    }

    public static func move(_ id: UUID, by delta: Int, in steps: inout [WorkflowStep]) {
        withContainingList(id, in: &steps) { list, i in
            let j = i + delta
            guard list.indices.contains(j) else { return }
            list.swapAt(i, j)
        }
    }

    /// Moves `id` to just before `target`, if both are in the same list.
    public static func move(_ id: UUID, before target: UUID, in steps: inout [WorkflowStep]) {
        guard id != target else { return }
        withContainingList(id, in: &steps) { list, i in
            guard let t = list.firstIndex(where: { $0.id == target }) else { return }
            let s = list.remove(at: i)
            let to = list.firstIndex(where: { $0.id == target }) ?? t
            list.insert(s, at: to)
        }
    }

    @discardableResult
    public static func duplicate(_ id: UUID, in steps: inout [WorkflowStep]) -> UUID? {
        var newID: UUID?
        withContainingList(id, in: &steps) { list, i in
            let copy = reidentified(list[i])
            newID = copy.id
            list.insert(copy, at: i + 1)
        }
        return newID
    }

    /// A deep copy with fresh ids.
    public static func reidentified(_ s: WorkflowStep) -> WorkflowStep {
        var c = s
        c.id = UUID()
        c.children = s.children.map(reidentified)
        c.otherwise = s.otherwise.map(reidentified)
        return c
    }

    /// Takes a step out of its Repeat/If block and puts it right after that block.
    public static func moveOut(_ id: UUID, in steps: inout [WorkflowStep]) {
        guard let parent = parentID(of: id, in: steps), let step = find(id, in: steps) else { return }
        remove(id, in: &steps)
        withContainingList(parent, in: &steps) { list, i in list.insert(step, at: i + 1) }
    }

    /// Puts a step inside the block directly above it (when that block is a container).
    public static func moveIntoPrevious(_ id: UUID, in steps: inout [WorkflowStep]) {
        withContainingList(id, in: &steps) { list, i in
            guard i > 0, list[i - 1].kind.isContainer else { return }
            let s = list.remove(at: i)
            list[i - 1].children.append(s)
        }
    }

    public static func parentID(of id: UUID, in steps: [WorkflowStep]) -> UUID? {
        for s in steps {
            if s.children.contains(where: { $0.id == id }) || s.otherwise.contains(where: { $0.id == id }) { return s.id }
            if let p = parentID(of: id, in: s.children) ?? parentID(of: id, in: s.otherwise) { return p }
        }
        return nil
    }

    public static func depth(of id: UUID, in steps: [WorkflowStep]) -> Int {
        var d = 0
        var current = id
        while let p = parentID(of: current, in: steps) { d += 1; current = p }
        return d
    }
}

// MARK: - Text variables

/// Replaces {input}, {clipboard}, {url}, {title}, {date}, {time} in step text.
public enum WorkflowTemplate {
    public static let variables: [(String, String)] = [
        ("{input}", "text from the last Ask for Text block"),
        ("{clipboard}", "what's on the clipboard"),
        ("{url}", "the current page address"),
        ("{title}", "the current page title"),
        ("{date}", "today's date (2026-12-03)"),
        ("{time}", "the time (14:05)"),
    ]

    public static func expand(_ text: String, values: [String: String], now: Date = Date()) -> String {
        guard text.contains("{") else { return text }
        var out = text
        var all = values
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = "yyyy-MM-dd"
        all["date"] = all["date"] ?? d.string(from: now)
        d.dateFormat = "HH:mm"
        all["time"] = all["time"] ?? d.string(from: now)
        for (k, v) in all { out = out.replacingOccurrences(of: "{\(k)}", with: v) }
        return out
    }

    /// Quotes text for safe use as a single shell word (used for {…} values in commands).
    public static func shellQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Actions stored in the configuration.
public struct WorkflowSettings: Codable, Hashable, Sendable {
    public var workflows: [Workflow] = []
    public init() {}

    /// Shortcut clashes with built-in shortcuts or other actions.
    public func conflicts(for workflow: Workflow, shortcuts: ShortcutSettings) -> [String] {
        guard let combo = workflow.shortcut else { return [] }
        var out: [String] = []
        let scope: ShortcutScope = workflow.global ? .global : .general
        for a in ShortcutAction.allCases where shortcuts.combo(for: a) == combo && a.scope.overlaps(scope) {
            out.append(a.title)
        }
        for w in workflows where w.id != workflow.id && w.shortcut == combo {
            out.append(w.name)
        }
        return out
    }
}
