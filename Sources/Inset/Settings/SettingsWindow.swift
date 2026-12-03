import AppKit
import Combine
import InsetCore
import SwiftUI

/// The Settings window. Changes apply immediately to the panel behind it.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private unowned let model: AppModel
    let navigation = SettingsNavigation()
    private var cancellables = Set<AnyCancellable>()

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    func show(category: InsetConfiguration.Category? = nil) {
        if let category { navigation.category = category; navigation.query = "" }
        let w = window ?? makeWindow()
        window = w
        w.level = model.settings.config.panel.alwaysOnTop ? .floating : .normal
        w.appearance = model.theme.nsAppearance
        NSApp.activate(ignoringOtherApps: true)
        if !w.isVisible {
            // Place it beside the panel when possible, so live changes are visible.
            if let panel = model.panel?.panel, panel.isVisible, let screen = panel.screen {
                let vf = screen.visibleFrame
                var f = w.frame
                let leftSpace = panel.frame.minX - vf.minX
                let rightSpace = vf.maxX - panel.frame.maxX
                if leftSpace >= f.width + 12 {
                    f.origin.x = panel.frame.minX - f.width - 12
                } else if rightSpace >= f.width + 12 {
                    f.origin.x = panel.frame.maxX + 12
                } else {
                    f.origin.x = vf.midX - f.width / 2
                }
                f.origin.y = min(max(panel.frame.midY - f.height / 2, vf.minY), vf.maxY - f.height)
                w.setFrame(f, display: false)
            } else {
                w.center()
            }
        }
        w.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let tall = ProcessInfo.processInfo.environment["INSET_DEMO"] != nil   // CI screenshots
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: tall ? 920 : 640),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Inset Settings"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 720, height: 480)
        w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        w.delegate = self
        if !tall { w.setFrameAutosaveName("InsetSettings") }
        let root = SettingsRoot()
            .environmentObject(model)
            .environmentObject(model.settings)
            .environmentObject(model.theme)
            .environmentObject(model.browser)
            .environmentObject(model.terminals)
            .environmentObject(model.power)
            .environmentObject(navigation)
        w.contentView = NSHostingView(rootView: root)
        model.theme.$tokens.sink { [weak w, weak self] _ in
            Task { @MainActor in w?.appearance = self?.model.theme.nsAppearance }
        }.store(in: &cancellables)
        return w
    }

    func windowWillClose(_ notification: Notification) {
        ShortcutRecorderState.isRecording = false
        // Bring focus back to the panel if it's open.
        if model.panelState == .expanded { model.panel?.show() }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var category: InsetConfiguration.Category = .general
    @Published var query = ""
}

struct SettingsRoot: View {
    @EnvironmentObject var theme: ThemeManager
    @EnvironmentObject var nav: SettingsNavigation
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        let t = theme.tokens
        let s = t.surface(.settings)
        HStack(spacing: 0) {
            SettingsSidebar()
                .frame(width: 200)
            Rectangle().fill(t.hairline).frame(width: 0.5)
            Group {
                if nav.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    page(for: nav.category)
                } else {
                    SettingsSearchResults()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background((s.tint ?? t.profile.material.baseColor).color.opacity(s.fillOpacity))
        }
        .background(
            ThemeBackdrop(profile: t.profile, isDark: t.isDark, framesPerSecond: 0, isActive: true, renderScale: 0.4)
                .ignoresSafeArea()
        )
        .environment(\.tokens, t)
        .environment(\.colorScheme, t.isDark ? .dark : .light)
        .tint(t.accent)
        .ignoresSafeArea(.container, edges: .top)
    }

    @ViewBuilder
    private func page(for c: InsetConfiguration.Category) -> some View {
        switch c {
        case .general: GeneralPane()
        case .panel: PanelPane()
        case .appearance: AppearancePane()
        case .browser: BrowserPane()
        case .terminal: TerminalPane()
        case .shortcuts: ShortcutsPane()
        case .background: BackgroundPane()
        case .actions: ActionsPane()
        case .macros: MacrosPane()
        case .performance: PerformancePane()
        case .advanced: AdvancedPane()
        }
    }
}

struct SettingsSidebar: View {
    @EnvironmentObject var nav: SettingsNavigation
    @Environment(\.tokens) private var t

    private func symbol(_ c: InsetConfiguration.Category) -> String {
        switch c {
        case .general: return "gearshape"
        case .panel: return "sidebar.right"
        case .appearance: return "paintpalette"
        case .browser: return "globe"
        case .terminal: return "terminal"
        case .shortcuts: return "keyboard"
        case .background: return "photo.on.rectangle"
        case .actions: return "bolt"
        case .macros: return "record.circle"
        case .performance: return "gauge.with.dots.needle.33percent"
        case .advanced: return "wrench.and.screwdriver"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Spacer().frame(height: 38)
            SearchBox(placeholder: "Search settings", text: $nav.query)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            ForEach(InsetConfiguration.Category.allCases) { c in
                let selected = nav.category == c && nav.query.isEmpty
                Button {
                    nav.query = ""
                    nav.category = c
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: symbol(c)).font(.system(size: 12.5)).frame(width: 18)
                            .foregroundStyle(selected ? t.accent : t.textSecondary)
                        Text(c.title).font(t.ui(13, selected ? .medium : nil)).foregroundStyle(t.text)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? t.selectionFill() : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }
            Spacer()
        }
        .background(t.elevated.opacity(0.55))
    }
}

