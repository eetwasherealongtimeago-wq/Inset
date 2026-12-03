import AppKit
import Carbon.HIToolbox
import CoreGraphics
import InsetCore
import SwiftUI

/// Collects key events from the event tap (called on the main run loop, outside any actor).
final class TapBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [MacroEvent] = []
    private var last: CFAbsoluteTime = 0
    var tap: CFMachPort?

    func reset() {
        lock.lock(); events = []; last = 0; lock.unlock()
    }

    func append(_ kind: MacroEvent.Kind, _ code: UInt16, _ flags: UInt64, _ chars: String) {
        let now = CFAbsoluteTimeGetCurrent()
        lock.lock()
        let delay = last == 0 ? 0 : now - last
        last = now
        events.append(MacroEvent(kind: kind, keyCode: code, flags: flags, characters: chars, delay: delay))
        lock.unlock()
    }

    var snapshot: [MacroEvent] {
        lock.lock(); defer { lock.unlock() }
        return events
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return events.count
    }
}

/// The event-tap callback (a plain C function).
private func insetTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let buffer = Unmanaged<TapBuffer>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = buffer.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    let kind: MacroEvent.Kind
    switch type {
    case .keyDown: kind = .keyDown
    case .keyUp: kind = .keyUp
    case .flagsChanged: kind = .flagsChanged
    default: return Unmanaged.passUnretained(event)
    }
    let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    var length = 0
    var chars = [UniChar](repeating: 0, count: 8)
    event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &chars)
    let text = String(utf16CodeUnits: chars, count: length)
    // Keep only the modifier bits (not device-specific ones).
    buffer.append(kind, code, event.flags.rawValue & 0x00FF_0000, text)
    return Unmanaged.passUnretained(event)
}

/// Records keystroke macros, plays them back, and types text at a human pace.
/// Recording needs Input Monitoring permission; playback and typing need Accessibility.
@MainActor
final class InputAutomation: ObservableObject {
    static let shared = InputAutomation()

    enum Mode: Equatable {
        case idle
        case countdown(seconds: Int, next: String)
        case recording
        case playing(name: String)
        case typing
    }

    @Published private(set) var mode: Mode = .idle
    @Published private(set) var progress = 0.0
    @Published private(set) var recordedKeys = 0
    @Published private(set) var elapsed = 0.0
    @Published var message: String?

    private let buffer = TapBuffer()
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var task: Task<Void, Never>?
    private var ticker: Timer?
    private lazy var hud = AutomationHUD(automation: self)
    private var settings: SettingsStore { SettingsStore.shared }

    // MARK: Permissions

    var canRecord: Bool { CGPreflightListenEventAccess() }
    var canPost: Bool { CGPreflightPostEventAccess() }

    func requestRecordPermission() {
        if !CGRequestListenEventAccess() { openPrivacyPane("Privacy_ListenEvent") }
    }

    func requestPostPermission() {
        if !CGRequestPostEventAccess() { openPrivacyPane("Privacy_Accessibility") }
    }

    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    var isBusy: Bool { mode != .idle }

    // MARK: Recording

