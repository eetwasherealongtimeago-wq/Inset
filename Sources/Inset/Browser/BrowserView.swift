import AppKit
import InsetCore
import SwiftUI

struct BrowserView: View {
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout
    @State private var revealChrome = false

    private var config: BrowserSettings { settings.config.browser }

    private var showsTabBar: Bool {
        if layout.focus { return false }
        if config.tabLayout == .hidden { return false }
        if config.hideSingleTab && browser.tabs.count <= 1 { return false }
        return true
    }

    var body: some View {
        let vertical = showsTabBar && config.tabLayout == .vertical && layout.width > 520
        HStack(spacing: 0) {
            if vertical {
                VerticalTabList()
                    .frame(width: min(CGFloat(config.verticalTabWidth), layout.width * 0.4))
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack(spacing: 0) {
                if showsTabBar && !vertical {
                    browserTabStrip
                        .padding(.horizontal, t.pad)
                        .padding(.top, t.pad * 0.75)
                        .glass(.tabBar, cornerRadius: 0)
                }
                if !layout.focus {
                    BrowserToolbar()
                        .padding(.horizontal, t.pad)
                        .padding(.vertical, t.pad * 0.6)
                        .glass(.toolbar, cornerRadius: 0)
                }
                contentArea
            }
        }
        .animation(t.snappy, value: showsTabBar)
        .animation(t.snappy, value: layout.focus)
    }

    private var browserTabStrip: some View {
        TabStrip(
            tabs: browser.tabs.map { tab in
                TabItemModel(id: tab.id, title: tab.displayTitle, host: tab.showsNewTabPage ? "" : tab.host,
                             isLoading: tab.isLoading, pinned: tab.pinned, isPrivate: tab.isPrivate,
                             symbol: tab.isSuspended ? "moon.zzz" : nil)
            },
            selectedID: browser.selected?.id,
            compact: config.tabLayout == .compact,
            onSelect: { id in
                if let tab = browser.tabs.first(where: { $0.id == id }) { browser.select(tab); model.focusActiveSection() }
            },
            onClose: { id in if let tab = browser.tabs.first(where: { $0.id == id }) { browser.close(tab) } },
            onNew: { browser.newTab(focusAddress: true) },
            onMove: { browser.moveTab($0, before: $1) },
            contextMenu: { id in BrowserTabMenu(id: id) }
        )
    }

    @ViewBuilder private var contentArea: some View {
        let margin = layout.focus ? 0 : CGFloat(config.contentMargin)
        ZStack(alignment: .top) {
            if let tab = browser.selected {
                if tab.showsNewTabPage {
                    NewTabPage(tab: tab)
                        .transition(.opacity)
                } else {
                    WebContent(tab: tab)
                        .padding(.horizontal, margin)
                        .padding(.bottom, margin)
                        .transition(.opacity)
                }
            }
            if layout.focus && !(browser.selected?.showsNewTabPage ?? true) {
                focusRevealStrip
            }
            if !browser.suggestions.isEmpty && browser.suggestionOwner == .toolbar {
                SuggestionList()
                    .frame(maxWidth: 620)
                    .padding(.horizontal, t.pad + (layout.compact ? 0 : t.buttonSize * 2))
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .zIndex(10)
            }
            if browser.findVisible {
                FindBar()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, margin + 10)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .zIndex(9)
            }
            if let pane = browser.libraryPane {
                HStack(spacing: 0) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { browser.libraryPane = nil }
                    LibraryPanel(pane: pane)
                        .frame(width: min(340, layout.width * 0.88))
                        .padding(.trailing, 8)
                        .padding(.bottom, 8)
                        .padding(.top, 4)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(11)
            }
        }
        .animation(t.gentle, value: browser.selected?.showsNewTabPage)
        .animation(t.quick, value: browser.suggestions.isEmpty)
        .animation(t.snappy, value: browser.libraryPane)
        .animation(t.quick, value: browser.findVisible)
    }

    /// In focus mode the toolbar slides in when the pointer reaches the top edge.
    private var focusRevealStrip: some View {
        VStack(spacing: 0) {
            if revealChrome {
                BrowserToolbar()
                    .padding(.horizontal, t.pad)
                    .padding(.vertical, t.pad * 0.6)
                    .background(t.elevated.opacity(0.97))
                    .overlay(alignment: .bottom) { Rectangle().fill(t.hairline).frame(height: 0.5) }
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Color.clear.frame(height: 6).contentShape(Rectangle())
            }
        }
        .onHover { h in withAnimation(t.quick) { revealChrome = h || browser.isEditingAddress } }
    }
}

/// Context menu for a browser tab.
struct BrowserTabMenu: View {
    @EnvironmentObject var browser: BrowserModel
    let id: UUID

    var body: some View {
        if let tab = browser.tabs.first(where: { $0.id == id }) {
            Button(tab.pinned ? "Unpin Tab" : "Pin Tab") { browser.togglePin(tab) }
            Button("Duplicate Tab") { browser.duplicate(tab) }
            Button("Reload") { tab.reloadOrStop() }.disabled(tab.showsNewTabPage)
            Button("Copy Address") {
                if let u = tab.url {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(u.absoluteString, forType: .string)
                }
            }
            .disabled(tab.showsNewTabPage)
            Divider()
            Button("Close Tab") { browser.close(tab) }
            Button("Close Other Tabs") { browser.closeOthers(than: tab) }.disabled(browser.tabs.count < 2)
            if !browser.recentlyClosed.isEmpty {
                Divider()
                Button("Reopen Closed Tab") { browser.reopenClosedTab() }
            }
        }
    }
}

/// Hosts the selected tab's WKWebView with rounded corners. No effects are
/// drawn over website content.
struct WebContent: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout

    var body: some View {
        let radius = layout.focus ? 0 : CGFloat(settings.config.browser.contentCornerRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            t.isDark ? Color(white: 0.08) : Color.white
            if let wv = tab.webView {
                HostedView(view: wv, visible: model.section == .browser)
            }
            if let error = tab.loadError {
                LoadErrorView(message: error, url: tab.url) { tab.reloadOrStop() }
            } else if tab.isSuspended || (tab.webView == nil && tab.url != nil) {
                VStack(spacing: 10) {
                    Image(systemName: "moon.zzz").font(.system(size: 22)).foregroundStyle(t.textTertiary)
                    TextButton(title: "Reload Page") { tab.resumeIfNeeded() }
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(t.hairline, lineWidth: layout.focus ? 0 : 0.5))
        .overlay(alignment: .top) {
            if tab.isLoading && tab.progress < 1 {
                GeometryReader { g in
                    Rectangle().fill(t.accent.opacity(0.85))
                        .frame(width: g.size.width * max(tab.progress, 0.06), height: 2)
                        .animation(t.gentle, value: tab.progress)
                }
                .frame(height: 2)
                .clipShape(shape)
                .allowsHitTesting(false)
            }
        }
    }
}

struct LoadErrorView: View {
    @Environment(\.tokens) private var t
    let message: String
    let url: URL?
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 26, weight: .light)).foregroundStyle(t.textTertiary)
            Text(message).font(t.ui(14, .medium)).foregroundStyle(t.text).multilineTextAlignment(.center)
            if let host = url?.host {
                Text(host).font(t.small).foregroundStyle(t.textTertiary)
            }
            TextButton(title: "Try Again", prominent: true, action: retry).padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(t.isDark ? Color(white: 0.08) : Color.white)
    }
}
