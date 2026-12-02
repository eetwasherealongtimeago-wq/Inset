import AppKit
import InsetCore
import SwiftUI

/// Back, forward, the address field, reload/stop and an overflow menu.
/// Everything else is configurable and lives in the menu by default.
struct BrowserToolbar: View {
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout
    @State private var hovering = false

    var body: some View {
        if let tab = browser.selected {
            ToolbarContent(tab: tab, hovering: hovering)
                .onHover { hovering = $0 }
        }
    }
}

private struct ToolbarContent: View {
    @ObservedObject var tab: BrowserTab
    let hovering: Bool
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout

    private var items: [ToolbarItemConfig] { settings.config.browser.toolbar }

    /// Items shown as buttons right now (narrow panels push everything but navigation into the menu).
    private func visible(_ kind: ToolbarItemKind) -> Bool {
        guard let item = items.first(where: { $0.kind == kind }) else { return false }
        // A fresh new tab page has nothing to go back to or reload.
        if tab.showsNewTabPage && !tab.canGoBack && [.back, .forward, .reload].contains(kind) { return false }
        switch item.visibility {
        case .always:
            if layout.compact && ![.back, .reload].contains(kind) { return false }
            return true
        case .hover: return hovering && !layout.compact
        case .menu: return false
        }
    }

    private var hidesAddressField: Bool {
        tab.showsNewTabPage && settings.config.browser.newTab.searchField && settings.config.browser.newTab.hideAddressBar
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items.filter { [.back, .forward, .reload, .home].contains($0.kind) }) { item in
                if visible(item.kind) { button(item.kind) }
            }
            if hidesAddressField {
                WindowDragArea().frame(maxWidth: .infinity, minHeight: t.buttonSize, maxHeight: t.buttonSize)
            } else {
                AddressBar(tab: tab)
            }
            ForEach(items.filter { ![.back, .forward, .reload, .home].contains($0.kind) }) { item in
                if visible(item.kind) { button(item.kind).transition(.opacity) }
            }
            overflowMenu
        }
        .animation(t.quick, value: hovering)
        .frame(height: t.buttonSize + 2)
    }

    @ViewBuilder
    private func button(_ kind: ToolbarItemKind) -> some View {
        switch kind {
        case .back:
            IconButton(symbol: "chevron.left", help: "Back", shortcut: .back) { tab.goBack() }
                .disabled(!tab.canGoBack)
        case .forward:
            IconButton(symbol: "chevron.right", help: "Forward", shortcut: .forward) { tab.goForward() }
                .disabled(!tab.canGoForward)
        case .reload:
            IconButton(symbol: tab.isLoading ? "xmark" : "arrow.clockwise", help: tab.isLoading ? "Stop" : "Reload",
                       shortcut: .reload) { tab.reloadOrStop() }
                .disabled(tab.showsNewTabPage)
        case .home:
            IconButton(symbol: "square.dashed", help: "New Tab Page") { tab.showNewTabPage(); browser.requestSearchFocus() }
        case .bookmark:
            IconButton(symbol: browser.selectedIsBookmarked ? "bookmark.fill" : "bookmark", help: "Bookmark Page",
                       shortcut: .bookmarkPage, active: browser.selectedIsBookmarked) { browser.toggleBookmarkForSelected() }
                .disabled(tab.showsNewTabPage)
        case .bookmarks:
            IconButton(symbol: "books.vertical", help: "Bookmarks", shortcut: .showBookmarks,
                       active: browser.libraryPane == .bookmarks) { browser.openLibrary(.bookmarks) }
        case .history:
            IconButton(symbol: "clock", help: "History", shortcut: .showHistory,
                       active: browser.libraryPane == .history) { browser.openLibrary(.history) }
        case .downloads:
            IconButton(symbol: "arrow.down.circle", help: "Downloads", shortcut: .showDownloads,
                       active: browser.libraryPane == .downloads || browser.downloads.activeCount > 0) {
                browser.openLibrary(.downloads)
            }
        case .newTab:
            IconButton(symbol: "plus", help: "New Tab", shortcut: .newTab) { browser.newTab(focusAddress: true) }
        case .copyLink:
            IconButton(symbol: "link", help: "Copy Address", shortcut: .copyPageURL) { model.perform(.copyPageURL) }
                .disabled(tab.showsNewTabPage)
        case .zoom:
            IconButton(symbol: "plus.magnifyingglass", help: "Zoom In", shortcut: .zoomIn) { browser.zoom(1) }
        }
    }

    private var overflowMenu: some View {
        Menu {
            Button("New Tab") { browser.newTab(focusAddress: true) }
            Button("New Private Tab") { browser.newTab(focusAddress: true, isPrivate: true) }
            if !browser.recentlyClosed.isEmpty {
                Menu("Recently Closed") {
                    ForEach(Array(browser.recentlyClosed.prefix(10).enumerated()), id: \.offset) { _, e in
                        Button(e.snapshot.title.isEmpty ? (e.snapshot.url?.host ?? "Tab") : e.snapshot.title) {
                            if let u = e.snapshot.url { browser.newTab(url: u) }
                        }
                    }
                }
            }
            Divider()
            if layout.compact || !visible(.forward) {
                Button("Forward") { tab.goForward() }.disabled(!tab.canGoForward)
            }
            Button(browser.selectedIsBookmarked ? "Remove Bookmark" : "Bookmark Page") { browser.toggleBookmarkForSelected() }
                .disabled(tab.showsNewTabPage)
            Button("Copy Address") { model.perform(.copyPageURL) }.disabled(tab.showsNewTabPage)
            Button("Find in Page…") { browser.showFind() }.disabled(tab.showsNewTabPage)
            Divider()
            Button("Bookmarks") { browser.openLibrary(.bookmarks) }
            Button("History") { browser.openLibrary(.history) }
            Button(browser.downloads.activeCount > 0 ? "Downloads (\(browser.downloads.activeCount))" : "Downloads") {
                browser.openLibrary(.downloads)
            }
            Divider()
            Menu("Zoom (\(Int((tab.zoom * 100).rounded()))%)") {
                Button("Zoom In") { browser.zoom(1) }
                Button("Zoom Out") { browser.zoom(-1) }
                Button("Actual Size") { browser.zoom(0) }
            }
            Menu("Tab Layout") {
                ForEach(TabLayout.allCases) { l in
                    Button {
                        settings.config.browser.tabLayout = l
                    } label: {
                        if settings.config.browser.tabLayout == l { Label(l.title, systemImage: "checkmark") } else { Text(l.title) }
                    }
                }
            }
            Divider()
            Button("Browser Settings…") { model.openSettings(category: .browser) }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: t.iconSize * 0.95, weight: .regular))
                .foregroundStyle(t.textSecondary)
                .frame(width: t.buttonSize, height: t.buttonSize)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(t.tooltips ? "More" : "")
    }
}

