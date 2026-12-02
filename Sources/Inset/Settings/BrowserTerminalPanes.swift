import AppKit
import InsetCore
import SwiftUI

struct BrowserPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t
    @State private var newEngine = SearchEngineSpec(name: "", keyword: "", template: "")
    @State private var addingEngine = false
    @State private var clearedNote: String?

    var body: some View {
        let b = $settings.config.browser
        SettingsPage(category: .browser) {
            SettingsSection(title: "Search") {
                SettingRow(label: "Default Search Engine") {
                    Picker("", selection: b.defaultEngineID) {
                        ForEach(settings.config.browser.engines) { Text($0.name).tag($0.id) }
                    }
                    .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                }
                RowDivider()
                ToggleRow(label: "Search Keywords", help: "Type a keyword and a space to use another engine, e.g. “w glass”.",
                          isOn: b.searchAssist.keywordShortcuts)
                AdvancedGroup(title: "Search Engines") {
                    ForEach(settings.config.browser.engines) { engine in
                        HStack(spacing: 10) {
                            Text(engine.name).font(t.ui(12.5)).foregroundStyle(t.text).frame(width: 110, alignment: .leading)
                            Text(engine.keyword).font(t.ui(11.5).monospaced()).foregroundStyle(t.textSecondary).frame(width: 40, alignment: .leading)
                            Text(engine.template).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if !engine.builtIn {
                                Button { settings.config.browser.engines.removeAll { $0.id == engine.id } } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.borderless)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 4)
                    }
                    HStack {
                        Spacer()
                        Button("Add Search Engine…") { newEngine = SearchEngineSpec(name: "", keyword: "", template: "https://"); addingEngine = true }
                            .controlSize(.small)
                    }
                    .padding(12)
                }
            }
            .sheet(isPresented: $addingEngine) { engineSheet }

            SettingsSection(title: "Search Assistance", footer: "Suggestions come from this Mac. Search engine suggestions are off by default; when on, only what you type is sent — never your history, bookmarks, tabs or terminal.") {
                ToggleRow(label: "Search Suggestions", isOn: b.searchAssist.enabled)
                if settings.config.browser.searchAssist.enabled {
                    RowDivider()
                    ToggleRow(label: "History", isOn: b.searchAssist.history)
                    ToggleRow(label: "Bookmarks", isOn: b.searchAssist.bookmarks)
                    ToggleRow(label: "Open Tabs", isOn: b.searchAssist.openTabs)
                    ToggleRow(label: "Recent Searches", isOn: b.searchAssist.recentSearches)
                    ToggleRow(label: "Search Engine Suggestions", help: "Uses the network.", isOn: b.searchAssist.remote)
                    RowDivider()
                    ToggleRow(label: "Inline Autocomplete", isOn: b.searchAssist.inlineAutocomplete)
                    ToggleRow(label: "Domain Completion", isOn: b.searchAssist.domainCompletion)
                    SliderRow(label: "Maximum Suggestions", value: Binding(get: { Double(settings.config.browser.searchAssist.maxCount) },
                                                                          set: { settings.config.browser.searchAssist.maxCount = Int($0) }),
                              range: 2...12, step: 1, format: { "\(Int($0))" })
                }
            }

            SettingsSection(title: "Tabs") {
                PickerRow(label: "Tab Layout", selection: b.tabLayout, options: TabLayout.allCases, title: \.title, segmented: true)
                RowDivider()
                ToggleRow(label: "Hide Tab Bar With One Tab", isOn: b.hideSingleTab)
                if settings.config.browser.tabLayout == .vertical {
                    RowDivider()
                    SliderRow(label: "Vertical Tab Width", value: b.verticalTabWidth, range: 140...320, format: pts)
                }
                RowDivider()
                ToggleRow(label: "Restore Tabs", help: "Restored tabs load when you first open them.", isOn: b.restoreTabs)
            }

            SettingsSection(title: "Toolbar", footer: "“In Menu” items live in the ⋯ menu. Narrow panels move everything except navigation into the menu.") {
                ForEach(Array(settings.config.browser.toolbar.enumerated()), id: \.element.id) { i, item in
                    HStack(spacing: 8) {
                        Text(item.kind.title).font(t.ui(12.5)).foregroundStyle(t.text)
                        Spacer()
                        Picker("", selection: b.toolbar[i].visibility) {
                            ForEach(ToolbarVisibility.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                        Button { moveToolbarItem(i, -1) } label: { Image(systemName: "chevron.up") }.disabled(i == 0)
                        Button { moveToolbarItem(i, 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(i == settings.config.browser.toolbar.count - 1)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .padding(.horizontal, 12).padding(.vertical, 3)
                }
                HStack { Spacer(); Button("Reset Toolbar") { settings.config.browser.toolbar = ToolbarItemConfig.defaults }.controlSize(.small) }
                    .padding(12)
            }

            SettingsSection(title: "New Tab Page") {
                ToggleRow(label: "Centered Search Field", isOn: b.newTab.searchField)
                if settings.config.browser.newTab.searchField {
                    RowDivider()
                    ToggleRow(label: "Hide Address Bar on New Tab", isOn: b.newTab.hideAddressBar)
                    AdvancedGroup(title: "Search Field Layout") {
                        SliderRow(label: "Width", value: b.newTab.widthFraction, range: 0.3...1)
                        SliderRow(label: "Maximum Width", value: b.newTab.maxWidth, range: 280...900, format: pts)
                        SliderRow(label: "Height", value: b.newTab.height, range: 32...64, format: pts)
                        SliderRow(label: "Vertical Position", value: b.newTab.verticalPosition, range: 0.05...0.8)
                    }
                }
                RowDivider()
                ToggleRow(label: "Website Shortcuts", isOn: b.newTab.showShortcuts)
                if settings.config.browser.newTab.showShortcuts {
                    PickerRow(label: "Shortcut Layout", selection: b.newTab.shortcutLayout, options: ShortcutLayout.allCases,
                              title: \.title, segmented: true)
                    ForEach(settings.config.browser.newTab.shortcuts) { s in
                        HStack {
                            SiteBadge(host: s.url.host ?? s.title, size: 16)
                            Text(s.title).font(t.ui(12.5)).foregroundStyle(t.text)
                            Text(s.url.absoluteString).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1)
                            Spacer()
                            Button { settings.config.browser.newTab.shortcuts.removeAll { $0.id == s.id } } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 3)
                    }
                    Text("Right-click the new tab page to add a shortcut.").font(t.caption).foregroundStyle(t.textTertiary)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                }
            }

            SettingsSection(title: "Websites") {
                PickerRow(label: "Website Appearance", help: "Sites that support light and dark follow this; pages are never recolored.",
                          selection: b.websiteAppearance, options: WebsiteAppearance.allCases, title: \.title, segmented: true)
                RowDivider()
                SliderRow(label: "Default Zoom", value: b.defaultZoom, range: 0.5...2, step: 0.05, format: pct)
                RowDivider()
                TextRow(label: "Home Page", help: "Leave empty to open the new tab page.", placeholder: "New Tab Page", text: b.homePage)
                AdvancedGroup {
                    SliderRow(label: "Content Corner Radius", value: b.contentCornerRadius, range: 0...24, format: pts)
                    SliderRow(label: "Content Margin", value: b.contentMargin, range: 0...20, format: pts)
                }
            }

            SettingsSection(title: "Downloads", footer: "Downloaded files are never opened automatically.") {
                SettingRow(label: "Download Folder") {
                    HStack(spacing: 8) {
                        Text(browser.downloads.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(t.caption).foregroundStyle(t.textSecondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 200)
                        Button("Choose…") { chooseDownloadFolder() }.controlSize(.small)
                    }
                }
                RowDivider()
                ToggleRow(label: "Ask Where to Save", isOn: b.askWhereToSave)
            }

            SettingsSection(title: "Privacy") {
                ToggleRow(label: "Record History", isOn: b.recordHistory)
                RowDivider()
                ToggleRow(label: "Block Pop-ups", help: "Pop-ups you open by clicking are always allowed.", isOn: b.blockPopups)
                RowDivider()
                SettingRow(label: "Clear Data") {
                    HStack(spacing: 6) {
                        Button("History") { browser.library.clearHistory(); clearedNote = "History cleared." }
                        Button("Search History") { browser.library.clearSearches(); clearedNote = "Search history cleared." }
                        Button("Cookies & Site Data") { Task { await browser.clearCookies(); clearedNote = "Cookies and site data cleared." } }
                        Button("Cache") { Task { await browser.clearCache(); clearedNote = "Cache cleared." } }
                    }
                    .controlSize(.small)
                }
                if let clearedNote {
                    Text(clearedNote).font(t.caption).foregroundStyle(t.success).padding(.horizontal, 12).padding(.bottom, 6)
                }
            }

            SettingsSection(title: "Website Permissions", footer: settings.config.browser.sitePermissions.isEmpty ? "Sites you allow or block for camera and microphone appear here." : nil) {
                let hosts = settings.config.browser.sitePermissions.keys.sorted()
                if hosts.isEmpty {
                    Text("None yet").font(t.small).foregroundStyle(t.textTertiary).padding(12)
                }
                ForEach(hosts, id: \.self) { host in
                    HStack(spacing: 8) {
                        Text(host).font(t.ui(12.5)).foregroundStyle(t.text)
                        Spacer()
                        Text("Camera").font(t.caption).foregroundStyle(t.textTertiary)
                        Picker("", selection: Binding(get: { settings.config.browser.permissions(for: host).camera },
                                                      set: { v in settings.update { $0.browser.sitePermissions[host]?.camera = v } })) {
                            ForEach(PermissionDecision.allCases) { Text($0.title).tag($0) }
                        }.labelsHidden().fixedSize()
                        Text("Mic").font(t.caption).foregroundStyle(t.textTertiary)
                        Picker("", selection: Binding(get: { settings.config.browser.permissions(for: host).microphone },
                                                      set: { v in settings.update { $0.browser.sitePermissions[host]?.microphone = v } })) {
                            ForEach(PermissionDecision.allCases) { Text($0.title).tag($0) }
                        }.labelsHidden().fixedSize()
                        Button { settings.update { $0.browser.sitePermissions.removeValue(forKey: host) } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                    .controlSize(.small)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                }
            }
        }
    }

    private var engineSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Search Engine").font(.headline)
            TextField("Name", text: $newEngine.name).textFieldStyle(.roundedBorder)
            TextField("Keyword (optional)", text: $newEngine.keyword).textFieldStyle(.roundedBorder)
            TextField("Search URL with %s for the query", text: $newEngine.template).textFieldStyle(.roundedBorder)
            Text("Example: https://example.com/search?q=%s").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { addingEngine = false }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    var e = newEngine
                    e.id = UUID().uuidString
                    settings.config.browser.engines.append(e)
                    addingEngine = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newEngine.name.isEmpty || !newEngine.template.contains("%s") || URL(string: newEngine.template.replacingOccurrences(of: "%s", with: "x")) == nil)
            }
        }
        .padding(18)
        .frame(width: 380)
    }

    private func moveToolbarItem(_ i: Int, _ d: Int) {
        var items = settings.config.browser.toolbar
        let j = i + d
        guard items.indices.contains(j) else { return }
        items.swapAt(i, j)
        settings.config.browser.toolbar = items
    }

    private func chooseDownloadFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = browser.downloads.folder
        if panel.runModal() == .OK, let url = panel.url {
            settings.config.browser.downloadsFolder = url.path
        }
    }
}

struct TerminalPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.tokens) private var t

    var body: some View {
        let tm = $settings.config.terminal
        SettingsPage(category: .terminal) {
            SettingsSection(title: "Shell", footer: "Inset runs your login shell with your own configuration (.zshrc, .bash_profile…). Changes apply to new sessions.") {
                TextRow(label: "Shell", help: "Leave empty for your account's login shell (\(PTYProcess.defaultShell())).",
                        placeholder: PTYProcess.defaultShell(), text: tm.shellPath)
                RowDivider()
                PickerRow(label: "Start New Sessions In", selection: tm.startDirectory, options: StartDirectory.allCases, title: \.title)
                if settings.config.terminal.startDirectory == .custom {
                    SettingRow(label: "Folder") {
                        HStack {
                            Text(settings.config.terminal.customDirectory.isEmpty ? "Not set" : settings.config.terminal.customDirectory)
                                .font(t.caption).foregroundStyle(t.textSecondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 200)
                            Button("Choose…") { chooseFolder() }.controlSize(.small)
                        }
                    }
                }
            }
            SettingsSection(title: "Text") {
                SettingRow(label: "Font") { FontPicker(selection: tm.fontName, monospacedOnly: true) }
                RowDivider()
                SliderRow(label: "Size", value: tm.fontSize, range: 8...28, step: 0.5, format: pts)
                RowDivider()
                SliderRow(label: "Line Height", value: tm.lineHeight, range: 0.9...1.8, format: times)
            }
            SettingsSection(title: "Colors") {
                schemePicker("Light Appearance", tm.lightScheme)
                RowDivider()
                schemePicker("Dark Appearance", tm.darkScheme)
                RowDivider()
                SliderRow(label: "Background Opacity", help: "Lower values let the ambient background show through.",
                          value: terminalSurface.fillOpacity, range: 0.3...1)
            }
            SettingsSection(title: "Cursor") {
                PickerRow(label: "Style", selection: tm.cursorStyle, options: TerminalCursorStyle.allCases, title: \.title)
                RowDivider()
                ToggleRow(label: "Blink", isOn: tm.cursorBlink)
            }
            SettingsSection(title: "Behavior") {
                SliderRow(label: "Scrollback", value: Binding(get: { Double(settings.config.terminal.scrollback) },
                                                             set: { settings.config.terminal.scrollback = Int($0) }),
                          range: 1000...100_000, step: 1000, format: { "\(Int($0 / 1000))k lines" })
                RowDivider()
                ToggleRow(label: "Escape Goes to the Shell", help: "When off, Escape hides Inset. ⇧⎋ always hides.", isOn: tm.escapeToShell)
                RowDivider()
                ToggleRow(label: "Confirm Multiline Paste", help: "Only when the shell would run each line immediately.", isOn: tm.confirmMultilinePaste)
                RowDivider()
                ToggleRow(label: "Confirm Closing Running Programs", isOn: tm.confirmCloseRunning)
                AdvancedGroup {
                    ToggleRow(label: "Option Key as Meta", isOn: tm.optionAsMeta)
                    ToggleRow(label: "Copy on Select", isOn: tm.copyOnSelect)
                    ToggleRow(label: "Activity Indicators", help: "Mark sessions with new output.", isOn: tm.statusIndicators)
                    ToggleRow(label: "Restore Sessions", help: "Reopens sessions in their last folders after a restart. Running programs aren't preserved.",
                              isOn: tm.restoreSessions)
                }
            }
        }
    }

    private var terminalSurface: Binding<SurfaceStyle> {
        Binding(
            get: { ThemeManager.shared.tokens.surface(.terminal) },
            set: { newValue in
                var s = newValue
                s.inherit = false
                settings.update { c in
                    c.appearance.light.setSurface(.terminal, s)
                    c.appearance.dark.setSurface(.terminal, s)
                }
            }
        )
    }

    private func schemePicker(_ label: String, _ selection: Binding<String>) -> some View {
        SettingRow(label: label) {
            Picker("", selection: selection) {
                ForEach(TerminalPalette.all, id: \.id) { p in Text(p.name).tag(p.id) }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
            let p = TerminalPalette.all.first { $0.id == selection.wrappedValue } ?? .insetDark
            HStack(spacing: 2) {
                ForEach(0..<8, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(Color(nsColor: p.ansi[i])).frame(width: 9, height: 14)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: p.background)))
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { settings.config.terminal.customDirectory = url.path }
    }
}
