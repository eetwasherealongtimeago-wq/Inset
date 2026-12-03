import Foundation

// MARK: - General

public enum AppSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case browser, terminal
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum StartSection: String, Codable, CaseIterable, Identifiable, Sendable {
    case last, browser, terminal
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .last: return "Last Used"
        case .browser: return "Browser"
        case .terminal: return "Terminal"
        }
    }
}

public struct GeneralSettings: Codable, Hashable, Sendable {
    public var showMenuBarIcon = true
    public var showDockIcon = false
    public var launchAtLogin = false
    /// Closing the last window keeps Inset running in the background.
    public var runInBackground = true
    public var restoreSessions = true
    public var startSection: StartSection = .last
    public var confirmQuitWithActiveWork = true
    public var hasCompletedSetup = false

    public init() {}
}

// MARK: - Panel

public enum DockEdge: String, Codable, CaseIterable, Identifiable, Sendable {
    case left, right, top, bottom, floating
    public var id: String { rawValue }
    public var title: String { self == .floating ? "Floating" : rawValue.capitalized }
}

public enum PanelAnimationStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case slide, grow, fade, drop, none
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .slide: return "Slide"
        case .grow: return "Grow"
        case .fade: return "Fade"
        case .drop: return "Drop"
        case .none: return "None"
        }
    }
}

public enum UnfocusedBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case stayExpanded, hide, collapse, dim
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .stayExpanded: return "Stay Open"
        case .hide: return "Hide"
        case .collapse: return "Collapse"
        case .dim: return "Fade"
        }
    }
}

public enum CollapsedStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case pill, handle, icon
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum DisplayTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case pointer, main, all
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .pointer: return "Display with Pointer"
        case .main: return "Main Display"
        case .all: return "Any Display"
        }
    }
}

public struct CollapsedSettings: Codable, Hashable, Sendable {
    public var style: CollapsedStyle = .pill
    /// Edge the indicator sits on; `.floating` keeps it where it was dragged.
    public var edge: DockEdge = .right
    /// Position along the edge, 0...1.
    public var position = 0.5
    public var length = 84.0
    public var thickness = 10.0
    public var opacity = 0.9
    public var showStatus = true
    public var expandOnHover = false
    public var hoverDelay = 0.35
    public var freeOrigin: StoredRect?
    public init() {}
}

public struct EdgeActivationSettings: Codable, Hashable, Sendable {
    public var enabled = false
    public var edge: DockEdge = .right
    /// Fraction of the edge (centred) that reacts.
    public var activationLength = 0.6
    public var dwell = 0.3
    /// Distance from the edge in points that counts as "at the edge".
    public var sensitivity = 2.0
    public var display: DisplayTarget = .all
    public var cooldown = 0.8
    public init() {}
}

public struct PanelSettings: Codable, Hashable, Sendable {
    public var dock: DockEdge = .right
    /// Width when docked left/right or floating; height fraction when docked left/right.
    public var width = 560.0
    public var heightFraction = 0.9
    /// Size when docked top/bottom.
    public var horizontalWidthFraction = 0.6
    public var horizontalHeight = 460.0
    public var freeFrame: StoredRect?
    public var separateSectionSizes = false
    public var terminalWidth = 640.0
    public var terminalHeightFraction = 0.6
    public var minWidth = 360.0
    public var minHeight = 320.0
    public var maxWidth = 0.0   // 0 = screen width
    public var maxHeight = 0.0  // 0 = screen height
    public var margin = 10.0
    public var snapToEdges = true
    public var alwaysOnTop = true
    public var allSpaces = true
    public var overFullScreen = true
    public var display: DisplayTarget = .pointer
    public var unfocused: UnfocusedBehavior = .hide
    public var unfocusedDelay = 0.0
    public var dimOpacity = 0.5
    public var escapeHides = true
    public var collapsed = CollapsedSettings()
    public var edgeActivation = EdgeActivationSettings()
    public var animations = true
    public var animationDuration = 0.28
    public var showAnimation: PanelAnimationStyle = .slide
    public init() {}
}

