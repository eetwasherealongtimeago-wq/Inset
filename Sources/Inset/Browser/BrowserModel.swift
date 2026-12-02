import AppKit
import Combine
import InsetCore
import WebKit

enum LibraryPane: String, CaseIterable, Identifiable {
    case bookmarks, history, downloads
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .bookmarks: return "bookmark"
        case .history: return "clock"
        case .downloads: return "arrow.down.circle"
        }
    }
}

/// Which search field the suggestion list belongs to.
enum SearchFieldOwner { case toolbar, newTab }

/// All browser state: tabs, shared web configuration, search assistance,
/// library, downloads, permissions and tab suspension.
@MainActor
final class BrowserModel: ObservableObject {
    @Published private(set) var tabs: [BrowserTab] = []
    @Published var selectedID: UUID? {
        didSet {
            guard selectedID != oldValue else { return }
            if let old = tabs.first(where: { $0.id == oldValue }) { old.lastActive = Date() }
            selected?.lastActive = Date()
            selected?.resumeIfNeeded()
            dismissSuggestions()
            findVisible = false
        }
    }
    @Published var libraryPane: LibraryPane?
    @Published var findVisible = false
    @Published var findQuery = ""
    @Published var findNoMatch = false

    // Search assistance
    @Published var fieldText = ""
    @Published private(set) var suggestions: [Suggestion] = []
    @Published var highlighted = -1
    @Published private(set) var suggestionOwner: SearchFieldOwner = .toolbar
    @Published private(set) var addressFocusRequest = 0
    @Published private(set) var newTabFocusRequest = 0
    @Published var isEditingAddress = false

    var isSectionVisible = true
    var panelIsVisible = false {
        didSet { if panelIsVisible { selected?.resumeIfNeeded() } }
    }

    let settings: SettingsStore
    let library = LibraryModel()
    let downloads = DownloadManager()
    private var closed = ClosedTabStack()
    private var tabSubscriptions: [UUID: AnyCancellable] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var suspensionTimer: Timer?
    private var memorySource: DispatchSourceMemoryPressure?
    private var remoteTask: URLSessionDataTask?
    private var remoteResults: [String] = []
    private var remoteQuery = ""
    private let remoteDebouncer = Debouncer()
    private lazy var privateDataStore = WKWebsiteDataStore.nonPersistent()
    private let processPool = WKProcessPool()

