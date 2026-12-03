import AppKit
import InsetCore

/// Runs the user's actions step by step. Only ever started by the user (a
/// shortcut, the palette, a menu or the Run button) — never by a website.
@MainActor
final class WorkflowRunner: ObservableObject {
    static let shared = WorkflowRunner()

    @Published private(set) var running: Workflow?
    private var task: Task<Void, Never>?
    /// While true, steps don't reveal or focus the panel or change the visible section.
    private var quiet = false

    private final class Context {
        var input = ""
        var depth = 0
    }

    private enum Halt: Error { case stop, cancelled(String) }

    private var model: AppModel? { AppModel.shared }
    private var settings: SettingsStore { SettingsStore.shared }

    func run(id: UUID) {
        guard let w = settings.config.actions.workflows.first(where: { $0.id == id }) else { return }
        run(w)
    }

    func run(_ workflow: Workflow) {
        if workflow.needsReview && !confirmImported(workflow) { return }
        stop()
        running = workflow
        quiet = workflow.runsQuietly
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            let ctx = Context()
            do {
                try await self.execute(workflow.steps, ctx)
            } catch Halt.cancelled(let why) {
                if !why.isEmpty { self.model?.showToast(why) }
            } catch {
                // Stopped on purpose.
            }
            if self.running?.id == workflow.id { self.running = nil }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        running = nil
    }

