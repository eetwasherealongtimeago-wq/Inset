import AppKit
import InsetCore

/// Puts the real app into a known state so CI can take screenshots:
///   INSET_DEMO=newtab|browser|terminal|settings|collapsed|palette
///   INSET_APPEARANCE=light|dark (optional)
@MainActor
enum DemoMode {
    /// A simple generated landscape, so CI has a "photo" to show.
    static func samplePhoto() -> Data? {
        let size = NSSize(width: 1200, height: 800)
        let img = NSImage(size: size, flipped: false) { r in
            NSGradient(colors: [NSColor(hex: 0x16325C), NSColor(hex: 0x3E9BE0), NSColor(hex: 0xF5B97A)])?.draw(in: r, angle: 90)
            NSColor(hex: 0xFFE2B8).setFill()
            NSBezierPath(ovalIn: NSRect(x: 760, y: 360, width: 150, height: 150)).fill()
            let far = NSBezierPath()
            far.move(to: NSPoint(x: 0, y: 260)); far.line(to: NSPoint(x: 260, y: 470)); far.line(to: NSPoint(x: 520, y: 300))
            far.line(to: NSPoint(x: 820, y: 520)); far.line(to: NSPoint(x: 1200, y: 290)); far.line(to: NSPoint(x: 1200, y: 0))
            far.line(to: NSPoint(x: 0, y: 0)); far.close()
            NSColor(hex: 0x2B4C7E).setFill(); far.fill()
            let near = NSBezierPath()
            near.move(to: NSPoint(x: 0, y: 140)); near.line(to: NSPoint(x: 380, y: 330)); near.line(to: NSPoint(x: 700, y: 170))
            near.line(to: NSPoint(x: 1200, y: 360)); near.line(to: NSPoint(x: 1200, y: 0)); near.line(to: NSPoint(x: 0, y: 0)); near.close()
            NSColor(hex: 0x10223F).setFill(); near.fill()
            return true
        }
        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    static func run(_ mode: String, model: AppModel, controller: PanelController, settings: SettingsWindowController) {
        let env = ProcessInfo.processInfo.environment
        if let w = env["INSET_DEMO_WIDTH"].flatMap(Double.init) {
            model.settings.update { $0.panel.width = w }
        }
        // Tell CI where to crop: the union of Inset's visible windows, top-left origin.
        runLater(4.0) {
            let frames = NSApp.windows.filter { $0.isVisible && $0.alphaValue > 0.05 }.map(\.frame)
            guard var u = frames.first, let screen = NSScreen.screens.first else { return }
            for f in frames.dropFirst() { u = u.union(f) }
            u = u.insetBy(dx: -24, dy: -24).intersection(screen.frame)
            let top = screen.frame.height - u.maxY
            let line = "\(Int(u.minX)),\(Int(top)),\(Int(u.width)),\(Int(u.height))"
            try? line.write(toFile: "/tmp/inset-demo-frame.txt", atomically: true, encoding: .utf8)
        }
        runLater(0.6) {
            switch mode {
            case "terminal":
                model.section = .terminal
                controller.show()
                runLater(2.0) {
                    let script = "clear; printf '\\033[1mInset\\033[0m  '; uname -sm; "
                        + "for i in 1 2 3 4 5 6; do printf \"\\033[3${i}m██\\033[0m \"; done; echo; "
                        + "printf '\\033[38;2;111;214;230mtrue colour\\033[0m  \\033[1mbold\\033[0m  \\033[4munderline\\033[0m  漢字 ✓\\n'; "
                        + "ls -la / | head -6; echo $TERM $COLORTERM $TERM_PROGRAM\n"
                    model.terminals.activeSession?.view.send?(Array(script.utf8))
                }
            case "split":
                model.section = .terminal
                controller.show()
                runLater(1.0) { model.terminals.split(.horizontal) }
            case "custombg":
                // A generated "photo" with liquid blobs and grain over it.
                if let data = DemoMode.samplePhoto(), let id = try? BackgroundImageStore.shared.add(data: data, preferredExtension: "png") {
                    var blobs = BuiltInPresets.inset.dark.ambient
                    blobs.overallOpacity = 0.55
                    let bg = CustomBackground(name: "Demo", layers: [
                        BackgroundLayer(name: "Photo", kind: .image, animation: LayerAnimation(motion: .drift, speed: 1, amount: 0.6),
                                        image: ImageSpec(assetID: id, scale: 1.1, saturation: 1.1)),
                        BackgroundLayer(name: "Shade", kind: .gradient, opacity: 0.55,
                                        gradient: GradientSpec(kind: .linear, stops: [
                                            GradientStop(position: 0, color: RGBA(hex: 0x0A1426, alpha: 0.1)),
                                            GradientStop(position: 1, color: RGBA(hex: 0x0A1426))], angle: 90)),
                        BackgroundLayer(name: "Blobs", kind: .blobs, opacity: 0.8, blend: .screen, blobs: blobs),
                        BackgroundLayer(name: "Grain", kind: .noise, blend: .overlay, grain: 0.25),
                    ])
                    model.settings.update { c in
                        c.appearance.dark.background = bg
                        c.appearance.light.background = bg
                        c.appearance.savedBackgrounds = [bg]
                    }
                }
                model.section = .browser
                controller.show()
                runLater(1.0) { settings.show(category: .background) }
            case "macros":
                model.settings.update { c in
                    c.macros.macros = [Macro(name: "Sign-off", events: [
                        MacroEvent(kind: .keyDown, keyCode: KeyCode.t, characters: "T"),
                        MacroEvent(kind: .keyDown, keyCode: KeyCode.h, characters: "hanks!", delay: 0.2),
                        MacroEvent(kind: .keyDown, keyCode: KeyCode.return, characters: "\r", delay: 0.3),
                    ], shortcut: KeyCombo(KeyCode.s, [.command, .option, .control]))]
                    c.macros.typerText = "The quick brown fox jumps over the lazy dog.\nPack my box with five dozen liquor jugs."
                }
                controller.show()
                runLater(0.8) { settings.show(category: .macros) }
            case "actions":
                model.settings.update { c in
                    c.actions.workflows = Workflow.templates.dropFirst().map { var w = $0.1; w.id = UUID(); return w }
                    c.actions.workflows[0].shortcut = KeyCombo(KeyCode.m, [.command, .option])
                }
                controller.show()
                runLater(0.8) { settings.show(category: .actions) }
            case "settings":
                let category = env["INSET_DEMO_CATEGORY"].flatMap { InsetConfiguration.Category(rawValue: $0) } ?? .appearance
                controller.show()
                runLater(0.5) { settings.show(category: category) }
            case "collapsed":
                controller.show()
                runLater(0.8) { controller.collapse() }
            case "palette":
                model.section = .browser
                controller.show()
                runLater(0.6) { model.perform(.commandPalette) }
            case "browser":
                model.section = .browser
                controller.show()
                let url = URL(string: env["INSET_DEMO_URL"] ?? "https://en.wikipedia.org/wiki/Glass")!
                runLater(0.4) {
                    model.browser.newTab(url: URL(string: "https://www.swift.org")!, select: false)
                    model.browser.open(url)
                }
            default:
                model.section = .browser
                controller.show()
                runLater(0.6) {
                    model.browser.fieldText = ""
                    model.browser.requestSearchFocus()
                }
            }
        }
    }
}
