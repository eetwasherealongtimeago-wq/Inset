import AppKit
import Combine
import InsetCore
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: AppModel!
    private(set) var controller: PanelController!
    private var edges: ScreenEdgeManager!
    private var statusItem: StatusItemController!
    private var settingsWindow: SettingsWindowController!
    private var cancellables = Set<AnyCancellable>()
    private var forceQuitting = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // A second copy launched from Finder/Spotlight hands over to the first and exits.
        if Lifecycle.activateExistingInstance() {
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("Inset \(Lifecycle.version) starting")
        let settings = SettingsStore.shared
        if settings.config.advanced.logging { Log.verbose = true }
        _ = ThemeManager.shared
        _ = PowerMonitor.shared

        model = AppModel()
        controller = PanelController(model: model)
        edges = ScreenEdgeManager(model: model)
        settingsWindow = SettingsWindowController(model: model)
        model.settingsWindow = settingsWindow
        statusItem = StatusItemController(model: model)
        NSApp.mainMenu = MainMenu.build()

        applyActivationPolicy()
        HotKeyCenter.shared.onPress = { [weak self] action in self?.model.perform(action) }
        HotKeyCenter.shared.onWorkflow = { id in WorkflowRunner.shared.run(id: id) }
        HotKeyCenter.shared.onMacro = { id in
            if let m = SettingsStore.shared.config.macros.macros.first(where: { $0.id == id }) { InputAutomation.shared.play(m) }
        }
        HotKeyCenter.shared.onTyper = {
            let m = SettingsStore.shared.config.macros
            InputAutomation.shared.type(m.typerText, settings: m.typing, countdown: false)
        }
        HotKeyCenter.shared.onStop = { InputAutomation.shared.stop() }
        registerHotKeys()

        settings.$config.map(\.macros).map { [$0.macros.map { "\($0.id)\($0.shortcut?.fallbackDisplay ?? "")\($0.global)" }.joined(),
                                              $0.typerShortcut?.fallbackDisplay ?? ""] }
            .removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.registerHotKeys() } }
            .store(in: &cancellables)
        settings.$config.map(\.actions).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.registerHotKeys() } }
            .store(in: &cancellables)
        settings.$config.map(\.shortcuts).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.registerHotKeys(); NSApp.mainMenu = MainMenu.build() } }
            .store(in: &cancellables)
        settings.$config.map(\.general).removeDuplicates().dropFirst()
            .sink { [weak self] general in DispatchQueue.main.async { self?.generalChanged(general) } }
            .store(in: &cancellables)

        Lifecycle.listenForReopenRequests { [weak self] in self?.controller.show() }
        installSignalHandlers()
        UpdateChecker.shared.start()

        if let demo = ProcessInfo.processInfo.environment["INSET_DEMO"] {
            DemoMode.run(demo, model: model, controller: controller, settings: settingsWindow)
            return
        }
        if !settings.config.general.hasCompletedSetup {
            // First launch: show the panel once so it's clear Inset is running.
            settings.update { $0.general.hasCompletedSetup = true }
            runLater(0.4) { [weak self] in
                self?.controller.show()
                self?.model.showToast("Press \(settings.config.shortcuts.combo(for: .toggleInset)?.display ?? "the shortcut") to show or hide Inset")
            }
        }
    }

    private func registerHotKeys() {
        let failed = HotKeyCenter.shared.apply(model.settings.config.shortcuts, workflows: model.settings.config.actions.workflows, macros: model.settings.config.macros)
        if failed.contains(.toggleInset) {
            model.hotKeyProblem = "The show/hide shortcut is in use by another app or macOS. Choose a different one in Settings → Keyboard Shortcuts."
        } else {
            model.hotKeyProblem = nil
        }
    }

    private func generalChanged(_ g: GeneralSettings) {
        applyActivationPolicy()
        statusItem.update()
        Lifecycle.setLaunchAtLogin(g.launchAtLogin)
    }

    private func applyActivationPolicy() {
        let wantDock = model.settings.config.general.showDockIcon
        let policy: NSApplication.ActivationPolicy = wantDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
            if !wantDock && model.panelState == .expanded {
                // Switching to accessory can drop the panel behind other apps.
                DispatchQueue.main.async { [weak self] in self?.controller.show() }
            }
        }
    }

    /// Launching Inset again (Finder, Spotlight, Dock) shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller.show()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !model.settings.config.general.runInBackground
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if forceQuitting { return .terminateNow }
        guard model.settings.config.general.confirmQuitWithActiveWork, let work = model.activeWorkDescription else {
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = "Quit Inset?"
        alert.informativeText = "\(work.prefix(1).uppercased() + work.dropFirst()). Quitting will stop \(work.contains("download") && work.contains("terminal") ? "them" : "it")."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
        Log.info("Inset quit")
    }

    /// Immediate exit: hangs up Inset's own shells, skips confirmation, still saves settings.
    func forceQuit() {
        forceQuitting = true
        model.terminals.terminateAll()
        model.settings.saveNow()
        exit(0)
    }

    private func installSignalHandlers() {
        // `kill` / logout: save state and close our own shells before exiting.
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                Task { @MainActor in
                    self?.model.shutdown()
                    exit(0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
    private var signalSources: [DispatchSourceSignal] = []
}

/// Launch-at-login, single-instance and version helpers.
@MainActor
enum Lifecycle {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    private static let reopenNotification = Notification.Name("app.inset.Inset.reopen")

    /// If another copy of Inset is already running, ask it to show itself. Returns true if so.
    static func activateExistingInstance() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != me }
        guard let other = others.first else { return false }
        DistributedNotificationCenter.default().postNotificationName(reopenNotification, object: nil,
                                                                     userInfo: nil, deliverImmediately: true)
        other.activate(options: [])
        return true
    }

    static func listenForReopenRequests(_ handler: @escaping @MainActor () -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: reopenNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in handler() }
        }
    }

    static func setLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else { return }
        let service = SMAppService.mainApp
        do {
            if enabled && service.status != .enabled {
                try service.register()
            } else if !enabled && service.status == .enabled {
                try service.unregister()
            }
        } catch {
            Log.info("Launch at login could not be changed: \(error)")
        }
    }

    static var launchAtLoginStatus: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "On"
        case .requiresApproval: return "Needs approval in System Settings → General → Login Items"
        case .notRegistered: return "Off"
        case .notFound: return "Unavailable for this copy of Inset"
        @unknown default: return "Unknown"
        }
    }
}
