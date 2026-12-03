import AppKit
import InsetCore
import Metal
import SwiftUI
import UniformTypeIdentifiers

/// Global flag so the panel's key handling and global hotkeys step aside while recording.
@MainActor
enum ShortcutRecorderState {
    static var isRecording = false {
        didSet {
            guard isRecording != oldValue else { return }
            if isRecording { HotKeyCenter.shared.suspend() } else { HotKeyCenter.shared.apply(SettingsStore.shared.config.shortcuts, workflows: SettingsStore.shared.config.actions.workflows, macros: SettingsStore.shared.config.macros) }
        }
    }
}

/// Click, then press the new key combination. ⎋ cancels, ⌫ disables.
struct ShortcutRecorder: View {
    let action: ShortcutAction
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    @State private var recording = false
    @State private var monitor: Any?
    @State private var warning: String?

    var body: some View {
        let combo = settings.config.shortcuts.combo(for: action)
        VStack(alignment: .trailing, spacing: 3) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Type shortcut…" : (combo?.display ?? "None"))
                    .font(t.ui(12, .medium).monospacedDigit())
                    .foregroundStyle(recording ? t.accent : (combo == nil ? t.textTertiary : t.text))
                    .frame(minWidth: 96)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(recording ? t.accent.opacity(0.12) : t.fillSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(recording ? t.accent : t.hairline, lineWidth: recording ? 1.2 : 0.5))
            }
            .buttonStyle(.plain)
            if let warning {
                Text(warning).font(t.caption).foregroundStyle(t.danger).multilineTextAlignment(.trailing)
                    .frame(maxWidth: 260, alignment: .trailing)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        warning = nil
        ShortcutRecorderState.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let combo = KeyCombo(event: event)
            if combo.keyCode == KeyCode.escape && combo.modifiers.isEmpty && action != .hidePanel {
                stop()
            } else if (combo.keyCode == KeyCode.delete || combo.keyCode == KeyCode.forwardDelete) && combo.modifiers.isEmpty {
                settings.update { $0.shortcuts.set(nil, for: action) }
                stop()
            } else {
                assign(combo)
            }
            return nil
        }
    }

    private func assign(_ combo: KeyCombo) {
        let shortcuts = settings.config.shortcuts
        if action.scope == .global && !combo.isValidGlobal {
            warning = "Global shortcuts need ⌘, ⌥ or ⌃."
            return
        }
        let conflicts = shortcuts.conflicts(assigning: combo, to: action)
        settings.update { $0.shortcuts.set(combo, for: action) }
        stop()
        if !conflicts.isEmpty {
            warning = "Also used by \(conflicts.map(\.title).joined(separator: ", "))."
        } else {
            warning = ShortcutSettings.warning(for: combo, scope: action.scope)
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        ShortcutRecorderState.isRecording = false
    }
}

