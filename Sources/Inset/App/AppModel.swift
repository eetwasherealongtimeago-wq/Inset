import AppKit
import Combine
import InsetCore
import SwiftUI

enum PanelState: String {
    case hidden, collapsed, expanded
}

/// Top-level interface state shared by the panel, browser, terminal and palette.
/// Transient state lives here; persistent preferences live in `SettingsStore`.
@MainActor
final class AppModel: ObservableObject {
    static private(set) var shared: AppModel!

    @Published var section: AppSection {
        didSet {
            guard section != oldValue else { return }
            SessionStore.shared.update { $0.section = section }
            if section == .terminal { terminals.ensureSession() }
            browser.isSectionVisible = section == .browser
            terminals.isSectionVisible = section == .terminal
            panel?.sectionDidChange()
            focusActiveSection()
        }
    }
    @Published var focusMode = false {
        didSet { SessionStore.shared.update { $0.focusMode = focusMode } }
    }
    @Published var showPalette = false
    @Published private(set) var panelState: PanelState = .hidden
    @Published var toast: String?
    @Published var hotKeyProblem: String?
    @Published var isWindowKey = false

    let settings = SettingsStore.shared
    let theme = ThemeManager.shared
    let power = PowerMonitor.shared
    let browser: BrowserModel
    let terminals: TerminalManager
    weak var panel: PanelController?
    weak var settingsWindow: SettingsWindowController?

    private let toastDebouncer = Debouncer()
    private var cancellables = Set<AnyCancellable>()

