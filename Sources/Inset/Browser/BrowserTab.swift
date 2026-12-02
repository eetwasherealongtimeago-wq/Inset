import AppKit
import Combine
import InsetCore
import WebKit

/// One browser tab. The WKWebView is created lazily (the new-tab page needs
/// none) and released when the tab is suspended to save memory.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let isPrivate: Bool
    weak var owner: BrowserModel?

    @Published private(set) var webView: WKWebView?
    @Published var title: String
    @Published var url: URL?
    @Published var pinned = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var isSecure = false
    @Published var loadError: String?
    /// True while the tab shows Inset's new-tab page instead of a website.
    @Published var showsNewTabPage: Bool
    @Published private(set) var isSuspended = false
    @Published var zoom: Double

    var lastActive = Date()
    private var failedURL: URL?
    private var observations: [NSKeyValueObservation] = []
    /// Configuration supplied by WebKit for window.open() tabs.
    private var providedConfiguration: WKWebViewConfiguration?

    init(owner: BrowserModel, isPrivate: Bool, url: URL? = nil, title: String = "New Tab", zoom: Double = 1,
         configuration: WKWebViewConfiguration? = nil) {
        self.owner = owner
        self.isPrivate = isPrivate
        self.url = url
        self.title = title
        self.zoom = zoom
        self.showsNewTabPage = url == nil && configuration == nil
        self.providedConfiguration = configuration
        super.init()
        if configuration != nil { _ = ensureWebView() }
    }

    var displayTitle: String {
        if showsNewTabPage { return "New Tab" }
        if !title.isEmpty { return title }
        return url?.host ?? "Loading…"
    }

    var host: String { url?.host ?? "" }

    // MARK: Web view lifecycle

    @discardableResult
    func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let config = providedConfiguration ?? owner?.makeConfiguration(isPrivate: isPrivate) ?? WKWebViewConfiguration()
        providedConfiguration = nil
        let wv = InsetWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsMagnification = true
        wv.pageZoom = zoom
        owner?.applyWebsiteAppearance(to: wv)
        observe(wv)
        webView = wv
        isSuspended = false
        return wv
    }

    private func observe(_ wv: WKWebView) {
        observations = [
            wv.observe(\.title, options: [.new]) { [weak self] wv, _ in
                let t = wv.title
                Task { @MainActor in self?.syncTitle(t) }
            },
            wv.observe(\.url, options: [.new]) { [weak self] wv, _ in
                let u = wv.url
                Task { @MainActor in
                    guard let self, let u, u.absoluteString != "about:blank" else { return }
                    self.url = u
                    self.showsNewTabPage = false
                }
            },
            wv.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                let v = wv.canGoBack
                Task { @MainActor in self?.canGoBack = v }
            },
            wv.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                let v = wv.canGoForward
                Task { @MainActor in self?.canGoForward = v }
            },
            wv.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                let v = wv.isLoading
                Task { @MainActor in self?.isLoading = v }
            },
            wv.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                let v = wv.estimatedProgress
                Task { @MainActor in self?.progress = v }
            },
            wv.observe(\.hasOnlySecureContent, options: [.new]) { [weak self] wv, _ in
                let v = wv.hasOnlySecureContent
                Task { @MainActor in self?.isSecure = v }
            },
        ]
    }

    private func syncTitle(_ newTitle: String?) {
        let t = (newTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty {
            title = t
            if let url, !isPrivate { owner?.library.updateTitle(t, for: url) }
        } else if let host = url?.host {
            title = host
        }
    }

    /// Releases the web view, keeping the address and title so it can be restored.
    func suspend() {
        guard let wv = webView, !showsNewTabPage else { return }
        url = wv.url ?? url
        zoom = wv.pageZoom
        tearDownWebView()
        isSuspended = true
        isLoading = false
        progress = 0
        Log.debug("Suspended tab \(host)")
    }

    /// Reloads a suspended (or restored-at-launch) tab.
    func resumeIfNeeded() {
        guard webView == nil, !showsNewTabPage, let url else { return }
        isSuspended = false
        load(url)
    }

    private func tearDownWebView() {
        observations.removeAll()
        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.uiDelegate = nil
            wv.removeFromSuperview()
        }
        webView = nil
    }

    func close() {
        tearDownWebView()
    }

    // MARK: Navigation

    func load(_ url: URL) {
        showsNewTabPage = false
        loadError = nil
        self.url = url
        let wv = ensureWebView()
        if url.isFileURL {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            wv.load(URLRequest(url: url))
        }
    }

    func reloadOrStop() {
        if isLoading {
            webView?.stopLoading()
        } else if loadError != nil, let failed = failedURL ?? url {
            load(failed)
        } else if let wv = webView {
            wv.reload()
        } else {
            resumeIfNeeded()
        }
    }

    func goBack() {
        if let wv = webView, wv.canGoBack { wv.goBack() }
    }

    func goForward() {
        if let wv = webView, wv.canGoForward { wv.goForward() }
    }

    func showNewTabPage() {
        webView?.stopLoading()
        showsNewTabPage = true
        loadError = nil
        title = "New Tab"
    }

    func setZoom(_ z: Double) {
        zoom = z
        webView?.pageZoom = z
    }

    var snapshot: TabSnapshot {
        TabSnapshot(title: title, url: showsNewTabPage ? nil : (webView?.url ?? url), pinned: pinned, zoom: zoom)
    }

    /// Whether suspending this tab now would interrupt something (media, capture).
    func checkBusy(_ completion: @escaping @MainActor (Bool) -> Void) {
        guard let wv = webView else { completion(false); return }
        if wv.cameraCaptureState != .none || wv.microphoneCaptureState != .none { completion(true); return }
        wv.requestMediaPlaybackState { state in
            Task { @MainActor in completion(state == .playing) }
        }
    }
}