    init(settings: SettingsStore) {
        self.settings = settings
        library.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        downloads.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.$config.map(\.browser.websiteAppearance).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyWebsiteAppearanceToAll() } }
            .store(in: &cancellables)
        ThemeManager.shared.$tokens.map(\.isDark).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyWebsiteAppearanceToAll() } }
            .store(in: &cancellables)
        settings.$config.map { $0.performance.effective.suspendTabs }.removeDuplicates()
            .sink { [weak self] on in DispatchQueue.main.async { self?.configureSuspension(on) } }
            .store(in: &cancellables)
        installMemoryPressureHandler()
    }

    var config: BrowserSettings { settings.config.browser }

    var selected: BrowserTab? {
        tabs.first { $0.id == selectedID } ?? tabs.first
    }

    // MARK: Web configuration

    func makeConfiguration(isPrivate: Bool) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = isPrivate ? privateDataStore : .default()
        config.processPool = processPool
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = [.video]
        config.preferences.javaScriptCanOpenWindowsAutomatically = !self.config.blockPopups
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.isFraudulentWebsiteWarningEnabled = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        // Identify as a current WebKit browser so sites serve their full experience.
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        return config
    }

    func applyWebsiteAppearance(to webView: WKWebView) {
        switch config.websiteAppearance {
        case .matchInset: webView.appearance = ThemeManager.shared.nsAppearance
        case .light: webView.appearance = NSAppearance(named: .aqua)
        case .dark: webView.appearance = NSAppearance(named: .darkAqua)
        }
        webView.underPageBackgroundColor = ThemeManager.shared.tokens.profile.material.baseColor.nsColor
    }

    private func applyWebsiteAppearanceToAll() {
        for tab in tabs { if let wv = tab.webView { applyWebsiteAppearance(to: wv) } }
    }

    // MARK: Session

    func restore(from session: SessionState?) {
        if let session, !session.tabs.isEmpty {
            for snap in session.tabs {
                let tab = BrowserTab(owner: self, isPrivate: false, url: snap.url, title: snap.title,
                                     zoom: snap.zoom)
                tab.pinned = snap.pinned
                attach(tab, at: tabs.count)
            }
            // Restored tabs stay unloaded until they are selected.
            let index = min(max(session.selectedTab, 0), tabs.count - 1)
            selectedID = tabs[index].id
        } else {
            newTab(focusAddress: false)
        }
    }

    func snapshot(into state: inout SessionState) {
        let persistent = tabs.filter { !$0.isPrivate }
        state.tabs = persistent.map(\.snapshot)
        state.selectedTab = persistent.firstIndex { $0.id == selected?.id } ?? 0
    }

    // MARK: Tabs

    @discardableResult
    func newTab(url: URL? = nil, focusAddress: Bool = false, select: Bool = true, isPrivate: Bool = false,
                configuration: WKWebViewConfiguration? = nil) -> BrowserTab {
        let tab = BrowserTab(owner: self, isPrivate: isPrivate, zoom: config.defaultZoom, configuration: configuration)
        let index: Int
        if let current = tabs.firstIndex(where: { $0.id == selectedID }), url != nil || configuration != nil {
            index = current + 1
        } else {
            index = tabs.count
        }
        attach(tab, at: index)
        if select { selectedID = tab.id }
        if let url {
            tab.load(url)
        } else if configuration == nil, let home = homeURL {
            tab.load(home)
        }
        if focusAddress && url == nil && configuration == nil { requestSearchFocus() }
        return tab
    }

    private func attach(_ tab: BrowserTab, at index: Int) {
        tabSubscriptions[tab.id] = Publishers.MergeMany(
            tab.$title.map { _ in () }.eraseToAnyPublisher(),
            tab.$isLoading.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            tab.$showsNewTabPage.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            tab.$url.map { _ in () }.eraseToAnyPublisher(),
            tab.$pinned.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            tab.$webView.map { _ in () }.eraseToAnyPublisher()
        )
        .sink { [weak self] in self?.objectWillChange.send() }
        // Pinned tabs stay at the front.
        var i = min(max(index, 0), tabs.count)
        let pinnedCount = tabs.filter(\.pinned).count
        if !tab.pinned { i = max(i, pinnedCount) }
        tabs.insert(tab, at: i)
    }

    private var homeURL: URL? {
        let h = config.homePage.trimmingCharacters(in: .whitespaces)
        guard !h.isEmpty else { return nil }
        return AddressResolver.resolve(h, engine: config.defaultEngine)
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        if !tab.isPrivate { closed.push(tab.snapshot, index: index) }
        tab.close()
        tabSubscriptions[tab.id] = nil
        tabs.remove(at: index)
        if tabs.isEmpty {
            newTab(focusAddress: true)
        } else if selectedID == tab.id {
            selectedID = tabs[min(index, tabs.count - 1)].id
        }
    }

    func closeSelected() {
        if let tab = selected { close(tab) }
    }

    func closeOthers(than tab: BrowserTab) {
        for t in tabs where t.id != tab.id && !t.pinned { close(t) }
    }

    func reopenClosedTab() {
        guard let entry = closed.pop(), let url = entry.snapshot.url else { return }
        let tab = BrowserTab(owner: self, isPrivate: false, url: url, title: entry.snapshot.title, zoom: entry.snapshot.zoom)
        attach(tab, at: entry.index)
        selectedID = tab.id
        tab.resumeIfNeeded()
    }

    var recentlyClosed: [ClosedTabStack.Entry] { closed.recent }

    func duplicate(_ tab: BrowserTab) {
        guard let url = tab.url, !tab.showsNewTabPage else { newTab(); return }
        let copy = newTab(url: url, select: true, isPrivate: tab.isPrivate)
        copy.setZoom(tab.zoom)
    }

    func togglePin(_ tab: BrowserTab) {
        guard let i = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tab.pinned.toggle()
        tabs.remove(at: i)
        let pinnedCount = tabs.filter(\.pinned).count
        tabs.insert(tab, at: tab.pinned ? pinnedCount : pinnedCount)
    }

    func select(_ tab: BrowserTab) {
        selectedID = tab.id
    }

    func cycle(_ delta: Int) {
        guard let i = tabs.firstIndex(where: { $0.id == selected?.id }), !tabs.isEmpty else { return }
        selectedID = tabs[(i + delta + tabs.count) % tabs.count].id
    }

    func select(number: Int) {
        guard !tabs.isEmpty else { return }
        let i = number >= 9 ? tabs.count - 1 : min(number - 1, tabs.count - 1)
        selectedID = tabs[i].id
    }

    func moveTab(_ id: UUID, before target: UUID) {
        guard id != target, let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs.remove(at: from)
        let to = tabs.firstIndex(where: { $0.id == target }) ?? tabs.count
        tabs.insert(tab, at: to)
    }

    // MARK: Navigation

    func open(_ url: URL, inNewTab: Bool = false) {
        dismissSuggestions()
        libraryPane = nil
        if inNewTab || selected == nil {
            newTab(url: url, isPrivate: selected?.isPrivate ?? false)
        } else {
            selected?.load(url)
        }
        focusWebContent()
    }

    /// Opens what was typed: an address, a keyword search or a default-engine search.
    func submit(_ text: String, modifiers: NSEvent.ModifierFlags) {
        let newTab = modifiers.contains(.command)
        if suggestions.indices.contains(highlighted) {
            choose(suggestions[highlighted], newTab: newTab)
            return
        }
        let input = text.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else { return }
        var engine = config.defaultEngine
        var query = input
        if config.searchAssist.keywordShortcuts, let (e, rest) = SearchAssistant.keywordEngine(for: input, engines: config.engines) {
            engine = e
            query = rest
        }
        if SearchAssistant.looksLikeAddress(input), let url = AddressResolver.resolve(input, engine: engine) {
            open(url, inNewTab: newTab)
        } else if let url = engine.searchURL(for: query) {
            recordSearch(query)
            open(url, inNewTab: newTab)
        }
    }

    func choose(_ s: Suggestion, newTab: Bool = false) {
        if s.kind == .openTab, let id = s.tabID, let tab = tabs.first(where: { $0.id == id }) {
            // Switching to an existing tab; drop the empty new-tab page we came from.
            let from = selected
            select(tab)
            if let from, from.id != tab.id, from.showsNewTabPage { close(from) }
            dismissSuggestions()
            focusWebContent()
            return
        }
        if let q = s.query { recordSearch(q) }
        if let url = s.url { open(url, inNewTab: newTab) }
    }

    private func recordSearch(_ query: String) {
        guard !(selected?.isPrivate ?? false), config.searchAssist.recentSearches else { return }
        library.recordSearch(query)
    }

    func focusWebContent() {
        guard let window = AppModel.shared?.panel?.panel else { return }
        Task { @MainActor [weak self] in
            if let wv = self?.selected?.webView { window.makeFirstResponder(wv) }
        }
    }

    func focusContent(in window: NSWindow) {
        guard let tab = selected else { return }
        if tab.showsNewTabPage {
            requestSearchFocus()
        } else if let wv = tab.webView {
            window.makeFirstResponder(wv)
        }
    }

    /// Focuses whichever search field is appropriate for the current tab.
    func requestSearchFocus() {
        if usesNewTabSearch { newTabFocusRequest += 1 } else { addressFocusRequest += 1 }
    }

    func requestAddressFocus() {
        AppModel.shared?.section = .browser
        if usesNewTabSearch { newTabFocusRequest += 1 } else { addressFocusRequest += 1 }
    }

    func forceToolbarFocus() { addressFocusRequest += 1 }

    var usesNewTabSearch: Bool {
        (selected?.showsNewTabPage ?? false) && config.newTab.searchField
    }

    func prepareForHide() {
        dismissSuggestions()
    }

    // MARK: Search assistance

    func updateSuggestions(for text: String, owner: SearchFieldOwner) {
        suggestionOwner = owner
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { dismissSuggestions(); return }
        let assist = config.searchAssist
        let openTabs = tabs.compactMap { t -> OpenTabInfo? in
            guard t.id != selected?.id, !t.showsNewTabPage, let u = t.url else { return nil }
            return OpenTabInfo(id: t.id, title: t.title, url: u)
        }
        let context = SearchAssistant.Context(library: library.data, openTabs: openTabs, engines: config.engines,
                                              defaultEngine: config.defaultEngine, settings: assist,
                                              remote: remoteQuery == trimmed ? remoteResults : [])
        let result = SearchAssistant.suggest(trimmed, context: context)
        suggestions = assist.enabled || result.suggestions.count > 1 ? result.suggestions : []
        if !assist.enabled { suggestions = [] }
        highlighted = suggestions.isEmpty ? -1 : 0
        if assist.enabled && assist.remote && !(selected?.isPrivate ?? false) { fetchRemote(trimmed) }
    }

    func inlineCompletion(for text: String) -> String? {
        let a = config.searchAssist
        guard a.enabled, a.inlineAutocomplete, a.domainCompletion else { return nil }
        let context = SearchAssistant.Context(library: library.data, openTabs: [], engines: config.engines,
                                              defaultEngine: config.defaultEngine, settings: a)
        return SearchAssistant.suggest(text, context: context).inlineCompletion
    }

    func moveHighlight(_ delta: Int) -> Bool {
        guard !suggestions.isEmpty else { return false }
        highlighted = min(max(highlighted + delta, -1), suggestions.count - 1)
        return true
    }

    func dismissSuggestions() {
        if !suggestions.isEmpty { suggestions = [] }
        highlighted = -1
        remoteTask?.cancel()
        remoteDebouncer.cancel()
    }

    /// Only the typed text is sent to the search engine — never history,
    /// bookmarks, open tabs or anything from the terminal.
    private func fetchRemote(_ query: String) {
        guard let url = config.defaultEngine.suggestURL(for: query) else { return }
        remoteDebouncer.schedule(after: 0.18) { [weak self] in
            guard let self else { return }
            self.remoteTask?.cancel()
            var request = URLRequest(url: url, timeoutInterval: 3)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let task = URLSession.shared.dataTask(with: request) { data, _, _ in
                guard let data else { return }
                let list = SearchAssistant.parseRemoteSuggestions(data)
                Task { @MainActor [weak self] in
                    guard let self, self.fieldText.trimmingCharacters(in: .whitespaces) == query else { return }
                    self.remoteQuery = query
                    self.remoteResults = list
                    self.updateSuggestions(for: query, owner: self.suggestionOwner)
                }
            }
            self.remoteTask = task
            task.resume()
        }
    }

    // MARK: Find in page

    func showFind() {
        guard let tab = selected, !tab.showsNewTabPage else { return }
        findVisible = true
    }

    func find(_ text: String, backwards: Bool = false) {
        guard let wv = selected?.webView, !text.isEmpty else { findNoMatch = false; return }
        let cfg = WKFindConfiguration()
        cfg.backwards = backwards
        cfg.wraps = true
        cfg.caseSensitive = false
        wv.find(text, configuration: cfg) { [weak self] result in
            Task { @MainActor in self?.findNoMatch = !result.matchFound }
        }
    }

    func closeFind() {
        findVisible = false
        findNoMatch = false
        focusWebContent()
    }

    /// Escape handling for browser-local UI. Returns true if something closed.
    func dismissTransient() -> Bool {
        if !suggestions.isEmpty { dismissSuggestions(); return true }
        if findVisible { closeFind(); return true }
        if libraryPane != nil { libraryPane = nil; return true }
        return false
    }

    // MARK: Library

    func openLibrary(_ pane: LibraryPane) {
        AppModel.shared?.section = .browser
        libraryPane = libraryPane == pane ? nil : pane
        if pane == .downloads { downloads.hasUnseenCompletion = false }
    }

    func toggleBookmarkForSelected() {
        guard let tab = selected, let url = tab.url, !tab.showsNewTabPage else { return }
        library.toggleBookmark(title: tab.title, url: url)
        AppModel.shared?.showToast(library.bookmarks.contains(url) ? "Bookmarked" : "Bookmark Removed")
    }

    var selectedIsBookmarked: Bool {
        guard let url = selected?.url, selected?.showsNewTabPage == false else { return false }
        return library.bookmarks.contains(url)
    }

    func copySelectedURL() -> Bool {
        guard let tab = selected, !tab.showsNewTabPage, let url = tab.webView?.url ?? tab.url else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        return true
    }

    func recordVisit(url: URL, title: String) {
        guard config.recordHistory else { return }
        library.recordVisit(url: url, title: title, limit: config.historyLimit)
    }

    // MARK: Zoom

    func zoom(_ direction: Int) {
        guard let tab = selected else { return }
        let steps: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
        let current = tab.zoom
        var next = config.defaultZoom
        if direction > 0 { next = steps.first { $0 > current + 0.001 } ?? steps.last! }
        if direction < 0 { next = steps.last { $0 < current - 0.001 } ?? steps.first! }
        tab.setZoom(next)
        AppModel.shared?.showToast("\(Int((next * 100).rounded()))%")
    }

    // MARK: Permissions

    func decideMediaPermission(host: String, type: WKMediaCaptureType, in window: NSWindow?,
                               decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let perms = config.permissions(for: host)
        let wantsCamera = type == .camera || type == .cameraAndMicrophone
        let wantsMic = type == .microphone || type == .cameraAndMicrophone
        let decisions = [wantsCamera ? perms.camera : nil, wantsMic ? perms.microphone : nil].compactMap { $0 }
        if decisions.contains(.deny) { decisionHandler(.deny); return }
        if decisions.allSatisfy({ $0 == .allow }) { decisionHandler(.grant); return }

        let what = wantsCamera && wantsMic ? "camera and microphone" : (wantsCamera ? "camera" : "microphone")
        let alert = NSAlert()
        alert.messageText = "Allow \(host.isEmpty ? "this page" : host) to use your \(what)?"
        alert.informativeText = "You can change this later in Settings → Browser → Website Permissions."
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Don't Allow")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Remember for this site"
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            let allow = response == .alertFirstButtonReturn
            if alert.suppressionButton?.state == .on, let self, !host.isEmpty {
                self.settings.update { c in
                    var p = c.browser.permissions(for: host)
                    if wantsCamera { p.camera = allow ? .allow : .deny }
                    if wantsMic { p.microphone = allow ? .allow : .deny }
                    c.browser.sitePermissions[host.lowercased()] = p
                }
            }
            decisionHandler(allow ? .grant : .deny)
        }
        if let window {
            alert.beginSheetModal(for: window) { r in Task { @MainActor in finish(r) } }
        } else {
            finish(alert.runModal())
        }
    }

    // MARK: Clearing data

    func clearCookies() async {
        let types: Set<String> = [WKWebsiteDataTypeCookies, WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage,
                                  WKWebsiteDataTypeIndexedDBDatabases, WKWebsiteDataTypeWebSQLDatabases]
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
    }

    func clearCache() async {
        let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache,
                                  WKWebsiteDataTypeOfflineWebApplicationCache]
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
    }

    // MARK: Suspension

    private func configureSuspension(_ enabled: Bool) {
        suspensionTimer?.invalidate()
        suspensionTimer = nil
        guard enabled else { return }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.suspendIdleTabs() }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        suspensionTimer = t
    }

    private func suspendIdleTabs(force: Bool = false) {
        let perf = settings.config.performance.effective
        let limit = perf.suspendAfterMinutes * 60
        let now = Date()
        for tab in tabs where tab.id != selected?.id && tab.webView != nil && !tab.showsNewTabPage {
            guard force || now.timeIntervalSince(tab.lastActive) > limit else { continue }
            if downloads.items.contains(where: { $0.isActive }) && tab.isLoading { continue }
            tab.checkBusy { busy in
                if !busy { tab.suspend() }
            }
        }
    }

    private func installMemoryPressureHandler() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                guard let self, self.settings.config.performance.effective.suspendOnMemoryPressure else { return }
                Log.info("Memory pressure: suspending background tabs")
                self.suspendIdleTabs(force: true)
            }
        }
        source.resume()
        memorySource = source
    }
}