    init() {
        let session = SessionStore.shared.state
        let config = SettingsStore.shared.config
        switch config.general.startSection {
        case .last: section = session.section
        case .browser: section = .browser
        case .terminal: section = .terminal
        }
        focusMode = session.focusMode
        browser = BrowserModel(settings: SettingsStore.shared)
        terminals = TerminalManager(settings: SettingsStore.shared)
        AppModel.shared = self
        browser.isSectionVisible = section == .browser
        terminals.isSectionVisible = section == .terminal

        let restore = config.general.restoreSessions
        browser.restore(from: restore && config.browser.restoreTabs ? session : nil)
        terminals.restore(from: restore && config.terminal.restoreSessions ? session : nil,
                          startNow: section == .terminal)

        // Forward nested changes that the root view needs.
        theme.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    func setPanelState(_ s: PanelState) {
        guard s != panelState else { return }
        panelState = s
        browser.panelIsVisible = s == .expanded
        terminals.panelIsVisible = s == .expanded
    }

    // MARK: Focus

    func focusActiveSection() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.panel?.panel, window.isVisible else { return }
            switch self.section {
            case .browser: self.browser.focusContent(in: window)
            case .terminal:
                self.terminals.ensureSession()
                self.terminals.focusSelected(in: window)
            }
        }
    }

    /// Closes the innermost transient UI. Returns true if something closed.
    func dismissTransientUI() -> Bool {
        if showPalette {
            showPalette = false
            focusActiveSection()
            return true
        }
        switch section {
        case .browser: if browser.dismissTransient() { return true }
        case .terminal: if terminals.dismissTransient() { return true }
        }
        return false
    }

    func showToast(_ message: String) {
        withAnimation(theme.tokens.gentle) { toast = message }
        toastDebouncer.schedule(after: 2.4) { [weak self] in
            withAnimation(self?.theme.tokens.gentle) { self?.toast = nil }
        }
    }

    // MARK: Shortcut scopes

    var activeScopes: [ShortcutScope] {
        [section == .browser ? .browser : .terminal, .general]
    }

    // MARK: Actions

    func perform(_ action: ShortcutAction) {
        let anim = theme.tokens.snappy
        switch action {
        case .toggleInset: panel?.toggle()
        case .toggleCollapsed: panel?.toggleCollapsed()
        case .globalBrowser: section = .browser; panel?.show()
        case .globalTerminal: section = .terminal; panel?.show()
        case .hidePanel, .hideFromTerminal: panel?.hide()
        case .collapsePanel: panel?.collapse()
        case .toggleSection: withAnimation(anim) { section = section == .browser ? .terminal : .browser }
        case .showBrowser: withAnimation(anim) { section = .browser }
        case .showTerminal: withAnimation(anim) { section = .terminal }
        case .openSettings: openSettings()
        case .toggleFocusMode: withAnimation(anim) { focusMode.toggle() }
        case .toggleAlwaysOnTop:
            settings.config.panel.alwaysOnTop.toggle()
            showToast(settings.config.panel.alwaysOnTop ? "Always on Top" : "Normal Window Level")
        case .commandPalette:
            guard settings.config.interface.commandPalette else { return }
            withAnimation(theme.tokens.quick) { showPalette.toggle() }
            if !showPalette { focusActiveSection() }

        case .newTab: browser.newTab(focusAddress: true)
        case .newPrivateTab: browser.newTab(focusAddress: true, isPrivate: true)
        case .closeTab: browser.closeSelected(); focusActiveSection()
        case .reopenClosedTab: browser.reopenClosedTab()
        case .nextTab: browser.cycle(1); focusActiveSection()
        case .previousTab: browser.cycle(-1); focusActiveSection()
        case .tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .tab9:
            browser.select(number: action.tabNumber ?? 1); focusActiveSection()
        case .focusAddressBar: browser.requestAddressFocus()
        case .back: browser.selected?.goBack()
        case .forward: browser.selected?.goForward()
        case .reload: browser.selected?.reloadOrStop()
        case .findInPage: browser.showFind()
        case .bookmarkPage: browser.toggleBookmarkForSelected()
        case .showBookmarks: browser.openLibrary(.bookmarks)
        case .showHistory: browser.openLibrary(.history)
        case .showDownloads: browser.openLibrary(.downloads)
        case .zoomIn: browser.zoom(1)
        case .zoomOut: browser.zoom(-1)
        case .zoomReset: browser.zoom(0)
        case .copyPageURL:
            if browser.copySelectedURL() { showToast("Address Copied") }
        case .searchTabs:
            withAnimation(theme.tokens.quick) { showPalette = true }

        case .newSession: terminals.newSession(); focusActiveSection()
        case .closeSession: terminals.closeSelectedPane(); focusActiveSection()
        case .nextSession: terminals.cycle(1); focusActiveSection()
        case .previousSession: terminals.cycle(-1); focusActiveSection()
        case .splitRight: terminals.split(.horizontal); focusActiveSection()
        case .splitDown: terminals.split(.vertical); focusActiveSection()
        case .focusNextPane: terminals.focusNextPane(); focusActiveSection()
        case .searchTerminal: terminals.showSearch()
        case .clearTerminal: terminals.activeSession?.clear()
        case .terminalZoomIn: terminals.zoom(1)
        case .terminalZoomOut: terminals.zoom(-1)
        case .terminalZoomReset: terminals.zoom(0)
        }
    }

    func openSettings(category: InsetConfiguration.Category? = nil) {
        settingsWindow?.show(category: category)
    }

    // MARK: Lifecycle

    /// Work that would be lost by quitting.
    var activeWorkDescription: String? {
        var parts: [String] = []
        let running = terminals.busySessionCount
        if running > 0 { parts.append("\(running) terminal \(running == 1 ? "session is" : "sessions are") running a program") }
        let downloads = browser.downloads.activeCount
        if downloads > 0 { parts.append("\(downloads) \(downloads == 1 ? "download is" : "downloads are") in progress") }
        return parts.isEmpty ? nil : parts.joined(separator: " and ")
    }

    func saveSession() {
        SessionStore.shared.update { s in
            s.section = section
            s.focusMode = focusMode
            browser.snapshot(into: &s)
            terminals.snapshot(into: &s)
        }
        SessionStore.shared.flush()
        browser.library.flush()
        settings.saveNow()
    }

    func shutdown() {
        saveSession()
        terminals.terminateAll()
    }
}