    func startRecording() {
        guard mode == .idle else { return }
        guard canRecord else {
            requestRecordPermission()
            message = "Approve Inset under Input Monitoring in the System Settings window that opened, then try again."
            return
        }
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.countdown(self.settings.config.macros.recordCountdown, next: "Recording")
            } catch { self.finish(); return }
            self.beginTap()
        }
    }

    private func beginTap() {
        buffer.reset()
        let mask = CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
                               | (1 << CGEventType.flagsChanged.rawValue))
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: insetTapCallback,
                                          userInfo: Unmanaged.passUnretained(buffer).toOpaque()) else {
            message = "Recording isn't allowed yet. Turn on Inset under Privacy & Security → Input Monitoring."
            finish()
            return
        }
        buffer.tap = tap
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        tapSource = source
        CGEvent.tapEnable(tap: tap, enable: true)
        setMode(.recording)
        let start = Date()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.mode == .recording else { return }
                self.elapsed = Date().timeIntervalSince(start)
                self.recordedKeys = self.buffer.snapshot.filter { $0.kind == .keyDown }.count
            }
        }
    }

    private func endTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        buffer.tap = nil
    }

    /// Stops recording and saves the macro (unless nothing was typed).
    private func stopRecording() {
        endTap()
        let events = Macro.trimmingStop(buffer.snapshot, stop: settings.config.macros.stopShortcut)
        finish()
        guard events.contains(where: { $0.kind == .keyDown }) else {
            message = "Nothing was recorded."
            return
        }
        let n = settings.config.macros.macros.count + 1
        let macro = Macro(name: "Macro \(n)", events: events)
        settings.config.macros.macros.append(macro)
        message = "Saved “\(macro.name)” — \(macro.keyPressCount) keys."
        AppModel.shared?.openSettings(category: .macros)
    }

    // MARK: Playback

    func play(_ macro: Macro) {
        guard mode == .idle else { return }
        task = Task { @MainActor [weak self] in await self?.playAndWait(macro) }
    }

    func playAndWait(_ macro: Macro) async {
        guard ensurePostPermission() else { return }
        do {
            if macro.startDelay > 0 { try await countdown(macro.startDelay, next: macro.name) }
            try await waitForModifiersReleased()
            setMode(.playing(name: macro.name))
            let source = CGEventSource(stateID: .hidSystemState)
            let delays = macro.playbackDelays
            let total = Double(max(macro.repeatCount, 1) * max(macro.events.count, 1))
            var done = 0.0
            for _ in 0..<max(macro.repeatCount, 1) {
                for (e, d) in zip(macro.events, delays) {
                    if d > 0 { try await Task.sleep(nanoseconds: UInt64(d * 1_000_000_000)) }
                    try Task.checkCancellation()
                    post(e, source: source)
                    done += 1
                    progress = done / total
                }
            }
            releaseModifiers(source)
        } catch {
            releaseModifiers(CGEventSource(stateID: .hidSystemState))
        }
        finish()
    }

    private func post(_ e: MacroEvent, source: CGEventSource?) {
        guard let ev = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(e.keyCode), keyDown: e.kind != .keyUp) else { return }
        if e.kind == .flagsChanged { ev.type = .flagsChanged }
        ev.flags = CGEventFlags(rawValue: e.flags)
        ev.post(tap: .cghidEventTap)
    }

    private func releaseModifiers(_ source: CGEventSource?) {
        guard let ev = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Shift), keyDown: false) else { return }
        ev.type = .flagsChanged
        ev.flags = []
        ev.post(tap: .cghidEventTap)
    }

    // MARK: Typing

    func type(_ text: String, settings typing: TypingSettings, countdown: Bool = true) {
        guard mode == .idle else { return }
        task = Task { @MainActor [weak self] in await self?.typeAndWait(text, settings: typing, countdown: countdown) }
    }

    func typeAndWait(_ text: String, settings typing: TypingSettings, countdown useCountdown: Bool = false) async {
        guard !text.isEmpty, ensurePostPermission() else { return }
        do {
            if useCountdown && typing.startDelay > 0 { try await countdown(typing.startDelay, next: "Typing") }
            try await waitForModifiersReleased()
            setMode(.typing)
            let keys = HumanTyping.schedule(text, settings: typing)
            let map = KeyboardMap.current()
            let source = CGEventSource(stateID: .hidSystemState)
            for (i, key) in keys.enumerated() {
                try await Task.sleep(nanoseconds: UInt64(key.delay * 1_000_000_000))
                try Task.checkCancellation()
                typeCharacter(key.character, map: map, newline: typing.newline, source: source)
                progress = Double(i + 1) / Double(keys.count)
            }
        } catch {}
        finish()
    }

    private func typeCharacter(_ c: Character, map: KeyboardMap, newline: NewlineKey, source: CGEventSource?) {
        var code = CGKeyCode(0)
        var flags: CGEventFlags = []
        var unicode = Array(String(c).utf16)
        if c == "\n" || c == "\r\n" {
            code = CGKeyCode(kVK_Return)
            if newline == .shiftReturn { flags.insert(.maskShift) }
            unicode = [13]
        } else if c == "\t" {
            code = CGKeyCode(kVK_Tab)
        } else if let k = map.key(for: c) {
            code = CGKeyCode(k.code)
            if k.shift { flags.insert(.maskShift) }
        }
        for down in [true, false] {
            guard let ev = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            ev.flags = flags
            ev.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: &unicode)
            ev.post(tap: .cghidEventTap)
        }
    }

    // MARK: Shared

    /// Stops whatever is running.
    func stop() {
        switch mode {
        case .recording:
            stopRecording()
        default:
            task?.cancel()
            task = nil
            endTap()
            finish()
        }
    }

    private func ensurePostPermission() -> Bool {
        if canPost { return true }
        requestPostPermission()
        message = "Approve Inset under Accessibility in the System Settings window that opened, then try again."
        AppModel.shared?.showToast("Inset needs Accessibility permission to type")
        return false
    }

    private func countdown(_ seconds: Double, next: String) async throws {
        var remaining = Int(ceil(seconds))
        while remaining > 0 {
            setMode(.countdown(seconds: remaining, next: next))
            try await Task.sleep(nanoseconds: 1_000_000_000)
            remaining -= 1
        }
    }

    /// Waits (briefly) until the keys of the shortcut that started us are let go.
    private func waitForModifiersReleased() async throws {
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            let f = CGEventSource.flagsState(.combinedSessionState)
            if f.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func setMode(_ m: Mode) {
        let wasIdle = mode == .idle
        mode = m
        if m != .idle {
            progress = m == .recording ? 0 : progress
            if wasIdle {
                HotKeyCenter.shared.registerStop(settings.config.macros.stopShortcut)
                hud.show()
            }
        }
    }

    private func finish() {
        ticker?.invalidate()
        ticker = nil
        mode = .idle
        progress = 0
        elapsed = 0
        HotKeyCenter.shared.unregisterStop()
        hud.hide()
    }
}

