import AppKit
import Combine
import InsetCore

enum SplitAxis: String { case horizontal, vertical }

/// A terminal tab: one session, or several split panes.
@MainActor
final class TerminalTab: ObservableObject, Identifiable {
    let id = UUID()
    @Published var panes: [TerminalSession]
    @Published var axis: SplitAxis = .horizontal
    @Published var focusedPaneID: UUID
    private var subs: [AnyCancellable] = []

    init(session: TerminalSession) {
        panes = [session]
        focusedPaneID = session.id
        watch(session)
    }

    var focused: TerminalSession { panes.first { $0.id == focusedPaneID } ?? panes[0] }
    var title: String { focused.title }
    var hasUnseenOutput: Bool { panes.contains { $0.hasUnseenOutput } }
    var isRunning: Bool { panes.contains { $0.isRunning } }

    func watch(_ s: TerminalSession) {
        subs.append(s.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() })
        s.onFocus = { [weak self, weak s] in
            guard let self, let s, self.focusedPaneID != s.id else { return }
            self.focusedPaneID = s.id
        }
    }
}

/// All terminal tabs and sessions.
@MainActor
final class TerminalManager: ObservableObject {
    @Published private(set) var tabs: [TerminalTab] = []
    @Published var selectedID: UUID? {
        didSet { updateVisibility() }
    }
    @Published var searchVisible = false
    @Published var searchQuery = ""
    @Published private(set) var searchPosition: (Int, Int) = (0, 0)
    @Published var renamingTabID: UUID?

    var isSectionVisible = false { didSet { updateVisibility() } }
    var panelIsVisible = false { didSet { updateVisibility() } }

    private let settings: SettingsStore
    private var cancellables = Set<AnyCancellable>()
    private var tabSubs: [UUID: AnyCancellable] = [:]
    private var titleTimer: Timer?
    private var pendingRestore: [TerminalSessionSnapshot] = []
    private var pendingSelection = 0