// MARK: - Interface

public enum RailPosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case left, right, top, bottom, hover, hidden
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .hover: return "Show on Hover"
        case .hidden: return "Hidden"
        default: return rawValue.capitalized
        }
    }
}

public enum LayoutDensity: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact, comfortable, spacious
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var factor: Double {
        switch self { case .compact: return 0.78; case .comfortable: return 1; case .spacious: return 1.25 }
    }
}

public enum FontWeightSetting: String, Codable, CaseIterable, Identifiable, Sendable {
    case light, regular, medium, semibold
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct TypographySettings: Codable, Hashable, Sendable {
    /// Empty = system font.
    public var interfaceFont = ""
    public var fontSize = 13.0
    public var fontWeight: FontWeightSetting = .regular
    public var letterSpacing = 0.0
    public var scale = 1.0
    public var iconSize = 14.0
    public var buttonSize = 28.0
    public var density: LayoutDensity = .comfortable
    public var padding = 1.0
    public var spacing = 1.0
    public var animationSpeed = 1.0
    public init() {}
}

public struct InterfaceSettings: Codable, Hashable, Sendable {
    public var railPosition: RailPosition = .left
    public var autoFocusMode = true
    public var autoFocusWidth = 400.0
    public var commandPalette = true
    public var tooltips = true
    public init() {}
}

// MARK: - Appearance

public struct AppearanceSettings: Codable, Hashable, Sendable {
    public var mode: AppearanceMode = .system
    /// The preset the current profiles came from (nil once edited).
    public var presetID: String? = BuiltInPresets.defaultID
    public var light: ThemeProfile = BuiltInPresets.inset.light
    public var dark: ThemeProfile = BuiltInPresets.inset.dark
    public var customPresets: [AppearancePreset] = []
    /// The background library (Settings → Background).
    public var savedBackgrounds: [CustomBackground] = []
    public var typography = TypographySettings()
    public init() {}

    public func profile(dark isDark: Bool) -> ThemeProfile { isDark ? dark : light }

    public mutating func apply(_ preset: AppearancePreset) {
        light = preset.light
        dark = preset.dark
        presetID = preset.id
    }

    public var allPresets: [AppearancePreset] { BuiltInPresets.all + customPresets }
}

// MARK: - Browser

public struct SearchEngineSpec: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Typed before a query to search this engine ("g swift" searches Google).
    public var keyword: String
    /// URL with %s where the query goes.
    public var template: String
    /// Optional suggestion endpoint returning OpenSearch JSON (["q", ["s1", ...]]).
    public var suggestTemplate: String?
    public var builtIn: Bool

    public init(id: String = UUID().uuidString, name: String, keyword: String, template: String,
                suggestTemplate: String? = nil, builtIn: Bool = false) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.template = template
        self.suggestTemplate = suggestTemplate
        self.builtIn = builtIn
    }

    public func searchURL(for query: String) -> URL? {
        SearchEngineSpec.fill(template, query)
    }

    public func suggestURL(for query: String) -> URL? {
        suggestTemplate.flatMap { SearchEngineSpec.fill($0, query) }
    }

    static func fill(_ template: String, _ query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
    }

    public static let builtIns: [SearchEngineSpec] = [
        SearchEngineSpec(id: "duckduckgo", name: "DuckDuckGo", keyword: "d", template: "https://duckduckgo.com/?q=%s",
                         suggestTemplate: "https://duckduckgo.com/ac/?q=%s&type=list", builtIn: true),
        SearchEngineSpec(id: "google", name: "Google", keyword: "g", template: "https://www.google.com/search?q=%s",
                         suggestTemplate: "https://suggestqueries.google.com/complete/search?client=firefox&q=%s", builtIn: true),
        SearchEngineSpec(id: "bing", name: "Bing", keyword: "b", template: "https://www.bing.com/search?q=%s",
                         suggestTemplate: "https://api.bing.com/osjson.aspx?query=%s", builtIn: true),
        SearchEngineSpec(id: "startpage", name: "Startpage", keyword: "sp", template: "https://www.startpage.com/sp/search?query=%s", builtIn: true),
        SearchEngineSpec(id: "ecosia", name: "Ecosia", keyword: "e", template: "https://www.ecosia.org/search?q=%s", builtIn: true),
        SearchEngineSpec(id: "kagi", name: "Kagi", keyword: "k", template: "https://kagi.com/search?q=%s", builtIn: true),
        SearchEngineSpec(id: "wikipedia", name: "Wikipedia", keyword: "w", template: "https://en.wikipedia.org/w/index.php?search=%s", builtIn: true),
        SearchEngineSpec(id: "github", name: "GitHub", keyword: "gh", template: "https://github.com/search?q=%s", builtIn: true),
    ]
}

