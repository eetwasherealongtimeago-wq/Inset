import AppKit
import InsetCore

/// Puts the real app into a known state so CI can take screenshots:
///   INSET_DEMO=newtab|browser|terminal|settings|collapsed|palette
///   INSET_APPEARANCE=light|dark (optional)
@MainActor
enum DemoMode {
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
                runLater(3.0) {
                    // Diagnostics: report visibility of every pane's view hierarchy.
                    for (i, pane) in (model.terminals.selected?.panes ?? []).enumerated() {
                        var v: NSView? = pane.view
                        var chain: [String] = []
                        while let cur = v {
                            chain.append("\(type(of: cur)) a=\(cur.alphaValue) h=\(cur.isHidden) lo=\(cur.layer?.opacity ?? -1) f=\(Int(cur.frame.width))x\(Int(cur.frame.height))")
                            v = cur.superview
                            if chain.count > 8 { break }
                        }
                        Log.info("pane \(i) first=\(pane.view.window?.firstResponder === pane.view): " + chain.joined(separator: " < "))
                        let inWindow = pane.view.convert(pane.view.bounds, to: nil)
                        Log.info("pane \(i) window rect \(inWindow) visible \(pane.view.visibleRect)")
                        if let host = pane.view.superview?.superview?.superview {
                            for sub in host.subviews {
                                Log.info("  sibling \(type(of: sub)) \(sub.convert(sub.bounds, to: nil)) hidden=\(sub.isHidden)")
                            }
                        }
                        // What the view itself draws, independent of compositing.
                        if let rep = pane.view.bitmapImageRepForCachingDisplay(in: pane.view.bounds) {
                            pane.view.cacheDisplay(in: pane.view.bounds, to: rep)
                            if let png = rep.representation(using: .png, properties: [:]) {
                                try? png.write(to: URL(fileURLWithPath: "/tmp/inset-pane\(i).png"))
                            }
                        }
                    }
                    }
                }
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
