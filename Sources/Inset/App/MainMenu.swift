import AppKit
import InsetCore

/// The application menu. Visible only when the Dock icon is enabled; it
/// carries the standard editing commands (⌘C, ⌘V, ⌘Z…) and shows the current
/// shortcut assignments. Inset's own shortcuts are handled by the panel.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let s = SettingsStore.shared.config.shortcuts
        let main = NSMenu()

        let appItem = NSMenuItem()
        let app = NSMenu(title: "Inset")
        app.addItem(withTitle: "About Inset", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(command("Settings…", .openSettings, s))
        app.addItem(.separator())
        app.addItem(command("Hide Panel", .hidePanel, s, display: false))
        app.addItem(.separator())
        app.addItem(NSMenuItem(title: "Quit Inset", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let force = NSMenuItem(title: "Force Quit Inset", action: #selector(AppCommandTarget.forceQuit(_:)), keyEquivalent: "")
        force.target = AppCommandTarget.shared
        app.addItem(force)
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), "z"))
        edit.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        editItem.submenu = edit
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: "View")
        for a: ShortcutAction in [.showBrowser, .showTerminal, .toggleSection, .toggleFocusMode, .toggleAlwaysOnTop, .commandPalette, .collapsePanel] {
            view.addItem(command(a.title, a, s))
        }
        viewItem.submenu = view
        main.addItem(viewItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(item("Close Window", #selector(NSWindow.performClose(_:)), "w"))
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), ""))
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.windowsMenu = window
        return main
    }

    /// A menu item that performs an Inset action and shows its current key combination.
    private static func command(_ title: String, _ action: ShortcutAction, _ s: ShortcutSettings, display: Bool = true) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(AppCommandTarget.perform(_:)), keyEquivalent: "")
        i.target = AppCommandTarget.shared
        i.representedObject = action.rawValue
        if display, let combo = s.combo(for: action), let key = keyEquivalent(for: combo) {
            i.keyEquivalent = key
            i.keyEquivalentModifierMask = combo.modifiers.eventFlags
        }
        return i
    }

    private static func item(_ title: String, _ action: Selector, _ key: String,
                             _ mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        return i
    }

    /// The key equivalent string AppKit expects for a key code (lower-case letters).
    static func keyEquivalent(for combo: KeyCombo) -> String? {
        let map: [UInt16: String] = [
            KeyCode.space: " ", KeyCode.return: "\r", KeyCode.tab: "\t", KeyCode.escape: "\u{1b}",
            KeyCode.delete: "\u{8}", KeyCode.left: "\u{F702}", KeyCode.right: "\u{F703}", KeyCode.up: "\u{F700}",
            KeyCode.down: "\u{F701}",
        ]
        if let s = map[combo.keyCode] { return s }
        if KeyCode.functionKeys.contains(combo.keyCode) { return nil }
        guard let name = KeyCode.fallbackNames[combo.keyCode], name.count == 1 else { return nil }
        return name.lowercased()
    }
}

@MainActor
final class AppCommandTarget: NSObject {
    static let shared = AppCommandTarget()

    @objc func perform(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = ShortcutAction(rawValue: raw) else { return }
        AppModel.shared?.perform(action)
    }

    @objc func forceQuit(_ sender: Any?) {
        (NSApp.delegate as? AppDelegate)?.forceQuit()
    }
}
