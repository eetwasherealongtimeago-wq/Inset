import AppKit
import InsetCore
import SwiftUI

/// Settings → Macros & Typing: record keystrokes and play them back, and type
/// text for you at a natural pace. Works in any app.
struct MacrosPane: View {
    @EnvironmentObject var settings: SettingsStore
    @ObservedObject private var automation = InputAutomation.shared
    @Environment(\.tokens) private var t
    @State private var editing: UUID?
    @State private var permissionsTick = 0
    @State private var waitingFor: String?
    @State private var permissionWatch: Task<Void, Never>?
    @State private var testText = ""

    private var macros: [Macro] { settings.config.macros.macros }

    var body: some View {
        let m = $settings.config.macros
        SettingsPage(category: .macros) {
            if let id = editing, let index = macros.firstIndex(where: { $0.id == id }) {
                EditorBackBar(title: "Macros & Typing") { goBack() }
                MacroEditor(macro: macroBinding(index), onDelete: {
                    settings.config.macros.macros.removeAll { $0.id == id }
                    goBack()
                })
                    .transition(.opacity)
            } else {
                mainScreen(m).transition(.opacity)
            }
        }
        .onDisappear { permissionWatch?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissionsTick += 1
        }
    }

    @ViewBuilder private func mainScreen(_ m: Binding<MacroSettings>) -> some View {
        Text("Record what you type and play it back with a shortcut, or let Inset type text for you at a natural, human pace. Both work in any app. Press \(settings.config.macros.stopShortcut.display) at any time to stop.")
            .font(t.small).foregroundStyle(t.textSecondary).fixedSize(horizontal: false, vertical: true)

        permissions
        if let msg = automation.message {
            NoticeBar(text: msg, onClose: { automation.message = nil })
        }

        // MARK: Macros
        SettingsSection(title: "Macros", footer: "Recording starts after a short countdown, so you can click into the app you want. Only the keyboard is recorded — never the mouse or the screen. Click a macro to open its editor.") {
            if macros.isEmpty {
                Text("No macros yet.").font(t.small).foregroundStyle(t.textTertiary).padding(12)
            }
            ForEach(macros) { macro in
                MacroRow(macro: macro, onOpen: { open(macro.id) }, onPlay: { automation.play(macro) })
            }
            RowDivider()
            HStack(spacing: 8) {
                Button {
                    automation.startRecording()
                } label: {
                    Label(automation.mode == .recording ? "Recording…" : "Record New Macro", systemImage: "record.circle")
                }
                .disabled(automation.isBusy)
                if automation.isBusy {
                    Button("Stop") { automation.stop() }
                }
                Spacer()
                SettingsInlineLabel("Countdown")
                Picker("", selection: m.recordCountdown) {
                    Text("None").tag(0.0)
                    Text("3 s").tag(3.0)
                    Text("5 s").tag(5.0)
                }
                .labelsHidden().fixedSize()
            }
            .controlSize(.small)
            .padding(10)
        }

        // MARK: Auto typer
        Color.clear.frame(height: 0).id("demo-anchor")
        typerSection(m)

        SettingsSection(title: "Stop") {
            SettingRow(label: "Stop Shortcut", help: "Ends recording, playback or typing from any app.") {
                ComboRecorder(combo: Binding(get: { settings.config.macros.stopShortcut },
                                             set: { if let c = $0 { settings.config.macros.stopShortcut = c } }),
                              global: true)
            }
        }
    }

    private func open(_ id: UUID) { withAnimation(t.gentle) { editing = id } }
    private func goBack() { withAnimation(t.gentle) { editing = nil } }

    private func macroBinding(_ i: Int) -> Binding<Macro> {
        Binding(get: { settings.config.macros.macros.indices.contains(i) ? settings.config.macros.macros[i] : Macro() },
                set: { v in if settings.config.macros.macros.indices.contains(i) { settings.config.macros.macros[i] = v } })
    }

    // MARK: Permissions

    private var permissions: some View {
        _ = permissionsTick
        return SettingsSection(title: "Permissions", footer: "Switching one on brings up macOS’s own confirmation; approve Inset there and the switch turns on by itself. macOS asks only once — apps can’t turn these on for themselves.") {
            PermissionSwitch(title: "Record Keystrokes", detail: "Input Monitoring — needed to record macros.",
                             granted: automation.canRecord, waiting: waitingFor == "record",
                             onEnable: { waitingFor = "record"; automation.requestRecordPermission(); watchPermissions() },
                             onDisable: { automation.openPrivacyPane("Privacy_ListenEvent") })
            RowDivider()
            PermissionSwitch(title: "Type and Play Back", detail: "Accessibility — needed to play macros and type into other apps.",
                             granted: automation.canPost, waiting: waitingFor == "post",
                             onEnable: { waitingFor = "post"; automation.requestPostPermission(); watchPermissions() },
                             onDisable: { automation.openPrivacyPane("Privacy_Accessibility") })
        }
    }