struct ShortcutsPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @State private var message: String?

    var body: some View {
        let s = settings.config.shortcuts
        let conflicts = s.conflicts()
        SettingsPage(category: .shortcuts) {
            Text("Click a shortcut and press new keys. ⌫ turns it off, ⎋ cancels. Standard editing keys (⌘C, ⌘V, ⌘Z…) and shell control keys are left alone.")
                .font(t.small).foregroundStyle(t.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let problem = model.hotKeyProblem {
                NoticeBar(text: problem, onClose: { model.hotKeyProblem = nil })
            }
            if !conflicts.isEmpty {
                NoticeBar(text: "Conflicts: " + conflicts.map { "\($0.combo.display) is used by \($0.first.title) and \($0.second.title)" }.joined(separator: "; "),
                          onClose: {})
            }
            ForEach(ShortcutScope.allCases) { scope in
                SettingsSection(title: scope.title, footer: footer(scope)) {
                    let actions = ShortcutAction.allCases.filter { $0.scope == scope }
                    ForEach(Array(actions.enumerated()), id: \.element.id) { i, action in
                        if i > 0 { RowDivider() }
                        SettingRow(label: action.title, help: failure(action)) {
                            HStack(spacing: 6) {
                                ShortcutRecorder(action: action)
                                Button {
                                    settings.update { $0.shortcuts.reset(action) }
                                } label: {
                                    Image(systemName: "arrow.uturn.backward").font(.system(size: 10))
                                }
                                .buttonStyle(.borderless)
                                .help("Reset to \(action.defaultCombo?.display ?? "None")")
                                .opacity(s.isCustomized(action) ? 1 : 0)
                                .disabled(!s.isCustomized(action))
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Reset \(scope.title) Shortcuts") { settings.update { $0.shortcuts.reset(scope: scope) } }
                            .controlSize(.small)
                    }
                    .padding(10)
                }
            }
            HStack(spacing: 8) {
                Button("Export…") { exportShortcuts() }
                Button("Import…") { importShortcuts() }
                Spacer()
                Button("Reset All Shortcuts") { settings.update { $0.shortcuts.resetAll() } }
            }
            .controlSize(.small)
            if let message { Text(message).font(t.caption).foregroundStyle(t.textTertiary) }
        }
    }

    private func footer(_ scope: ShortcutScope) -> String? {
        switch scope {
        case .global: return "Work from any app. They use the system hotkey service, so no Accessibility permission is needed."
        case .general: return "Work whenever Inset is focused."
        case .browser: return "Only while the browser is shown."
        case .terminal: return "Only while the terminal is shown. Browser and terminal can share keys."
        }
    }

    private func failure(_ action: ShortcutAction) -> String? {
        guard action.scope == .global, HotKeyCenter.shared.failures.contains(action) else { return nil }
        return "macOS didn't accept this combination — another app or the system is using it."
    }

    private func exportShortcuts() {
        guard let data = try? ConfigCoder.encode(ShortcutBundle(shortcuts: settings.config.shortcuts)) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Inset Shortcuts.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
            message = "Exported."
        }
    }

    private func importShortcuts() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        if let bundle = try? JSONDecoder().decode(ShortcutBundle.self, from: data) {
            settings.config.shortcuts = bundle.shortcuts
            message = "Imported."
        } else {
            message = "That file doesn't contain Inset shortcuts."
        }
    }
}