    init(settings: SettingsStore) {
        self.settings = settings
        settings.$config.map(\.terminal).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applySettings() } }
            .store(in: &cancellables)
        ThemeManager.shared.$tokens.map { [$0.isDark ? 1 : 0, Int($0.surface(.terminal).fillOpacity * 1000)] }
            .removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applySettings() } }
            .store(in: &cancellables)
    }

    var selected: TerminalTab? { tabs.first { $0.id == selectedID } ?? tabs.first }
    var activeSession: TerminalSession? { selected?.focused }
    var allSessions: [TerminalSession] { tabs.flatMap(\.panes) }
    var hasUnseenOutput: Bool { tabs.contains { $0.hasUnseenOutput } }
    var busySessionCount: Int { allSessions.filter(\.isBusy).count }

    // MARK: Session restore

    /// Restores names and folders from the last run. Shells start when the
    /// terminal is first shown (running programs can't survive a restart).
    func restore(from session: SessionState?, startNow: Bool) {
        if let s = session, !s.terminals.isEmpty {
            pendingRestore = s.terminals
            pendingSelection = s.selectedTerminal
        }
        if startNow { ensureSession() }
    }

    func snapshot(into state: inout SessionState) {
        if tabs.isEmpty && !pendingRestore.isEmpty { return }
        state.terminals = tabs.map { TerminalSessionSnapshot(name: $0.focused.customName, directory: $0.focused.currentDirectory) }
        state.selectedTerminal = tabs.firstIndex { $0.id == selected?.id } ?? 0
    }

    // MARK: Tabs and panes

    func ensureSession() {
        guard tabs.isEmpty else { return }
        if !pendingRestore.isEmpty {
            for snap in pendingRestore {
                let s = TerminalSession(workingDirectory: snap.directory ?? startDirectory(inheriting: nil), name: snap.name)
                append(TerminalTab(session: s))
            }
            selectedID = tabs[min(max(pendingSelection, 0), tabs.count - 1)].id
            pendingRestore = []
        } else {
            newSession()
        }
    }

    private func startDirectory(inheriting current: TerminalSession?) -> String {
        let t = settings.config.terminal
        switch t.startDirectory {
        case .home: return PTYProcess.homeDirectory()
        case .inherit: return current?.currentDirectory ?? PTYProcess.homeDirectory()
        case .custom:
            let path = (t.customDirectory as NSString).expandingTildeInPath
            return FileManager.default.fileExists(atPath: path) ? path : PTYProcess.homeDirectory()
        }
    }

    func newSession() {
        let session = TerminalSession(workingDirectory: startDirectory(inheriting: activeSession))
        let tab = TerminalTab(session: session)
        if let i = tabs.firstIndex(where: { $0.id == selectedID }) {
            insert(tab, at: i + 1)
        } else {
            append(tab)
        }
        selectedID = tab.id
    }

    private func append(_ tab: TerminalTab) { insert(tab, at: tabs.count) }

    private func insert(_ tab: TerminalTab, at index: Int) {
        tabSubs[tab.id] = tab.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        tabs.insert(tab, at: min(index, tabs.count))
        updateVisibility()
    }

    func duplicate(_ tab: TerminalTab) {
        let session = TerminalSession(workingDirectory: tab.focused.currentDirectory)
        let copy = TerminalTab(session: session)
        if let i = tabs.firstIndex(where: { $0.id == tab.id }) { insert(copy, at: i + 1) } else { append(copy) }
        selectedID = copy.id
    }

    func close(_ tab: TerminalTab) {
        guard let i = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tab.panes.forEach { $0.terminate(); $0.view.removeFromSuperview() }
        tabSubs[tab.id] = nil
        tabs.remove(at: i)
        if selectedID == tab.id {
            selectedID = tabs.isEmpty ? nil : tabs[min(i, tabs.count - 1)].id
        }
    }

    /// Closes the focused pane (or the whole tab when it has one pane), asking
    /// first if a program is running.
    func closeSelectedPane() {
        guard let tab = selected else { return }
        let pane = tab.focused
        let proceed = { [weak self] in
            guard let self else { return }
            if tab.panes.count <= 1 {
                self.close(tab)
            } else {
                pane.terminate()
                pane.view.removeFromSuperview()
                tab.panes.removeAll { $0.id == pane.id }
                tab.focusedPaneID = tab.panes[0].id
            }
        }
        if settings.config.terminal.confirmCloseRunning, pane.isBusy {
            confirm("Close this session?", detail: "\(pane.foregroundProgram ?? "A program") is still running.", button: "Close") { ok in
                if ok { proceed() }
            }
        } else {
            proceed()
        }
    }

    func requestClose(_ tab: TerminalTab) {
        if settings.config.terminal.confirmCloseRunning, tab.panes.contains(where: \.isBusy) {
            confirm("Close this session?", detail: "A program is still running.", button: "Close") { [weak self] ok in
                if ok { self?.close(tab) }
            }
        } else {
            close(tab)
        }
    }

    private func confirm(_ title: String, detail: String, button: String, completion: @escaping @MainActor (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        if let window = AppModel.shared?.panel?.panel, window.isVisible {
            alert.beginSheetModal(for: window) { r in Task { @MainActor in completion(r == .alertFirstButtonReturn) } }
        } else {
            completion(alert.runModal() == .alertFirstButtonReturn)
        }
    }

    func split(_ axis: SplitAxis) {
        guard let tab = selected else { newSession(); return }
        guard tab.panes.count < 4 else { AppModel.shared?.showToast("Up to four panes per session"); return }
        let session = TerminalSession(workingDirectory: startDirectory(inheriting: tab.focused))
        tab.watch(session)
        if tab.panes.count == 1 { tab.axis = axis }
        let i = tab.panes.firstIndex { $0.id == tab.focusedPaneID } ?? tab.panes.count - 1
        tab.panes.insert(session, at: i + 1)
        tab.focusedPaneID = session.id
        updateVisibility()
        if let w = AppModel.shared?.panel?.panel { focusSelected(in: w) }
    }

    func focusNextPane() {
        guard let tab = selected, tab.panes.count > 1,
              let i = tab.panes.firstIndex(where: { $0.id == tab.focusedPaneID }) else { return }
        tab.focusedPaneID = tab.panes[(i + 1) % tab.panes.count].id
    }

    func select(_ tab: TerminalTab) { selectedID = tab.id }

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
        let t = tabs.remove(at: from)
        let to = tabs.firstIndex(where: { $0.id == target }) ?? tabs.count
        tabs.insert(t, at: to)
    }

    func rename(_ tab: TerminalTab, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        tab.focused.customName = trimmed.isEmpty ? nil : trimmed
        tab.focused.refreshTitle()
        objectWillChange.send()
    }

    func focusSelected(in window: NSWindow) {
        guard let view = activeSession?.view else { return }
        if view.window === window {
            window.makeFirstResponder(view)
        } else {
            // A new pane is attached on SwiftUI's next update; focus it then.
            runLater(0.05) { [weak view] in
                guard let view, view.window === window else { return }
                window.makeFirstResponder(view)
            }
        }
    }

    /// Whether Escape should go to the program instead of hiding the panel.
    func wantsEscapeKey(for combo: KeyCombo) -> Bool {
        guard let session = activeSession, let window = session.view.window,
              window.firstResponder === session.view else { return false }
        if session.emulator.isAlternateScreen { return true }
        return settings.config.terminal.escapeToShell
    }

    func zoom(_ direction: Int) {
        settings.update { c in
            switch direction {
            case 0: c.terminal.fontSize = TerminalSettings().fontSize
            case let d where d > 0: c.terminal.fontSize = min(c.terminal.fontSize + 1, 32)
            default: c.terminal.fontSize = max(c.terminal.fontSize - 1, 8)
            }
        }
    }

    // MARK: Search

    func showSearch() {
        searchVisible = true
        if !searchQuery.isEmpty { runSearch() }
    }

    func runSearch() {
        guard let view = activeSession?.view else { return }
        view.search(searchQuery)
        searchPosition = view.matchPosition
    }

    func nextMatch(_ d: Int) {
        guard let view = activeSession?.view else { return }
        view.nextMatch(d)
        searchPosition = view.matchPosition
    }

    func closeSearch() {
        searchVisible = false
        allSessions.forEach { $0.view.clearSearch() }
        if let w = AppModel.shared?.panel?.panel { focusSelected(in: w) }
    }

    func dismissTransient() -> Bool {
        if renamingTabID != nil { renamingTabID = nil; return true }
        if searchVisible { closeSearch(); return true }
        return false
    }

    // MARK: Housekeeping

    func terminateAll() {
        allSessions.forEach { $0.terminate() }
    }

    private func applySettings() {
        allSessions.forEach { $0.applySettings() }
    }

    private func updateVisibility() {
        let shown = isSectionVisible && panelIsVisible
        for tab in tabs {
            for s in tab.panes { s.isVisible = shown && tab.id == selected?.id }
        }
        // Titles are only refreshed while someone can see them.
        if shown && titleTimer == nil {
            let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.selected?.panes.forEach { $0.refreshTitle() } }
            }
            t.tolerance = 0.5
            RunLoop.main.add(t, forMode: .common)
            titleTimer = t
        } else if !shown {
            titleTimer?.invalidate()
            titleTimer = nil
        }
    }
}