    /// Polls for a minute after a request, so the switch flips as soon as macOS approves.
    private func watchPermissions() {
        permissionWatch?.cancel()
        permissionWatch = Task { @MainActor in
            for _ in 0..<120 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if Task.isCancelled { return }
                permissionsTick += 1
                let done = waitingFor == "record" ? automation.canRecord : automation.canPost
                if done {
                    waitingFor = nil
                    automation.message = nil
                    return
                }
            }
            waitingFor = nil
        }
    }

    // MARK: Typer

    private func typerSection(_ m: Binding<MacroSettings>) -> some View {
        let typing = m.typing
        let text = settings.config.macros.typerText
        let estimate = HumanTyping.estimatedDuration(text, settings: settings.config.macros.typing)
        return SettingsSection(title: "Auto Typer", footer: "Timing follows the keyboard: switching hands is quicker than using one hand, the same finger twice is slowest, long reaches, Shift and the number row take longer, and common letter pairs are fast. Pauses land between words, after punctuation and between paragraphs.") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Text to type").font(t.ui(12.5)).foregroundStyle(t.text)
                TextEditor(text: m.typerText)
                    .font(.system(size: 12.5))
                    .frame(height: 110)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.fillSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
                HStack {
                    Text("\(text.count) characters · about \(formatDuration(estimate))")
                        .font(t.caption).foregroundStyle(t.textTertiary)
                    Spacer()
                    Button {
                        automation.type(settings.config.macros.typerText, settings: settings.config.macros.typing)
                    } label: { Label("Type Now", systemImage: "keyboard") }
                        .disabled(text.isEmpty || automation.isBusy)
                        .controlSize(.small)
                }
            }
            .padding(12)
            RowDivider()
            SliderRow(label: "Speed", value: typing.wordsPerMinute, range: 10...200, step: 5,
                      format: { "\(Int($0)) wpm" })
            Text(speedHint(settings.config.macros.typing.wordsPerMinute)).font(t.caption).foregroundStyle(t.textTertiary)
                .padding(.horizontal, 12).padding(.bottom, 4)
            RowDivider()
            PickerRow(label: "Rhythm", help: settings.config.macros.typing.rhythm.detail, selection: typing.rhythm,
                      options: TypingRhythm.allCases, title: \.title, segmented: true)
            PickerRow(label: "Keyboard Layout", help: "Used to time each key by which finger and hand types it.",
                      selection: typing.layout, options: TypingLayout.allCases, title: \.title)
            RowDivider()
            SliderRow(label: "Start Delay", help: "Time to click where the text should go.", value: typing.startDelay,
                      range: 0...10, step: 1, format: { "\(Int($0)) s" })
            SettingRow(label: "Shortcut to Type", help: "Types the text above into whatever app is in front.") {
                ComboRecorder(combo: m.typerShortcut, global: true)
            }
            AdvancedGroup(title: "Fine-tune") {
                SliderRow(label: "Variation", help: "How uneven the gaps between keys are.", value: typing.variation)
                SliderRow(label: "Pause After Punctuation", value: typing.punctuationPause)
                SliderRow(label: "Pause Between Paragraphs", value: typing.paragraphPause, range: 0...5, format: secs)
                PickerRow(label: "New Lines Use", help: "Chat apps often send on Return — use Shift-Return there.",
                          selection: typing.newline, options: NewlineKey.allCases, title: \.title, segmented: true)
            }
            RowDivider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Try it here: click Type Now, then click in this box.").font(t.caption).foregroundStyle(t.textTertiary)
                TextEditor(text: $testText)
                    .font(.system(size: 12.5))
                    .frame(height: 70)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.fillSubtle))
            }
            .padding(12)
        }
    }

    private func speedHint(_ wpm: Double) -> String {
        switch wpm {
        case ..<30: return "Slow, like hunting for keys."
        case ..<55: return "A relaxed typist."
        case ..<80: return "An average touch typist."
        case ..<110: return "A fast typist."
        default: return "Very fast — few people sustain this."
        }
    }

    private func formatDuration(_ s: Double) -> String {
        s < 60 ? "\(Int(s.rounded())) s" : "\(Int(s / 60)) min \(Int(s.truncatingRemainder(dividingBy: 60))) s"
    }
}

