import AppKit
import InsetCore
import SwiftUI

/// Quick keyboard access to Inset's functions, tabs, sessions, settings and
/// presets. It never runs shell commands.
struct CommandPalette: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var terminals: TerminalManager
    @Environment(\.tokens) private var t
    @State private var query = ""
    @State private var highlighted = 0
    @State private var focusRequest = 1

    struct Entry: Identifiable {
        enum Group: String { case tab = "Tabs", session = "Terminal Sessions", action = "Actions", toggle = "Toggles",
                              setting = "Settings", preset = "Appearance" }
        let id: String
        let group: Group
        let title: String
        var detail: String = ""
        var symbol: String
        var shortcut: KeyCombo?
        let run: @MainActor () -> Void
    }

    var body: some View {
        let results = filtered
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "command").font(.system(size: 12, weight: .medium)).foregroundStyle(t.textTertiary)
                CommandTextField(text: $query, placeholder: "Search actions, tabs and settings",
                                 font: t.uiNSFont(14), textColor: t.profile.colors.textPrimary.nsColor,
                                 placeholderColor: t.profile.colors.textSecondary.nsColor.withAlphaComponent(0.7),
                                 focusRequest: focusRequest,
                                 onMove: { d in move(d, count: results.count); return true },
                                 onSubmit: { _ in run(results) },
                                 onCancel: { close(); return true })
                    .frame(height: 22)
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            Rectangle().fill(t.hairline).frame(height: 0.5)
            if results.isEmpty {
                Text("No matches").font(t.small).foregroundStyle(t.textTertiary).padding(18)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { i, e in
                                row(e, highlighted: i == highlighted)
                                    .id(e.id)
                                    .onTapGesture { highlighted = i; run(results) }
                                    .onHover { if $0 { highlighted = i } }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 340)
                    .onChange(of: highlighted) { h in
                        if results.indices.contains(h) { proxy.scrollTo(results[h].id) }
                    }
                }
            }
        }
        .frame(width: 440)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .elevated(radius: 14)
        .frame(maxWidth: 440)
        .onChange(of: query) { _ in highlighted = 0 }
        .onAppear { focusRequest += 1 }
    }

    private func row(_ e: Entry, highlighted: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: e.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(highlighted ? t.accent : t.textSecondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title).font(t.ui(13)).foregroundStyle(t.text).lineLimit(1)
                if !e.detail.isEmpty {
                    Text(e.detail).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let s = e.shortcut {
                Text(s.display).font(t.ui(11)).foregroundStyle(t.textTertiary)
            } else {
                Text(e.group.rawValue).font(t.caption).foregroundStyle(t.textTertiary.opacity(0.8))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: e.detail.isEmpty ? 32 : 40)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(highlighted ? t.selectionFill() : .clear))
        .contentShape(Rectangle())
    }

    private func move(_ d: Int, count: Int) {
        guard count > 0 else { return }
        highlighted = (highlighted + d + count) % count
    }

    private func run(_ results: [Entry]) {
        guard results.indices.contains(highlighted) else { return }
        let entry = results[highlighted]
        close()
        entry.run()
    }

    private func close() {
        withAnimation(t.quick) { model.showPalette = false }
        model.focusActiveSection()
    }

    // MARK: Entries

    private var entries: [Entry] {
        var list: [Entry] = []
        let s = settings.config.shortcuts
        for tab in browser.tabs {
            list.append(Entry(id: "tab-\(tab.id)", group: .tab, title: tab.displayTitle,
                              detail: tab.isPrivate ? "Private" : AddressResolver.displayText(for: tab.url),
                              symbol: tab.isPrivate ? "eye.slash" : "square.on.square") {
                model.section = .browser
                browser.select(tab)
                model.focusActiveSection()
            })
        }
        for (i, tab) in terminals.tabs.enumerated() {
            list.append(Entry(id: "term-\(tab.id)", group: .session, title: tab.title,
                              detail: tab.panes.count > 1 ? "\(tab.panes.count) panes" : "Session \(i + 1)",
                              symbol: "terminal") {
                model.section = .terminal
                terminals.select(tab)
                model.focusActiveSection()
            })
        }
        let skip: Set<ShortcutAction> = [.toggleInset, .tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .tab9,
                                         .commandPalette, .hideFromTerminal, .globalBrowser, .globalTerminal, .searchTabs]
        for action in ShortcutAction.allCases where !skip.contains(action) {
            if action.scope == .browser && model.section != .browser { continue }
            if action.scope == .terminal && model.section != .terminal { continue }
            list.append(Entry(id: "action-\(action.rawValue)", group: .action, title: action.title,
                              symbol: symbol(for: action), shortcut: s.combo(for: action)) {
                model.perform(action)
            })
        }
        let toggles: [(String, String, WritableKeyPath<InsetConfiguration, Bool>)] = [
            ("Animated Background", "sparkles", \.appearance.light.ambient.animated),
            ("Search Suggestions", "text.magnifyingglass", \.browser.searchAssist.enabled),
            ("Hide Tab Bar with One Tab", "rectangle.topthird.inset.filled", \.browser.hideSingleTab),
            ("Edge Activation", "rectangle.righthalf.inset.filled", \.panel.edgeActivation.enabled),
            ("Menu Bar Icon", "menubar.rectangle", \.general.showMenuBarIcon),
            ("Dock Icon", "dock.rectangle", \.general.showDockIcon),
        ]
        for (title, symbol, kp) in toggles {
            let on = settings.config[keyPath: kp]
            list.append(Entry(id: "toggle-\(title)", group: .toggle, title: title, detail: on ? "On" : "Off", symbol: symbol) {
                settings.update { c in
                    c[keyPath: kp].toggle()
                    if kp == \InsetConfiguration.appearance.light.ambient.animated {
                        c.appearance.dark.ambient.animated = c.appearance.light.ambient.animated
                    }
                }
                model.showToast("\(title) \(settings.config[keyPath: kp] ? "On" : "Off")")
            })
        }
        for mode in AppearanceMode.allCases {
            list.append(Entry(id: "mode-\(mode.rawValue)", group: .preset, title: "Appearance: \(mode.title)",
                              symbol: mode == .dark ? "moon" : (mode == .light ? "sun.max" : "circle.lefthalf.filled")) {
                settings.config.appearance.mode = mode
            })
        }
        for preset in settings.config.appearance.allPresets {
            list.append(Entry(id: "preset-\(preset.id)", group: .preset, title: "Preset: \(preset.name)", symbol: "paintpalette") {
                settings.update { $0.appearance.apply(preset) }
            })
        }
        for layout in TabLayout.allCases {
            list.append(Entry(id: "tabs-\(layout.rawValue)", group: .toggle, title: "Tab Layout: \(layout.title)",
                              symbol: "rectangle.split.3x1") {
                settings.config.browser.tabLayout = layout
            })
        }
        let runner = WorkflowRunner.shared
        if let running = runner.running {
            list.append(Entry(id: "stop-action", group: .action, title: "Stop “\(running.name)”", symbol: "stop.circle") {
                runner.stop()
            })
        }
        let automation = InputAutomation.shared
        if automation.isBusy {
            list.append(Entry(id: "stop-automation", group: .action, title: "Stop Recording / Typing", symbol: "stop.circle",
                              shortcut: settings.config.macros.stopShortcut) { automation.stop() })
        } else {
            list.append(Entry(id: "record-macro", group: .action, title: "Record Macro", symbol: "record.circle") {
                automation.startRecording()
            })
            if !settings.config.macros.typerText.isEmpty {
                list.append(Entry(id: "type-saved", group: .action, title: "Auto-Type Saved Text", symbol: "keyboard",
                                  shortcut: settings.config.macros.typerShortcut) {
                    automation.type(settings.config.macros.typerText, settings: settings.config.macros.typing)
                })
            }
        }
        for macro in settings.config.macros.macros {
            list.append(Entry(id: "macro-\(macro.id)", group: .action, title: "Play Macro: \(macro.name)",
                              detail: "\(macro.keyPressCount) keys", symbol: "play.circle", shortcut: macro.shortcut) {
                automation.play(macro)
            })
        }
        for w in settings.config.actions.workflows where w.showInPalette {
            list.append(Entry(id: "run-\(w.id)", group: .action, title: "Run: \(w.name)",
                              detail: "\(w.allSteps.count) step\(w.allSteps.count == 1 ? "" : "s")",
                              symbol: w.symbol, shortcut: w.shortcut) {
                runner.run(w)
            })
        }
        list.append(Entry(id: "background-editor", group: .setting, title: "Edit Background…", detail: "Layers, video, keyframes",
                          symbol: "slider.horizontal.below.square.and.square.filled") {
            BackgroundEditorController.shared.show()
        })
        if UpdateChecker.shared.available != nil {
            list.append(Entry(id: "update", group: .action, title: "Update Inset to \(UpdateChecker.shared.availableVersion)…",
                              symbol: "arrow.down.circle") {
                UpdateChecker.shared.runUpdate(model: model)
            })
        }
        for c in InsetConfiguration.Category.allCases {
            list.append(Entry(id: "settings-\(c.rawValue)", group: .setting, title: "Settings: \(c.title)", symbol: "gearshape") {
                model.openSettings(category: c)
            })
        }
        return list
    }

    private var filtered: [Entry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all = entries
        guard !q.isEmpty else {
            // Without a query: open tabs/sessions of the current section, then common actions.
            let sectionGroup: Entry.Group = model.section == .browser ? .tab : .session
            return all.filter { $0.group == sectionGroup } + all.filter { $0.group == .action }.prefix(10)
        }
        return all.compactMap { e -> (Entry, Int)? in
            guard let s = FuzzyMatch.score(q, in: e.title.lowercased() + " " + e.detail.lowercased()) else { return nil }
            return (e, s + (e.group == .tab || e.group == .session ? 5 : 0))
        }
        .sorted { $0.1 > $1.1 }
        .prefix(40)
        .map(\.0)
    }

    private func symbol(for a: ShortcutAction) -> String {
        switch a {
        case .newTab, .newSession, .newPrivateTab: return "plus"
        case .closeTab, .closeSession: return "xmark"
        case .reopenClosedTab: return "arrow.uturn.backward"
        case .back: return "chevron.left"
        case .forward: return "chevron.right"
        case .reload: return "arrow.clockwise"
        case .findInPage, .searchTerminal: return "magnifyingglass"
        case .bookmarkPage, .showBookmarks: return "bookmark"
        case .showHistory: return "clock"
        case .showDownloads: return "arrow.down.circle"
        case .openSettings: return "gearshape"
        case .toggleFocusMode: return "arrow.up.left.and.arrow.down.right"
        case .toggleAlwaysOnTop: return "pin"
        case .hidePanel: return "eye.slash"
        case .collapsePanel, .toggleCollapsed: return "rectangle.compress.vertical"
        case .splitRight: return "rectangle.split.2x1"
        case .splitDown: return "rectangle.split.1x2"
        case .clearTerminal: return "clear"
        case .zoomIn, .terminalZoomIn: return "plus.magnifyingglass"
        case .zoomOut, .terminalZoomOut: return "minus.magnifyingglass"
        case .copyPageURL: return "link"
        case .showBrowser: return "globe"
        case .showTerminal: return "terminal"
        default: return "circle.dashed"
        }
    }
}

enum FuzzyMatch {
    /// Subsequence match with bonuses for word starts and contiguous runs. nil = no match.
    static func score(_ query: String, in text: String) -> Int? {
        if text.hasPrefix(query) { return 1000 - text.count }
        if let r = text.range(of: query) {
            let atWord = r.lowerBound == text.startIndex || text[text.index(before: r.lowerBound)] == " "
            return (atWord ? 800 : 600) - text.count
        }
        var score = 0
        var ti = text.startIndex
        var previousMatched = false
        var previousChar: Character = " "
        for qc in query {
            var found = false
            while ti < text.endIndex {
                let c = text[ti]
                let wordStart = previousChar == " " || previousChar == "-" || previousChar == ":"
                previousChar = c
                ti = text.index(after: ti)
                if c == qc {
                    score += 10 + (previousMatched ? 8 : 0) + (wordStart ? 12 : 0)
                    previousMatched = true
                    found = true
                    break
                }
                previousMatched = false
            }
            if !found { return nil }
        }
        return score
    }
}