public struct SearchAssistSettings: Codable, Hashable, Sendable {
    public var enabled = true
    public var history = true
    public var bookmarks = true
    public var openTabs = true
    public var recentSearches = true
    /// Ask the search engine for suggestions over the network. Off by default:
    /// only the typed text is sent, never history, bookmarks or terminal data.
    public var remote = false
    public var domainCompletion = true
    public var inlineAutocomplete = true
    public var keywordShortcuts = true
    public var maxCount = 7
    public init() {}
}

public enum TabLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case horizontal, vertical, compact, hidden
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum ToolbarItemKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case back, forward, reload, home, bookmark, bookmarks, history, downloads, newTab, copyLink, zoom
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .back: return "Back"
        case .forward: return "Forward"
        case .reload: return "Reload / Stop"
        case .home: return "New Tab Page"
        case .bookmark: return "Bookmark Page"
        case .bookmarks: return "Bookmarks"
        case .history: return "History"
        case .downloads: return "Downloads"
        case .newTab: return "New Tab"
        case .copyLink: return "Copy Address"
        case .zoom: return "Page Zoom"
        }
    }
}

public enum ToolbarVisibility: String, Codable, CaseIterable, Identifiable, Sendable {
    case always, hover, menu
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .always: return "Always"
        case .hover: return "On Hover"
        case .menu: return "In Menu"
        }
    }
}

public struct ToolbarItemConfig: Codable, Hashable, Identifiable, Sendable {
    public var kind: ToolbarItemKind
    public var visibility: ToolbarVisibility
    public var id: String { kind.rawValue }
    public init(_ kind: ToolbarItemKind, _ visibility: ToolbarVisibility) {
        self.kind = kind
        self.visibility = visibility
    }

    public static let defaults: [ToolbarItemConfig] = [
        .init(.back, .always), .init(.forward, .always), .init(.reload, .always),
        .init(.bookmark, .hover), .init(.downloads, .menu), .init(.bookmarks, .menu), .init(.history, .menu),
        .init(.newTab, .menu), .init(.copyLink, .menu), .init(.home, .menu), .init(.zoom, .menu),
    ]
}

public struct WebShortcut: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public init(id: UUID = UUID(), title: String, url: URL) {
        self.id = id
        self.title = title
        self.url = url
    }
}

public enum ShortcutLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case row, grid
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct NewTabSettings: Codable, Hashable, Sendable {
    public var searchField = true
    /// Fraction of the page width (capped at `maxWidth`).
    public var widthFraction = 0.7
    public var maxWidth = 560.0
    public var height = 46.0
    /// Vertical position of the field, 0 (top) ... 1 (bottom).
    public var verticalPosition = 0.4
    public var showShortcuts = true
    public var shortcutLayout: ShortcutLayout = .row
    public var shortcuts: [WebShortcut] = []
    public var hideAddressBar = true
    public init() {}
}