/// Search across every setting by name and keywords.
struct SettingsSearchResults: View {
    @EnvironmentObject var nav: SettingsNavigation
    @Environment(\.tokens) private var t

    var body: some View {
        let q = nav.query.lowercased()
        let hits = SettingsIndex.entries.filter { $0.title.lowercased().contains(q) || $0.keywords.contains(q) || $0.section.lowercased().contains(q) }
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text("Results").font(t.ui(20, .semibold)).foregroundStyle(t.text).padding(.bottom, 10)
                if hits.isEmpty {
                    Text("No settings match “\(nav.query)”.").font(t.small).foregroundStyle(t.textTertiary)
                }
                ForEach(hits) { hit in
                    Button {
                        nav.query = ""
                        nav.category = hit.category
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hit.title).font(t.ui(13)).foregroundStyle(t.text)
                                Text("\(hit.category.title) › \(hit.section)").font(t.caption).foregroundStyle(t.textTertiary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(t.textTertiary)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.fillSubtle))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
            .frame(maxWidth: 680, alignment: .leading)
        }
    }
}

struct SettingsIndexEntry: Identifiable {
    var id: String { "\(category.rawValue).\(section).\(title)" }
    let category: InsetConfiguration.Category
    let section: String
    let title: String
    let keywords: String
}

enum SettingsIndex {
    private static func e(_ c: InsetConfiguration.Category, _ section: String, _ titles: [String], _ keywords: String = "") -> [SettingsIndexEntry] {
        titles.map { SettingsIndexEntry(category: c, section: section, title: $0, keywords: keywords.lowercased()) }
    }

