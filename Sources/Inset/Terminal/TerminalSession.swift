import AppKit
import Combine
import InsetCore

/// One shell: its PTY process, emulator state and view. Hiding or collapsing
/// Inset never touches it — the process keeps running.
@MainActor
final class TerminalSession: ObservableObject, Identifiable {
    let id = UUID()
    let emulator: TerminalEmulator
    let view: TerminalView

    @Published private(set) var title: String = "shell"
    @Published var customName: String?
    @Published private(set) var isRunning = false
    @Published private(set) var exitCode: Int32?
    /// Output arrived while the session wasn't on screen.
    @Published var hasUnseenOutput = false
    @Published private(set) var foregroundProgram: String?

    var isVisible = false {
        didSet { if isVisible { hasUnseenOutput = false } }
    }
    var onFocus: (() -> Void)?

    private var process: PTYProcess?
    private let initialDirectory: String?
    private var shellName = "shell"

    init(workingDirectory: String?, name: String? = nil) {
        let t = SettingsStore.shared.config.terminal
        initialDirectory = workingDirectory
        customName = name
        emulator = TerminalEmulator(columns: 80, rows: 24, scrollbackLimit: max(t.scrollback, 0))
        view = TerminalView(emulator: emulator, fontSize: CGFloat(t.fontSize))
        applySettings()

        view.send = { [weak self] bytes in self?.process?.write(bytes) }
        view.onResize = { [weak self] cols, rows in self?.resize(columns: cols, rows: rows) }
        view.onRestartRequest = { [weak self] in self?.restart() }
        view.isProcessRunning = { [weak self] in self?.isRunning ?? false }
        view.onFocus = { [weak self] in self?.onFocus?() }

        emulator.onResponse = { [weak self] bytes in self?.process?.write(bytes) }
        emulator.onTitleChange = { [weak self] _ in self?.refreshTitle() }
        emulator.onBell = { [weak self] in self?.view.ringBell() }

        start(in: workingDirectory)
    }

    // MARK: Lifecycle

    private func start(in directory: String?) {
        let configured = SettingsStore.shared.config.terminal.shellPath.trimmingCharacters(in: .whitespaces)
        let shellPath = (!configured.isEmpty && FileManager.default.isExecutableFile(atPath: configured))
            ? configured : PTYProcess.defaultShell()
        shellName = (shellPath as NSString).lastPathComponent
        let cwd = directory.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        do {
            let process = try PTYProcess.spawnLoginShell(columns: emulator.columns, rows: emulator.rows,
                                                         workingDirectory: cwd, shell: shellPath)
            process.onOutput = { [weak self] data in self?.receive(data) }
            process.onExit = { [weak self] code in self?.processExited(code) }
            self.process = process
            isRunning = true
            exitCode = nil
            process.start()
        } catch {
            isRunning = false
            emulator.feed("\u{1B}[31m\(error)\u{1B}[0m\r\n")
            view.contentDidChange()
        }
        refreshTitle()
    }

    func restart() {
        guard !isRunning else { return }
        emulator.feed("\u{1B}[0m\u{1B}[2J\u{1B}[H")
        view.contentDidChange()
        start(in: currentDirectory ?? initialDirectory)
    }

    func terminate() {
        process?.onOutput = nil
        process?.onExit = nil
        process?.terminate()
        process = nil
        isRunning = false
    }

    private func receive(_ data: Data) {
        // PTYProcess already batches reads (up to 1 MB per delivery), and the
        // view redraws at most once per display refresh.
        emulator.feed(data)
        view.contentDidChange()
        if !isVisible && !hasUnseenOutput { hasUnseenOutput = true }
    }

    private func processExited(_ code: Int32) {
        isRunning = false
        exitCode = code
        process = nil
        emulator.feed("\r\n\u{1B}[0m\u{1B}[2m[exited with code \(code) — press Return for a new shell]\u{1B}[0m\r\n")
        view.contentDidChange()
        refreshTitle()
    }

    private func resize(columns: Int, rows: Int) {
        emulator.resize(columns: columns, rows: rows)
        process?.resize(columns: columns, rows: rows)
        view.contentDidChange()
    }

    // MARK: Actions

    /// Clears the scrollback and asks the shell to redraw its prompt.
    func clear() {
        view.clearScrollback(nil)
        if isRunning && !emulator.isAlternateScreen {
            emulator.feed("\u{1B}[H\u{1B}[2J")
            process?.write([0x0C])
        }
        view.contentDidChange()
    }

    func applySettings() {
        let t = SettingsStore.shared.config.terminal
        let theme = ThemeManager.shared.tokens
        view.setFont(name: t.fontName, size: CGFloat(t.fontSize), lineHeight: CGFloat(t.lineHeight))
        view.optionAsMeta = t.optionAsMeta
        view.cursorBlinkEnabled = t.cursorBlink
        view.copyOnSelect = t.copyOnSelect
        view.confirmMultilinePaste = t.confirmMultilinePaste
        switch t.cursorStyle {
        case .application: view.cursorOverride = nil
        case .block: view.cursorOverride = .block
        case .bar: view.cursorOverride = .bar
        case .underline: view.cursorOverride = .underline
        }
        let scheme = TerminalPalette.scheme(id: theme.isDark ? t.darkScheme : t.lightScheme, dark: theme.isDark)
        view.palette = scheme.withBackgroundAlpha(CGFloat(theme.surface(.terminal).fillOpacity))
        if emulator.scrollbackLimit != max(t.scrollback, 0) { emulator.scrollbackLimit = max(t.scrollback, 0) }
    }

    // MARK: Title

    var currentDirectory: String? {
        process?.currentDirectory ?? emulator.currentDirectory
    }

    /// Whether a program other than the shell is running in the foreground.
    var isBusy: Bool {
        guard isRunning, let fg = process?.foregroundProcessName else { return false }
        return fg != shellName && fg != "-" + shellName
    }

    func refreshTitle() {
        let fg = process?.foregroundProcessName
        let busy = fg.map { $0 != shellName && $0 != "-" + shellName } ?? false
        let program = busy ? fg : nil
        if program != foregroundProgram { foregroundProgram = program }
        let newTitle: String
        if let customName, !customName.isEmpty {
            newTitle = customName
        } else if !emulator.title.isEmpty {
            newTitle = emulator.title
        } else if let program {
            newTitle = program
        } else if let dir = currentDirectory {
            let home = PTYProcess.homeDirectory()
            if dir == home { newTitle = "~" }
            else if dir.hasPrefix(home + "/") { newTitle = "~/" + (dir as NSString).lastPathComponent }
            else { newTitle = (dir as NSString).lastPathComponent.isEmpty ? dir : (dir as NSString).lastPathComponent }
        } else {
            newTitle = shellName
        }
        if newTitle != title { title = newTitle }
    }
}