/// WKWebView with an Inset context-menu addition ("Open Link in New Tab" already exists in WebKit's menu).
final class InsetWebView: WKWebView {
    override var mouseDownCanMoveWindow: Bool { false }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        for item in menu.items {
            // WebKit's "Open Link in New Window" would try to make a window; make it a tab.
            if item.identifier?.rawValue == "WKMenuItemIdentifierOpenLinkInNewWindow" {
                item.title = "Open Link in New Tab"
            }
            if item.identifier?.rawValue == "WKMenuItemIdentifierDownloadLinkedFile" {
                item.title = "Download Linked File"
            }
        }
        menu.addItem(.separator())
        let copy = NSMenuItem(title: "Copy Page Address", action: #selector(copyPageAddress), keyEquivalent: "")
        copy.target = self
        menu.addItem(copy)
    }

    @objc private func copyPageAddress() {
        guard let url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }
}

// MARK: - WKNavigationDelegate

extension BrowserTab: WKNavigationDelegate {
    private static let webSchemes: Set<String> = ["http", "https", "file", "about", "data", "blob", "javascript"]

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download, preferences)
            return
        }
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow, preferences)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if !BrowserTab.webSchemes.contains(scheme) {
            // mailto:, tel:, app links… are handed to macOS, but only when the user clicked them.
            // Websites can never reach Inset's terminal: no custom scheme is registered or honoured.
            if navigationAction.navigationType == .linkActivated {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel, preferences)
            return
        }
        // ⌘-click / middle-click opens a background tab (⇧ selects it).
        if navigationAction.navigationType == .linkActivated,
           navigationAction.modifierFlags.contains(.command) || navigationAction.buttonNumber == 2 {
            owner?.newTab(url: url, select: navigationAction.modifierFlags.contains(.shift), isPrivate: isPrivate)
            decisionHandler(.cancel, preferences)
            return
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().hasPrefix("attachment") {
            decisionHandler(.download)
            return
        }
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        owner?.downloads.track(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        owner?.downloads.track(download)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        showsNewTabPage = false
        loadError = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url, !isPrivate {
            owner?.recordVisit(url: url, title: webView.title ?? "")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error, for: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error, for: webView)
    }

    private func handle(_ error: Error, for webView: WKWebView) {
        let ns = error as NSError
        // Cancelled navigations and "frame load interrupted" (downloads, policy changes) aren't failures.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && (ns.code == 102 || ns.code == 204) { return }
        failedURL = (ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url ?? url
        loadError = BrowserTab.friendlyMessage(for: ns)
    }

    static func friendlyMessage(for error: NSError) -> String {
        guard error.domain == NSURLErrorDomain else { return error.localizedDescription }
        switch error.code {
        case NSURLErrorNotConnectedToInternet: return "You're offline."
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "This site can't be found."
        case NSURLErrorTimedOut: return "The site took too long to respond."
        case NSURLErrorCannotConnectToHost: return "The site refused the connection."
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateNotYetValid, NSURLErrorServerCertificateHasUnknownRoot:
            return "A secure connection couldn't be established."
        default: return error.localizedDescription
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - WKUIDelegate

extension BrowserTab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target=_blank and window.open(): a new tab sharing the required configuration.
        guard let owner else { return nil }
        let tab = owner.newTab(select: true, isPrivate: isPrivate, configuration: configuration)
        return tab.webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        owner?.close(self)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = makeAlert(message: message, frame: frame)
        alert.addButton(withTitle: "OK")
        present(alert) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = makeAlert(message: message, frame: frame)
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        present(alert) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = makeAlert(message: prompt, frame: frame)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        present(alert) { completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil) }
        alert.window.initialFirstResponder = field
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        if let window = webView.window {
            panel.beginSheetModal(for: window) { response in
                Task { @MainActor in completionHandler(response == .OK ? panel.urls : nil) }
            }
        } else {
            completionHandler(panel.runModal() == .OK ? panel.urls : nil)
        }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard let owner else { decisionHandler(.deny); return }
        owner.decideMediaPermission(host: origin.host, type: type, in: webView.window, decisionHandler: decisionHandler)
    }

    private func makeAlert(message: String, frame: WKFrameInfo) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = frame.securityOrigin.host.isEmpty ? "This page says" : "\(frame.securityOrigin.host) says"
        alert.informativeText = message
        alert.alertStyle = .informational
        return alert
    }

    private func present(_ alert: NSAlert, completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        if let window = webView?.window {
            alert.beginSheetModal(for: window) { response in
                Task { @MainActor in completion(response) }
            }
        } else {
            completion(alert.runModal())
        }
    }
}