struct PerformancePane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var power: PowerMonitor
    @Environment(\.tokens) private var t

    var body: some View {
        let p = $settings.config.performance
        let effective = settings.config.performance.effective
        SettingsPage(category: .performance) {
            SettingsSection(title: "Mode", footer: description(settings.config.performance.mode)) {
                PickerRow(label: "Performance Mode", selection: p.mode, options: PerformanceMode.allCases, title: \.title, segmented: true)
            }
            SettingsSection(title: "Background Animation", footer: "The animated background runs only while the new tab page (or terminal, if it shows through) is visible, and stops completely when Inset is hidden or collapsed.") {
                if settings.config.performance.mode == .custom {
                    PickerRow(label: "Frame Rate", help: "Adaptive: 30 FPS on power, 15 on battery, still in Low Power Mode.",
                              selection: p.frameRate, options: FrameRateSetting.allCases, title: \.title)
                    RowDivider()
                    SliderRow(label: "Render Resolution", help: "The background is soft, so lower values look the same and cost less.",
                              value: p.renderScale, range: 0.25...1)
                    RowDivider()
                    ToggleRow(label: "Animate Behind Websites", isOn: p.animateBehindWebsites)
                    RowDivider()
                    ToggleRow(label: "Animate Collapsed Indicator", isOn: p.collapsedAnimations)
                } else {
                    SettingRow(label: "Frame Rate") { Text(effective.frameRate.title).font(t.small).foregroundStyle(t.textSecondary) }
                    RowDivider()
                    SettingRow(label: "Render Resolution") { Text(pct(effective.renderScale)).font(t.small).foregroundStyle(t.textSecondary) }
                    RowDivider()
                    SettingRow(label: "Animate Behind Websites") { Text(effective.animateBehindWebsites ? "On" : "Off").font(t.small).foregroundStyle(t.textSecondary) }
                }
                RowDivider()
                PickerRow(label: "Motion", selection: p.motion, options: MotionPreference.allCases, title: \.title)
            }
            SettingsSection(title: "Tabs and Memory", footer: "Suspended tabs release their memory and reload when selected. Tabs playing media or using the camera or microphone are never suspended.") {
                if settings.config.performance.mode == .custom {
                    ToggleRow(label: "Suspend Inactive Tabs", isOn: p.suspendTabs)
                    RowDivider()
                    SliderRow(label: "Suspend After", value: p.suspendAfterMinutes, range: 5...240, step: 5, format: { "\(Int($0)) min" })
                    RowDivider()
                    ToggleRow(label: "Suspend Under Memory Pressure", isOn: p.suspendOnMemoryPressure)
                } else {
                    SettingRow(label: "Suspend Inactive Tabs") {
                        Text(effective.suspendTabs ? "After \(Int(effective.suspendAfterMinutes)) min" : "Off").font(t.small).foregroundStyle(t.textSecondary)
                    }
                }
            }
            SettingsSection(title: "Right Now") {
                SettingRow(label: "Power Source") { Text(power.onBattery ? "Battery" : "Power Adapter").font(t.small).foregroundStyle(t.textSecondary) }
                RowDivider()
                SettingRow(label: "Low Power Mode") { Text(power.lowPower ? "On" : "Off").font(t.small).foregroundStyle(t.textSecondary) }
                RowDivider()
                SettingRow(label: "Background Frame Rate") {
                    let fps = power.framesPerSecond(for: settings.config.performance)
                    Text(fps == 0 ? "Still" : "\(fps) FPS (only while visible)").font(t.small).foregroundStyle(t.textSecondary)
                }
                RowDivider()
                SettingRow(label: "Graphics") {
                    Text(AmbientGPU.shared.isAvailable ? "Metal" : "CPU (still image)").font(t.small).foregroundStyle(t.textSecondary)
                }
            }
        }
    }

    private func description(_ m: PerformanceMode) -> String {
        switch m {
        case .batterySaver: return "15 FPS background at low resolution, nothing animates behind websites, inactive tabs suspend after 10 minutes."
        case .balanced: return "30 FPS on power and 15 FPS on battery, still in Low Power Mode or when the Mac is hot. Inactive tabs suspend after 30 minutes."
        case .highQuality: return "60 FPS at full resolution, background animates everywhere. Uses noticeably more energy."
        case .custom: return "Choose each setting yourself."
        }
    }
}