/// Maps characters to the key (and Shift) that produces them on the current keyboard layout.
struct KeyboardMap {
    struct Key { let code: UInt16; let shift: Bool }
    private var table: [Character: Key] = [:]

    func key(for c: Character) -> Key? { table[c] }

    static func current() -> KeyboardMap {
        var map = KeyboardMap()
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return map }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        data.withUnsafeBytes { buffer in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            for shift in [false, true] {
                for code in UInt16(0)..<UInt16(128) {
                    var dead: UInt32 = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    var length = 0
                    let mods: UInt32 = shift ? UInt32(shiftKey >> 8) & 0xFF : 0
                    let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), mods, UInt32(LMGetKbdType()),
                                                OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
                    guard status == noErr, length == 1 else { continue }
                    let c = Character(String(utf16CodeUnits: chars, count: 1))
                    // Skip the keypad so digits come from the main row.
                    if (65...92).contains(Int(code)) { continue }
                    if map.table[c] == nil { map.table[c] = Key(code: code, shift: shift) }
                }
            }
        }
        return map
    }
}

/// A small floating status bar while recording, counting down, playing or typing.
@MainActor
final class AutomationHUD {
    private let window: NSPanel

    init(automation: InputAutomation) {
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 44),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.isFloatingPanel = true
        window.level = .statusBar
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = NSHostingView(rootView: HUDView().environmentObject(automation)
            .environmentObject(ThemeManager.shared).environmentObject(SettingsStore.shared))
    }

    func show() {
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        window.setFrame(NSRect(x: f.midX - 180, y: f.maxY - 56, width: 360, height: 44), display: true)
        window.appearance = ThemeManager.shared.nsAppearance
        window.orderFrontRegardless()
    }

    func hide() { window.orderOut(nil) }
}

private struct HUDView: View {
    @EnvironmentObject var automation: InputAutomation
    @EnvironmentObject var theme: ThemeManager
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        let t = theme.tokens
        HStack(spacing: 10) {
            indicator(t)
            Text(label).font(t.ui(12.5, .medium)).foregroundStyle(t.text).lineLimit(1)
            Spacer(minLength: 6)
            Text(settings.config.macros.stopShortcut.display).font(t.ui(11)).foregroundStyle(t.textTertiary)
            Button("Stop") { automation.stop() }
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .frame(width: 360, height: 44)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(t.elevated))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.75))
        .environment(\.tokens, t)
    }

    @ViewBuilder private func indicator(_ t: Tokens) -> some View {
        switch automation.mode {
        case .recording:
            Circle().fill(Color.red).frame(width: 10, height: 10)
        case .countdown(let s, _):
            Text("\(s)").font(t.ui(13, .bold).monospacedDigit()).foregroundStyle(t.accent).frame(width: 14)
        default:
            ProgressView(value: automation.progress).progressViewStyle(.circular).controlSize(.small).tint(t.accent)
        }
    }

    private var label: String {
        switch automation.mode {
        case .idle: return ""
        case .countdown(let s, let next): return "\(next) in \(s)… click where it should go"
        case .recording: return "Recording · \(automation.recordedKeys) keys · \(Int(automation.elapsed))s"
        case .playing(let name): return "Playing “\(name)”"
        case .typing: return "Typing · \(Int(automation.progress * 100))%"
        }
    }
}
