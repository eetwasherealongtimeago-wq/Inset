import AppKit
import Carbon.HIToolbox
import InsetCore

extension KeyCombo {
    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if modifiers.contains(.command) { m |= UInt32(cmdKey) }
        if modifiers.contains(.option) { m |= UInt32(optionKey) }
        if modifiers.contains(.control) { m |= UInt32(controlKey) }
        if modifiers.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    init(event: NSEvent) {
        self.init(event.keyCode, KeyModifiersSet(flags: event.modifierFlags))
    }

    /// Display string using the active keyboard layout's key names.
    var display: String {
        modifiers.symbols + KeyNames.name(for: keyCode)
    }
}

extension KeyModifiersSet {
    init(flags: NSEvent.ModifierFlags) {
        var m: KeyModifiersSet = []
        let f = flags.intersection(.deviceIndependentFlagsMask)
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.control) { m.insert(.control) }
        if f.contains(.shift) { m.insert(.shift) }
        self = m
    }

    var eventFlags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if contains(.command) { f.insert(.command) }
        if contains(.option) { f.insert(.option) }
        if contains(.control) { f.insert(.control) }
        if contains(.shift) { f.insert(.shift) }
        return f
    }
}

enum KeyNames {
    static func name(for code: UInt16) -> String {
        let special: Set<UInt16> = [KeyCode.space, KeyCode.return, KeyCode.tab, KeyCode.delete, KeyCode.escape,
                                    KeyCode.forwardDelete, KeyCode.left, KeyCode.right, KeyCode.up, KeyCode.down,
                                    KeyCode.home, KeyCode.end, KeyCode.pageUp, KeyCode.pageDown]
        if special.contains(code) || KeyCode.functionKeys.contains(code) {
            return KeyCode.fallbackNames[code] ?? "Key \(code)"
        }
        if let s = character(for: code), !s.isEmpty, s.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
            return s.uppercased()
        }
        return KeyCode.fallbackNames[code] ?? "Key \(code)"
    }

    /// The character the key produces on the current layout (AZERTY etc. display correctly).
    private static func character(for keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count,
                                        &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}

/// System-wide hotkeys through the Carbon Event Manager. Unlike a global
/// NSEvent monitor this needs no Accessibility permission.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    var onPress: ((ShortcutAction) -> Void)?
    /// Called for global shortcuts the user gave to their own actions.
    var onWorkflow: ((UUID) -> Void)?
    private var refs: [ShortcutAction: EventHotKeyRef] = [:]
    fileprivate var ids: [UInt32: ShortcutAction] = [:]
    private var workflowRefs: [EventHotKeyRef] = []
    fileprivate var workflowIDs: [UInt32: UUID] = [:]
    /// User actions whose global shortcut macOS refused.
    private(set) var workflowFailures: Set<UUID> = []
    var onMacro: ((UUID) -> Void)?
    var onTyper: (() -> Void)?
    var onStop: (() -> Void)?
    fileprivate var macroIDs: [UInt32: UUID] = [:]
    private var stopRef: EventHotKeyRef?
    fileprivate static let typerID: UInt32 = 3000
    fileprivate static let stopID: UInt32 = 4000
    private var handlerRef: EventHandlerRef?
    /// Actions whose combination macOS refused (taken by another app or the system).
    private(set) var failures: Set<ShortcutAction> = []

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), insetHotKeyHandler, 1, &spec, nil, &handlerRef)
    }

    /// Registers every global action that has a combination. Returns the failures.
    @discardableResult
    func apply(_ settings: ShortcutSettings,
               workflows: [Workflow], macros: MacroSettings) -> Set<ShortcutAction> {
        unregisterAll()
        var failed = Set<ShortcutAction>()
        var next: UInt32 = 1
        for action in ShortcutAction.allCases where action.scope == .global {
            guard let combo = settings.combo(for: action) else { continue }
            guard combo.isValidGlobal else { failed.insert(action); continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x494E_5354), id: next) // 'INST'
            let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs[action] = ref
                ids[next] = action
            } else {
                failed.insert(action)
                Log.info("Hotkey \(combo.fallbackDisplay) for \(action.rawValue) could not be registered (\(status))")
            }
            next += 1
        }
        failures = failed
        var wfFailed = Set<UUID>()
        var wfNext: UInt32 = 1000
        for w in workflows where w.global {
            guard let combo = w.shortcut else { continue }
            guard combo.isValidGlobal else { wfFailed.insert(w.id); continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x494E_5354), id: wfNext)
            let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                workflowRefs.append(ref)
                workflowIDs[wfNext] = w.id
            } else {
                wfFailed.insert(w.id)
            }
            wfNext += 1
        }
        workflowFailures = wfFailed
        var macroNext: UInt32 = 2000
        for m in macros.macros where m.global {
            guard let combo = m.shortcut, combo.isValidGlobal, let ref = register(combo, id: macroNext) else { continue }
            workflowRefs.append(ref)
            macroIDs[macroNext] = m.id
            macroNext += 1
        }
        if let combo = macros.typerShortcut, combo.isValidGlobal, let ref = register(combo, id: HotKeyCenter.typerID) {
            workflowRefs.append(ref)
        }
        return failed
    }

    private func register(_ combo: KeyCombo, id: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let hk = EventHotKeyID(signature: OSType(0x494E_5354), id: id)
        let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, hk, GetApplicationEventTarget(), 0, &ref)
        return status == noErr ? ref : nil
    }

    /// The stop shortcut is only claimed while recording, playing or typing.
    func registerStop(_ combo: KeyCombo) {
        unregisterStop()
        stopRef = register(combo, id: HotKeyCenter.stopID)
    }

    func unregisterStop() {
        if let stopRef { UnregisterEventHotKey(stopRef) }
        stopRef = nil
    }

    func unregisterAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        ids.removeAll()
        for ref in workflowRefs { UnregisterEventHotKey(ref) }
        workflowRefs.removeAll()
        workflowIDs.removeAll()
        macroIDs.removeAll()
    }

    /// Temporarily releases hotkeys while the user records a new one.
    func suspend() { unregisterAll() }
}


/// Carbon callback (a plain C function, so it lives outside any actor).
private func insetHotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ user: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return noErr }
    var hk = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
    guard status == noErr else { return status }
    let id = hk.id
    Task { @MainActor in
        if let action = HotKeyCenter.shared.ids[id] { HotKeyCenter.shared.onPress?(action) }
        else if let wf = HotKeyCenter.shared.workflowIDs[id] { HotKeyCenter.shared.onWorkflow?(wf) }
        else if let m = HotKeyCenter.shared.macroIDs[id] { HotKeyCenter.shared.onMacro?(m) }
        else if id == HotKeyCenter.typerID { HotKeyCenter.shared.onTyper?() }
        else if id == HotKeyCenter.stopID { HotKeyCenter.shared.onStop?() }
    }
    return noErr
}