    static let entries: [SettingsIndexEntry] =
        e(.general, "Startup", ["Launch at Login", "Restore Previous Session", "Open To"], "startup login boot") +
        e(.general, "Visibility", ["Menu Bar Icon", "Dock Icon", "Keep Running in Background"], "status item hide") +
        e(.general, "Quitting", ["Confirm Before Quitting", "Quit Inset", "Force Quit Inset"], "exit close kill") +
        e(.panel, "Activation", ["Show/Hide Shortcut", "Screen Edge Activation", "Activation Edge", "Hover Duration",
                                 "Activation Area", "Sensitivity", "Target Display", "Cooldown"], "hotkey edge hover trigger") +
        e(.panel, "When Inset Loses Focus", ["Unfocused Behavior", "Delay", "Faded Opacity", "Escape Hides Inset"], "click outside blur dim auto hide") +
        e(.panel, "Position", ["Dock Edge", "Always on Top", "Snap to Screen Edges", "Show on All Spaces",
                               "Show Over Full-Screen Apps", "Display", "Margin"], "left right top bottom floating monitor") +
        e(.panel, "Size", ["Width", "Height", "Minimum Size", "Maximum Size", "Separate Terminal Size"], "resize dimensions") +
        e(.panel, "Collapsed Panel", ["Collapsed Style", "Collapsed Edge", "Collapsed Position", "Length", "Thickness",
                                      "Collapsed Opacity", "Status Indicator", "Expand on Hover"], "pill handle indicator minimize") +
        e(.panel, "Animation", ["Animations", "Animation Duration"], "motion speed") +
        e(.appearance, "Theme", ["Appearance Mode", "Presets", "Import Preset", "Export Preset"], "light dark theme graphite frost midnight silver aurora solid clear") +
        e(.appearance, "Glass", ["Glass Opacity", "Background Transparency", "Show Desktop Through Inset", "Matte", "Blur Radius",
                                 "Frost", "Saturation", "Brightness", "Vibrancy", "Ambient Lighting", "Grain", "Reflection",
                                 "Base Color", "Glass Tint"], "material translucent frosted noise") +
        e(.appearance, "Shape", ["Corner Radius", "Border", "Border Width", "Border Opacity", "Shadow", "Shadow Softness"], "rounded outline") +
        e(.appearance, "Animated Background", ["Animated Blobs", "Blob Count", "Blob Colors", "Blob Size", "Blob Position",
                                               "Blob Shape", "Irregularity", "Deformation Speed", "Movement Speed", "Movement Range",
                                               "Movement Direction", "Blob Opacity", "Blob Blur", "Softness", "Blending",
                                               "Animation Intensity", "Gradient Lighting", "Randomize Arrangement",
                                               "Merge Like Liquid", "Merge Distance"], "ambient orbs motion water join metaball") +
        e(.appearance, "Opacity Profile", ["Gradient Editor", "Center Opacity", "Middle Opacity", "Outer Opacity", "Edge Opacity",
                                           "Fade Start", "Fade End", "Falloff Curve", "Reverse Profile"], "radial stops transparency") +
        e(.appearance, "Colors", ["Accent Color", "Primary Text", "Secondary Text", "Selection Style"], "highlight") +
        e(.appearance, "Typography", ["Interface Font", "Font Size", "Font Weight", "Letter Spacing", "Interface Scale",
                                      "Icon Size", "Button Size", "Density", "Padding", "Spacing", "Animation Speed"], "text type compact spacious") +
        e(.appearance, "Interface", ["Section Switcher Position", "Automatic Focus Mode", "Tooltips", "Command Palette"], "rail navigation sidebar") +
        e(.appearance, "Section Overrides", ["New Tab Page", "Browser Toolbar", "Tab Bar", "Search Field", "Terminal Background",
                                             "Navigation Rail", "Settings Window", "Collapsed Panel Appearance"], "inherit override") +
        e(.browser, "Search", ["Default Search Engine", "Custom Search Engines", "Search Keywords"], "google duckduckgo bing engine") +
        e(.browser, "Search Assistance", ["Search Suggestions", "History Suggestions", "Bookmark Suggestions", "Open Tab Suggestions",
                                          "Recent Searches", "Search Engine Suggestions", "Inline Autocomplete", "Domain Completion",
                                          "Maximum Suggestions"], "autocomplete") +
        e(.browser, "Tabs", ["Tab Layout", "Hide Tab Bar With One Tab", "Vertical Tab Width", "Restore Tabs"], "horizontal vertical compact") +
        e(.browser, "Toolbar", ["Toolbar Buttons"], "customize order") +
        e(.browser, "New Tab Page", ["Centered Search Field", "Search Field Width", "Search Field Height", "Search Field Position",
                                     "Hide Address Bar on New Tab", "Website Shortcuts", "Shortcut Layout"], "start page home") +
        e(.browser, "Websites", ["Website Appearance", "Default Zoom", "Content Corner Radius", "Content Margin", "Home Page"], "dark mode zoom") +
        e(.browser, "Downloads", ["Download Folder", "Ask Where to Save"], "save files") +
        e(.browser, "Privacy", ["Record History", "Block Pop-ups", "Clear History", "Clear Cookies", "Clear Cache",
                                "Clear Search History", "Website Permissions"], "camera microphone cookies data") +
        e(.terminal, "Shell", ["Shell", "Starting Directory"], "zsh bash fish path") +
        e(.terminal, "Text", ["Terminal Font", "Terminal Font Size", "Line Height"], "monospace") +
        e(.terminal, "Colors", ["Light Color Scheme", "Dark Color Scheme", "Terminal Transparency", "Ambient Background in Terminal"], "palette theme") +
        e(.terminal, "Cursor", ["Cursor Style", "Cursor Blink"], "caret") +
        e(.terminal, "Behavior", ["Scrollback Lines", "Option as Meta", "Escape Goes to Shell", "Confirm Multiline Paste",
                                  "Confirm Closing Running Programs", "Copy on Select", "Activity Indicators",
                                  "Restore Sessions"], "history paste") +
        e(.shortcuts, "Shortcuts", ShortcutAction.allCases.map(\.title), "keyboard hotkey") +
        e(.background, "Background", ["Custom Background", "Add Photo", "Photo Position", "Photo Scale", "Photo Rotation",
                                      "Gradient Layer", "Color Layer", "Blob Layer", "Grain Layer", "Frosted Glass Layer",
                                      "Layer Blend Mode", "Layer Animation", "Save Background", "Import Background",
                                      "Export Background"], "wallpaper picture image photo layers") +
        e(.macros, "Macros & Typing", ["Record Macro", "Play Macro", "Macro Shortcut", "Playback Speed", "Auto Typer",
                                       "Typing Speed", "Words per Minute", "Keyboard Layout", "Typing Rhythm",
                                       "Stop Shortcut", "Input Monitoring", "Accessibility Permission"],
           "macro record replay autotype auto typer typing wpm keystrokes") +
        e(.actions, "Actions", ["New Action", "Action Shortcut", "Run Command Step", "Open Website Step", "Repeat Block",
                                "If Block", "Import Actions", "Export Actions"], "automation workflow macro block script steps") +
        e(.performance, "Performance", ["Performance Mode", "Battery Saver", "Frame Rate", "Render Resolution",
                                        "Animate Behind Websites", "Tab Suspension", "Suspend After", "Memory Pressure",
                                        "Reduce Motion"], "battery fps energy cpu gpu") +
        e(.advanced, "Advanced", ["Export Configuration", "Import Configuration", "Reset All Settings", "Diagnostics",
                                  "Logging", "About Inset"], "backup restore debug version")
}