public enum WebsiteAppearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case matchInset, light, dark
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .matchInset: return "Match Inset"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum PermissionDecision: String, Codable, CaseIterable, Identifiable, Sendable {
    case ask, allow, deny
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct SitePermissions: Codable, Hashable, Sendable {
    public var camera: PermissionDecision = .ask
    public var microphone: PermissionDecision = .ask
    public init() {}
}

public struct BrowserSettings: Codable, Hashable, Sendable {
    public var engines: [SearchEngineSpec] = SearchEngineSpec.builtIns
    public var defaultEngineID = "duckduckgo"
    public var searchAssist = SearchAssistSettings()
    public var tabLayout: TabLayout = .horizontal
    public var hideSingleTab = true
    public var verticalTabWidth = 190.0
    public var toolbar: [ToolbarItemConfig] = ToolbarItemConfig.defaults
    public var newTab = NewTabSettings()
    /// Empty = the new tab page.
    public var homePage = ""
    public var defaultZoom = 1.0
    public var websiteAppearance: WebsiteAppearance = .matchInset
    public var contentCornerRadius = 10.0
    public var contentMargin = 6.0
    /// Empty = ~/Downloads.
    public var downloadsFolder = ""
    public var askWhereToSave = false
    public var restoreTabs = true
    public var blockPopups = true
    public var sitePermissions: [String: SitePermissions] = [:]
    public var recordHistory = true
    public var historyLimit = 5000
    public init() {}

    public var defaultEngine: SearchEngineSpec {
        engines.first { $0.id == defaultEngineID } ?? engines.first ?? SearchEngineSpec.builtIns[0]
    }

    public func permissions(for host: String) -> SitePermissions {
        sitePermissions[host.lowercased()] ?? SitePermissions()
    }
}

// MARK: - Terminal

public enum TerminalCursorStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case application, block, bar, underline
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .application: return "Program Default"
        case .block: return "Block"
        case .bar: return "Bar"
        case .underline: return "Underline"
        }
    }
}

public enum StartDirectory: String, Codable, CaseIterable, Identifiable, Sendable {
    case home, inherit, custom
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .home: return "Home Folder"
        case .inherit: return "Current Session's Folder"
        case .custom: return "Custom Folder"
        }
    }
}

public struct TerminalSettings: Codable, Hashable, Sendable {
    /// Empty = the login shell from the user database.
    public var shellPath = ""
    public var startDirectory: StartDirectory = .inherit
    public var customDirectory = ""
    /// Empty = the system monospaced font.
    public var fontName = ""
    public var fontSize = 12.5
    public var lineHeight = 1.15
    public var lightScheme = "inset-light"
    public var darkScheme = "inset-dark"
    public var cursorStyle: TerminalCursorStyle = .application
    public var cursorBlink = true
    public var scrollback = 10_000
    public var optionAsMeta = false
    /// Escape goes to the shell instead of hiding the panel.
    public var escapeToShell = true
    public var confirmMultilinePaste = true
    public var restoreSessions = true
    public var confirmCloseRunning = true
    public var statusIndicators = true
    public var copyOnSelect = false
    public init() {}
}

// MARK: - Performance

public enum PerformanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case batterySaver, balanced, highQuality, custom
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .batterySaver: return "Battery Saver"
        case .balanced: return "Balanced"
        case .highQuality: return "High Quality"
        case .custom: return "Custom"
        }
    }
}

public enum FrameRateSetting: String, Codable, CaseIterable, Identifiable, Sendable {
    case fps15, fps30, fps60, adaptive, off
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fps15: return "15 FPS"
        case .fps30: return "30 FPS"
        case .fps60: return "60 FPS"
        case .adaptive: return "Adaptive"
        case .off: return "Off (Static)"
        }
    }
}

public enum MotionPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, reduce, full
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .system: return "Follow System"
        case .reduce: return "Always Reduce"
        case .full: return "Full Motion"
        }
    }
}

public struct PerformanceSettings: Codable, Hashable, Sendable {
    public var mode: PerformanceMode = .balanced
    // Used when mode == .custom.
    public var frameRate: FrameRateSetting = .adaptive
    /// Resolution of the ambient layer relative to the panel (it is soft, so less is invisible).
    public var renderScale = 0.5
    public var animateBehindWebsites = false
    public var suspendTabs = true
    public var suspendAfterMinutes = 30.0
    public var suspendOnMemoryPressure = true
    public var collapsedAnimations = false
    public var motion: MotionPreference = .system
    public init() {}