private struct SettingsInlineLabel: View {
    @Environment(\.tokens) private var t
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(t.caption).foregroundStyle(t.textTertiary) }
}

/// A permission shown as a switch. On = macOS has approved it. Turning it on
/// asks macOS (its own confirmation appears); turning it off opens the
/// matching spot in System Settings, since only you can revoke it there.
private struct PermissionSwitch: View {
    let title: String
    let detail: String
    let granted: Bool
    let waiting: Bool
    let onEnable: () -> Void
    let onDisable: () -> Void
    @Environment(\.tokens) private var t

    var body: some View {
        SettingRow(label: title, help: waiting && !granted ? "Waiting for you to approve Inset in System Settings…" : detail) {
            HStack(spacing: 8) {
                if waiting && !granted { ProgressView().controlSize(.small) }
                Toggle("", isOn: Binding(get: { granted || waiting }, set: { on in
                    if on && !granted { onEnable() } else if !on && granted { onDisable() }
                }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
        }
    }
}

private struct MacroRow: View {
    let macro: Macro
    let onOpen: () -> Void
    let onPlay: () -> Void
    @Environment(\.tokens) private var t
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle").font(.system(size: 14)).foregroundStyle(t.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(macro.name).font(t.ui(12.5, .medium)).foregroundStyle(t.text)
                Text("\(macro.keyPressCount) keys · \(String(format: "%.1f", macro.duration)) s")
                    .font(t.caption).foregroundStyle(t.textTertiary)
            }
            Spacer()
            if let s = macro.shortcut {
                Text(s.display).font(t.ui(11)).foregroundStyle(t.textSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(t.fillSubtle))
            }
            Button(action: onPlay) { Image(systemName: "play.fill").font(.system(size: 10)) }
                .buttonStyle(.borderless).help("Play")
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(t.textTertiary)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? t.fillHover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { hovering = $0 }
        .padding(.horizontal, 6)
    }
}

private struct MacroEditor: View {
    @Binding var macro: Macro
    let onDelete: () -> Void
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    @State private var confirmDelete = false

    var body: some View {
        SettingsSection(title: "Macro") {
            TextRow(label: "Name", text: $macro.name)
            RowDivider()
            SettingRow(label: "Shortcut") {
                HStack(spacing: 6) {
                    ComboRecorder(combo: $macro.shortcut, global: macro.global)
                    if macro.shortcut != nil {
                        Button { macro.shortcut = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                    }
                }
            }
            ToggleRow(label: "Shortcut Works in Any App", help: "Off: only while Inset is focused.", isOn: $macro.global)
            RowDivider()
            SliderRow(label: "Playback Speed", value: $macro.speed, range: 0.25...4, format: times)
            PickerRow(label: "Timing", help: macro.timing == .recorded ? "Keeps the pauses you made while recording."
                      : "The same gap between every key.", selection: $macro.timing, options: MacroTiming.allCases,
                      title: \.title, segmented: true)
            if macro.timing == .even {
                SliderRow(label: "Gap Between Keys", value: $macro.evenDelay, range: 0.01...0.5, format: { "\(Int($0 * 1000)) ms" })
            }
            NumberRow(label: "Repeat", value: Binding(get: { Double(macro.repeatCount) }, set: { macro.repeatCount = Int($0) }),
                      range: 1...100, unit: "times")
            SliderRow(label: "Start Delay", value: $macro.startDelay, range: 0...10, step: 1, format: { "\(Int($0)) s" })
            RowDivider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Recorded keys").font(t.ui(12)).foregroundStyle(t.textSecondary)
                Text(macro.readable.isEmpty ? "—" : macro.readable)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(t.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(t.fillSubtle))
                Text("\(macro.events.count) events, \(String(format: "%.1f", macro.duration)) s at this speed")
                    .font(t.caption).foregroundStyle(t.textTertiary)
            }
            .padding(12)
            HStack(spacing: 8) {
                Button { InputAutomation.shared.play(macro) } label: { Label("Play", systemImage: "play.fill") }
                Button("Duplicate") {
                    var copy = macro
                    copy.id = UUID()
                    copy.name += " Copy"
                    copy.shortcut = nil
                    settings.config.macros.macros.append(copy)
                }
                Spacer()
                Button("Delete…", role: .destructive) { confirmDelete = true }
            }
            .controlSize(.small)
            .padding(10)
        }
        .confirmationDialog("Delete “\(macro.name)”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
