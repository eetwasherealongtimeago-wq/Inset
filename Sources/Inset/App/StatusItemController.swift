import AppKit
import InsetCore

/// The icon in the macOS menu bar. Can be removed entirely without quitting.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private unowned let model: AppModel
    private var item: NSStatusItem?

    init(model: AppModel) {
        self.model = model
        super.init()
        update()
    }

    func update() {
        if model.settings.config.general.showMenuBarIcon {
            guard item == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = MenuBarIcon.image()
            item.button?.toolTip = "Inset"
            item.button?.setAccessibilityLabel("Inset")
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            self.item = item
        } else if let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = model.settings.config.shortcuts
        let expanded = model.panelState == .expanded
        menu.addItem(entry(expanded ? "Hide Inset" : "Show Inset", #selector(toggle), s.combo(for: .toggleInset)))
        if model.panelState != .collapsed {
            menu.addItem(entry("Collapse", #selector(collapse), s.combo(for: .toggleCollapsed)))
        }
        menu.addItem(.separator())
        menu.addItem(entry("Open Browser", #selector(openBrowser), s.combo(for: .globalBrowser)))
        menu.addItem(entry("Open Terminal", #selector(openTerminal), s.combo(for: .globalTerminal)))
        menu.addItem(.separator())
        let actions = model.settings.config.actions.workflows.filter(\.showInMenuBar)
        if !actions.isEmpty {
            for w in actions {
                let item = entry(w.name, #selector(runAction(_:)), w.shortcut)
                item.representedObject = w.id.uuidString
                item.image = NSImage(systemSymbolName: w.symbol, accessibilityDescription: nil)
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        if UpdateChecker.shared.available != nil {
            menu.addItem(entry("Update to Inset \(UpdateChecker.shared.availableVersion)…", #selector(runUpdate), nil))
        } else {
            menu.addItem(entry("Check for Updates…", #selector(checkForUpdates), nil))
        }
        menu.addItem(entry("Settings…", #selector(openSettings), s.combo(for: .openSettings)))
        menu.addItem(.separator())
        menu.addItem(entry("Quit Inset", #selector(quit), KeyCombo(KeyCode.q, .command)))
        let force = entry("Force Quit Inset", #selector(forceQuit), nil)
        force.toolTip = "Ends Inset and its terminal sessions immediately, without confirmation."
        menu.addItem(force)
    }

    private func entry(_ title: String, _ action: Selector, _ combo: KeyCombo?) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        if let combo, let key = MainMenu.keyEquivalent(for: combo) {
            // Displayed only; the shortcut itself is handled elsewhere.
            i.keyEquivalent = key
            i.keyEquivalentModifierMask = combo.modifiers.eventFlags
            i.isAlternate = false
        }
        return i
    }

    @objc private func toggle() { model.panel?.toggle() }
    @objc private func runAction(_ sender: NSMenuItem) {
        if let s = sender.representedObject as? String, let id = UUID(uuidString: s) { WorkflowRunner.shared.run(id: id) }
    }
    @objc private func collapse() { model.panel?.collapse() }
    @objc private func openBrowser() { model.perform(.globalBrowser) }
    @objc private func openTerminal() { model.perform(.globalTerminal) }
    @objc private func openSettings() { model.openSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func runUpdate() { UpdateChecker.shared.runUpdate(model: model) }
    @objc private func checkForUpdates() {
        model.openSettings(category: .advanced)
        Task { await UpdateChecker.shared.check() }
    }
    @objc private func forceQuit() { (NSApp.delegate as? AppDelegate)?.forceQuit() }
}

/// Monochrome template glyph: two offset rounded panels. Adapts to light and dark menu bars.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let back = NSBezierPath(roundedRect: NSRect(x: 2.2, y: 3.0, width: 10.2, height: 9.6), xRadius: 2.4, yRadius: 2.4)
            back.lineWidth = 1.35
            back.stroke()
            let front = NSBezierPath(roundedRect: NSRect(x: 7.4, y: 7.0, width: 8.6, height: 8.2), xRadius: 2.2, yRadius: 2.2)
            // Knock the back outline out where the front panel sits.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(roundedRect: NSRect(x: 6.4, y: 6.0, width: 10.6, height: 10.2), xRadius: 3, yRadius: 3).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            front.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Inset"
        return image
    }
}