    /// The values a mode implies (custom uses the stored ones).
    public var effective: PerformanceSettings {
        var e = self
        switch mode {
        case .batterySaver:
            e.frameRate = .fps15; e.renderScale = 0.35; e.animateBehindWebsites = false
            e.suspendTabs = true; e.suspendAfterMinutes = 10; e.suspendOnMemoryPressure = true; e.collapsedAnimations = false
        case .balanced:
            e.frameRate = .adaptive; e.renderScale = 0.5; e.animateBehindWebsites = false
            e.suspendTabs = true; e.suspendAfterMinutes = 30; e.suspendOnMemoryPressure = true; e.collapsedAnimations = false
        case .highQuality:
            e.frameRate = .fps60; e.renderScale = 1.0; e.animateBehindWebsites = true
            e.suspendTabs = true; e.suspendAfterMinutes = 120; e.suspendOnMemoryPressure = true; e.collapsedAnimations = true
        case .custom:
            break
        }
        return e
    }

    /// Frames per second for the ambient layer, given the power situation.
    public func framesPerSecond(onBattery: Bool, lowPower: Bool, thermalPressure: Bool) -> Int {
        switch effective.frameRate {
        case .fps15: return 15
        case .fps30: return 30
        case .fps60: return 60
        case .off: return 0
        case .adaptive:
            if thermalPressure || lowPower { return 0 }
            return onBattery ? 15 : 30
        }
    }
}

// MARK: - Advanced

public struct AdvancedSettings: Codable, Hashable, Sendable {
    public var logging = false
    /// Look for a newer release on GitHub about once a day.
    public var checkForUpdates = true
    public init() {}
}

// MARK: - Root

public struct InsetConfiguration: Codable, Hashable, Sendable {
    public var version = 1
    public var general = GeneralSettings()
    public var panel = PanelSettings()
    public var interface = InterfaceSettings()
    public var appearance = AppearanceSettings()
    public var browser = BrowserSettings()
    public var terminal = TerminalSettings()
    public var shortcuts = ShortcutSettings()
    public var actions = WorkflowSettings()
    public var macros = MacroSettings()
    public var performance = PerformanceSettings()
    public var advanced = AdvancedSettings()
    public init() {}

    public enum Category: String, CaseIterable, Identifiable, Sendable {
        case general, panel, appearance, background, browser, terminal, shortcuts, macros, actions, performance, advanced
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .shortcuts: return "Keyboard Shortcuts"
            case .macros: return "Macros & Typing"
            default: return rawValue.capitalized
            }
        }
    }

    public mutating func reset(_ category: Category) {
        let d = InsetConfiguration()
        switch category {
        case .general: general = d.general
        case .panel: panel = d.panel
        case .appearance: appearance = d.appearance; interface = d.interface
        case .browser: browser = d.browser
        case .terminal: terminal = d.terminal
        case .shortcuts: shortcuts = d.shortcuts
        case .actions: actions = d.actions
        case .macros: macros = d.macros
        case .background:
            appearance.light.background = nil
            appearance.dark.background = nil
        case .performance: performance = d.performance
        case .advanced: advanced = d.advanced
        }
    }

    /// Fixes combinations that would make Inset impossible to reopen.
    /// Returns a description of each change made.
    @discardableResult
    public mutating func enforceReachability() -> [String] {
        var notes: [String] = []
        let hasGlobal = shortcuts.combo(for: .toggleInset).map(\.isValidGlobal) ?? false
        if !general.showMenuBarIcon && !general.showDockIcon && !hasGlobal {
            general.showMenuBarIcon = true
            notes.append("The menu bar icon was turned back on because there would be no other way to open Inset.")
        }
        return notes
    }

    public static func load(from data: Data) throws -> InsetConfiguration {
        var c = try ConfigCoder.decode(InsetConfiguration.self, from: data, defaults: InsetConfiguration())
        c.enforceReachability()
        return c
    }
}