struct AdvancedPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @State private var message: String?
    @State private var confirmResetAll = false
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        SettingsPage(category: .advanced) {
            SettingsSection(title: "Configuration", footer: "Settings are stored in \(settings.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).") {
                SettingRow(label: "Export or Import") {
                    HStack(spacing: 6) {
                        Button("Export…") { exportConfig() }
                        Button("Import…") { importConfig() }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([settings.fileURL]) }
                    }
                    .controlSize(.small)
                }
                RowDivider()
                SettingRow(label: "Reset", help: "Each page also has its own reset button.") {
                    Button("Reset All Settings…") { confirmResetAll = true }.controlSize(.small)
                }
                if let message { Text(message).font(t.caption).foregroundStyle(t.textTertiary).padding(.horizontal, 12).padding(.bottom, 6) }
            }
            .confirmationDialog("Reset every Inset setting to its default?", isPresented: $confirmResetAll) {
                Button("Reset All", role: .destructive) { settings.resetAll() }
            }
            SettingsSection(title: "Diagnostics", footer: "Logs stay on this Mac (Console.app, subsystem app.inset.Inset). Inset has no telemetry.") {
                ToggleRow(label: "Detailed Logging", isOn: Binding(get: { settings.config.advanced.logging },
                                                                     set: { settings.config.advanced.logging = $0; Log.verbose = $0 }))
                RowDivider()
                SettingRow(label: "System Report") {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(diagnostics, forType: .string)
                        message = "Diagnostics copied."
                    }
                    .controlSize(.small)
                }
                Text(diagnostics).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(t.textSecondary)
                    .textSelection(.enabled)
                    .padding(12)
            }
            SettingsSection(title: "Updates", footer: "Update opens a terminal tab in the panel that shows what will run and asks you to confirm. Inset then closes, updates and reopens; tabs and settings are kept.") {
                SettingRow(label: "Inset \(Lifecycle.version)", help: updateStatusText) {
                    HStack(spacing: 6) {
                        if updates.status == .checking { ProgressView().controlSize(.small) }
                        Button("Check Now") { Task { await updates.check() } }
                            .disabled(updates.status == .checking)
                        Button(updates.available == nil ? "Reinstall…" : "Update…") { updates.runUpdate(model: model) }
                            .help(updates.available == nil ? "Run the installer again in the terminal" : "Install Inset \(updates.availableVersion)")
                    }
                    .controlSize(.small)
                }
                RowDivider()
                ToggleRow(label: "Check Automatically", help: "Looks for a newer release on GitHub about once a day. Nothing about you is sent.",
                          isOn: $settings.config.advanced.checkForUpdates)
                if let a = updates.available {
                    RowDivider()
                    SettingRow(label: "What’s New in \(updates.availableVersion)", help: a.summary.isEmpty ? nil : a.summary) {
                        HStack(spacing: 6) {
                            Button("Release Notes") { if let u = URL(string: a.htmlURL) { NSWorkspace.shared.open(u) } }
                            if updates.skippedVersion != a.tagName {
                                Button("Skip This Version") { updates.skipThisVersion() }
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var updateStatusText: String {
        switch updates.status {
        case .checking: return "Checking…"
        case .failed(let why): return why
        case .upToDate, .idle:
            if updates.available != nil { return "Version \(updates.availableVersion) is available." }
            guard let d = updates.lastChecked else { return "Not checked yet." }
            let f = RelativeDateTimeFormatter()
            f.unitsStyle = .full
            return "Up to date · checked \(f.localizedString(for: d, relativeTo: Date()))"
        }
    }

    private var diagnostics: String {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let gpu = MTLCreateSystemDefaultDevice()?.name ?? "none"
        var arch = "unknown"
        #if arch(arm64)
        arch = "arm64"
        #elseif arch(x86_64)
        arch = "x86_64"
        #endif
        return """
        Inset \(Lifecycle.version) (\(Lifecycle.build)), \(arch)
        macOS \(os)
        GPU \(gpu), ambient renderer: \(AmbientGPU.shared.isAvailable ? "Metal" : "CPU (\(AmbientGPU.shared.failure ?? "unavailable"))")
        Global shortcut: \(settings.config.shortcuts.combo(for: .toggleInset)?.display ?? "none")\(HotKeyCenter.shared.failures.isEmpty ? "" : " (not registered)")
        Performance: \(settings.config.performance.mode.title), power: \(model.power.onBattery ? "battery" : "adapter")
        Browser tabs: \(model.browser.tabs.count) (\(model.browser.tabs.filter { $0.webView != nil }.count) loaded)
        Terminal sessions: \(model.terminals.allSessions.count)
        """
    }

    private func exportConfig() {
        guard let data = settings.exportConfiguration() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Inset Settings.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url)
            message = "Exported."
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        do {
            try settings.importConfiguration(data)
            message = "Imported."
        } catch {
            message = "That file couldn't be read as Inset settings."
        }
    }
}

enum Installer {
    static let command = "curl -fsSL https://github.com/eetwasherealongtimeago-wq/inset/releases/latest/download/install.sh | bash"
}