    /// Actions imported from a file show what they will do before their first run.
    private func confirmImported(_ w: Workflow) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Run “\(w.name)”?"
        let list = w.sensitiveSummary.prefix(12).map { "• \($0)" }.joined(separator: "\n")
        alert.informativeText = "This action was imported, so check what it does first."
            + (list.isEmpty ? "" : "\n\n\(list)")
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        settings.update { c in
            if let i = c.actions.workflows.firstIndex(where: { $0.id == w.id }) { c.actions.workflows[i].needsReview = false }
        }
        return true
    }

    // MARK: Execution

    private func execute(_ steps: [WorkflowStep], _ ctx: Context) async throws {
        for step in steps where step.enabled {
            try Task.checkCancellation()
            try await perform(step, ctx)
        }
    }

    private func values(_ ctx: Context, quoted: Bool) -> [String: String] {
        let tab = model?.browser.selected
        var v = [
            "input": ctx.input,
            "clipboard": NSPasteboard.general.string(forType: .string) ?? "",
            "url": (tab?.showsNewTabPage ?? true) ? "" : (tab?.webView?.url ?? tab?.url)?.absoluteString ?? "",
            "title": (tab?.showsNewTabPage ?? true) ? "" : tab?.title ?? "",
        ]
        // Text inserted into a shell command is quoted so it can't run as commands itself.
        if quoted { for (k, s) in v { v[k] = WorkflowTemplate.shellQuoted(s) } }
        return v
    }

    private func text(_ step: WorkflowStep, _ ctx: Context, quoted: Bool = false) -> String {
        WorkflowTemplate.expand(step.text, values: values(ctx, quoted: quoted))
    }

    private func sleep(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, min(seconds, 3600)) * 1_000_000_000))
    }

    /// Brings the relevant section into view. In background ("quiet") actions this
    /// does nothing, so the panel isn't revealed and the user's view isn't changed —
    /// commands still run and tabs still open, just out of sight.
    private func showPanel(_ section: AppSection) {
        guard !quiet, let model else { return }
        model.section = section
        if model.panelState != .expanded { model.panel?.show() }
    }

    /// Focuses the active section unless the action is running in the background.
    private func focusActiveSection() {
        guard !quiet else { return }
        model?.focusActiveSection()
    }

    private func perform(_ step: WorkflowStep, _ ctx: Context) async throws {
        guard let model else { return }
        let browser = model.browser
        let terminals = model.terminals
        switch step.kind {
        // Browser
        case .openWebsite:
            let address = text(step, ctx).trimmingCharacters(in: .whitespaces)
            guard !address.isEmpty, let url = AddressResolver.resolve(address, engine: browser.config.defaultEngine) else { return }
            showPanel(.browser)
            open(url, target: step.openTarget)
        case .searchWeb:
            let query = text(step, ctx).trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return }
            let engine = browser.config.engines.first { $0.id == step.choice } ?? browser.config.defaultEngine
            guard let url = engine.searchURL(for: query) else { return }
            showPanel(.browser)
            open(url, target: step.openTarget)
        case .reloadPage: browser.selected?.reloadOrStop()
        case .goBack: browser.selected?.goBack()
        case .closeTab: browser.closeSelected()

        // Terminal
        case .runCommand, .typeText:
            showPanel(.terminal)
            if step.sessionTarget == .newSession {
                terminals.newSession()
                try await sleep(0.6)   // let the shell start
            } else if terminals.tabs.isEmpty {
                terminals.ensureSession()
                try await sleep(0.6)
            }
            guard let session = terminals.activeSession else { return }
            // Variable values are quoted whenever the text will be executed.
            let command = text(step, ctx, quoted: step.kind == .runCommand || step.flag)
            let pressReturn = step.kind == .runCommand || step.flag
            session.view.send?(Array((command + (pressReturn ? "\r" : "")).utf8))
            focusActiveSection()
            if step.kind == .runCommand && step.flag {
                // Wait for the program to finish (the shell is back in the foreground).
                let limit = Date().addingTimeInterval(step.number > 0 ? step.number : 600)
                try await sleep(0.4)
                while session.isBusy && Date() < limit {
                    try await sleep(0.25)
                }
            }
        case .newTerminalSession:
            showPanel(.terminal)
            terminals.newSession()
            let dir = (text(step, ctx) as NSString).expandingTildeInPath
            if !step.text.isEmpty {
                try await sleep(0.6)
                terminals.activeSession?.view.send?(Array("cd \(WorkflowTemplate.shellQuoted(dir))\r".utf8))
            }
            focusActiveSection()
        case .interruptCommand:
            terminals.activeSession?.view.send?([0x03])
        case .clearTerminal:
            terminals.activeSession?.clear()

        // Inset
        case .showInset: model.panel?.show()
        case .hideInset: model.panel?.hide()
        case .collapseInset: model.panel?.collapse()
        case .showBrowser: showPanel(.browser)
        case .showTerminal: showPanel(.terminal)
        case .toggleFocusMode: model.perform(.toggleFocusMode)
        case .setAppearance:
            if let mode = AppearanceMode(rawValue: step.option.isEmpty ? step.choice : step.option) {
                settings.config.appearance.mode = mode
            }
        case .applyPreset:
            if let p = settings.config.appearance.allPresets.first(where: { $0.id == step.choice }) {
                settings.update { $0.appearance.apply(p) }
            }
        case .applyBackground:
            let dark = ThemeManager.shared.isDark
            let bg = settings.config.appearance.savedBackgrounds.first { $0.id == step.choice }
            settings.update { c in
                if dark { c.appearance.dark.background = bg } else { c.appearance.light.background = bg }
            }

        // Mac
        case .openApp:
            let name = text(step, ctx).trimmingCharacters(in: .whitespaces)
            guard let url = Self.findApp(name) else { throw Halt.cancelled("Couldn't find the app “\(name)”.") }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        case .openFile:
            let path = (text(step, ctx) as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { throw Halt.cancelled("“\(path)” doesn't exist.") }
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case .copyText:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(step, ctx), forType: .string)
        case .showMessage:
            model.showToast(text(step, ctx))
        case .autoType:
            var typing = settings.config.macros.typing
            typing.startDelay = 0
            await InputAutomation.shared.typeAndWait(text(step, ctx), settings: typing)
            try Task.checkCancellation()
        case .playMacro:
            guard let id = UUID(uuidString: step.choice),
                  let macro = settings.config.macros.macros.first(where: { $0.id == id }) else { return }
            await InputAutomation.shared.playAndWait(macro)
            try Task.checkCancellation()

        // Flow
        case .wait:
            try await sleep(step.number)
        case .askInput:
            guard let answer = ask(text(step, ctx)) else { throw Halt.stop }
            ctx.input = answer
        case .repeatSteps:
            for _ in 0..<min(max(Int(step.number), 0), 100) {
                try await execute(step.children, ctx)
            }
        case .ifCondition:
            let result = evaluate(step, ctx) != step.flag
            try await execute(result ? step.children : step.otherwise, ctx)
        case .runAction:
            guard ctx.depth < 5, let id = UUID(uuidString: step.choice),
                  let other = settings.config.actions.workflows.first(where: { $0.id == id }) else { return }
            ctx.depth += 1
            defer { ctx.depth -= 1 }
            try await execute(other.steps, ctx)
        case .stop:
            throw Halt.stop
        }
    }

    private func open(_ url: URL, target: OpenTarget) {
        guard let browser = model?.browser else { return }
        switch target {
        case .newTab: browser.newTab(url: url)
        case .privateTab: browser.newTab(url: url, isPrivate: true)
        case .currentTab: browser.open(url)
        }
    }

    private func evaluate(_ step: WorkflowStep, _ ctx: Context) -> Bool {
        guard let model else { return false }
        let needle = text(step, ctx).lowercased()
        func contains(_ haystack: String) -> Bool {
            needle.isEmpty ? !haystack.isEmpty : haystack.lowercased().contains(needle)
        }
        switch step.condition {
        case .inputContains: return contains(ctx.input)
        case .clipboardContains: return contains(NSPasteboard.general.string(forType: .string) ?? "")
        case .pageAddressContains:
            let tab = model.browser.selected
            return contains((tab?.showsNewTabPage ?? true) ? "" : (tab?.url?.absoluteString ?? ""))
        case .inBrowser: return model.panelState == .expanded && model.section == .browser
        case .inTerminal: return model.panelState == .expanded && model.section == .terminal
        case .insetVisible: return model.panelState == .expanded
        case .darkMode: return ThemeManager.shared.isDark
        }
    }

    private func ask(_ prompt: String) -> String? {
        let alert = NSAlert()
        alert.messageText = prompt.isEmpty ? "Enter text" : prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    /// Finds an app by name ("Notes"), bundle id ("com.apple.Notes") or path.
    static func findApp(_ name: String) -> URL? {
        guard !name.isEmpty else { return nil }
        let expanded = (name as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return FileManager.default.fileExists(atPath: expanded) ? URL(fileURLWithPath: expanded) : nil }
        if name.contains("."), !name.contains(" "), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
            return url
        }
        let file = name.hasSuffix(".app") ? name : name + ".app"
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    NSHomeDirectory() + "/Applications"]
        for d in dirs {
            let p = (d as NSString).appendingPathComponent(file)
            if FileManager.default.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
        }
        // Case-insensitive match as a last resort.
        for d in dirs {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: d) else { continue }
            if let hit = items.first(where: { $0.lowercased() == file.lowercased() }) {
                return URL(fileURLWithPath: (d as NSString).appendingPathComponent(hit))
            }
        }
        return nil
    }
}