/// The address and search field: compact host while browsing, full address while editing.
struct AddressBar: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t
    @State private var editing = false

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if tab.isPrivate {
                    Image(systemName: "eye.slash")
                } else if !editing && !tab.showsNewTabPage && tab.url?.scheme == "https" {
                    Image(systemName: "lock.fill").font(.system(size: 9, weight: .semibold))
                } else {
                    Image(systemName: "magnifyingglass")
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(t.textTertiary)
            .frame(width: 14)

            CommandTextField(
                text: $browser.fieldText,
                placeholder: "Search or enter URL",
                font: t.uiNSFont(12.5),
                textColor: t.profile.colors.textPrimary.nsColor,
                placeholderColor: t.profile.colors.textSecondary.nsColor.withAlphaComponent(0.75),
                focusRequest: browser.addressFocusRequest,
                displayText: tab.showsNewTabPage ? "" : AddressResolver.displayText(for: tab.url),
                editingText: tab.showsNewTabPage ? "" : (tab.webView?.url ?? tab.url)?.absoluteString,
                inlineCompletion: { browser.inlineCompletion(for: $0) },
                onMove: { browser.moveHighlight($0) },
                onSubmit: { mods in browser.submit(browser.fieldText, modifiers: mods) },
                onCancel: {
                    if !browser.suggestions.isEmpty { browser.dismissSuggestions(); return true }
                    browser.focusWebContent()
                    return true
                },
                onFocusChange: { focused in
                    editing = focused
                    browser.isEditingAddress = focused
                    if !focused { browser.dismissSuggestions() }
                },
                onUserEdit: { text in browser.updateSuggestions(for: text, owner: .toolbar) }
            )
            .frame(height: 18)
        }
        .padding(.horizontal, 10)
        .frame(height: t.buttonSize)
        .frame(maxWidth: .infinity)
        .glass(.searchField, cornerRadius: min(CGFloat(t.surface(.searchField).cornerRadius), t.buttonSize / 2))
        .overlay(
            RoundedRectangle(cornerRadius: min(CGFloat(t.surface(.searchField).cornerRadius), t.buttonSize / 2), style: .continuous)
                .strokeBorder(t.accent.opacity(editing ? 0.55 : 0), lineWidth: 1.2)
        )
        .animation(t.quick, value: editing)
        .contentShape(Rectangle())
        .onTapGesture { browser.forceToolbarFocus() }
    }
}
