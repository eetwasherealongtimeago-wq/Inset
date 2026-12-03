import AppKit
import Combine
import InsetCore
import SwiftUI

/// Owns the expanded panel window and its transitions between hidden,
/// collapsed and expanded, plus focus-loss behaviour and geometry.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    let panel: FloatingPanel
    let contentView: PanelContentView
    let model: AppModel
    private(set) var collapsedPanel: CollapsedPanelController!
    private(set) var state: PanelState = .hidden {
        didSet { model.setPanelState(state) }
    }

    private var settings: SettingsStore { model.settings }
    private var cancellables = Set<AnyCancellable>()
    private var animationToken = 0
    private var programmaticFrame = false
    private let unfocusDebouncer = Debouncer()
    private var dimmed = false
    private var moveSettleTimer: Timer?
    private var keyMonitor: Any?
    var isUserResizing = false
    /// Did showing the panel activate Inset (so hiding should hand focus back)?
    private var activatedOnShow = false

    init(model: AppModel) {
        self.model = model
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 720))
        let root = RootView()
            .environmentObject(model)
            .environmentObject(model.settings)
            .environmentObject(model.browser)
            .environmentObject(model.terminals)
            .environmentObject(model.theme)
            .environmentObject(model.power)
        let hosting = NSHostingView(rootView: root)
        contentView = PanelContentView(content: hosting)
        super.init()
        panel.contentView = contentView
        panel.delegate = self
        model.panel = self
        collapsedPanel = CollapsedPanelController(model: model, controller: self)

        applyWindowSettings()
        applyAppearance()
        settings.$config
            .map(\.panel)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.panelSettingsChanged() } }
            .store(in: &cancellables)
        model.theme.$tokens
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyAppearance() } }
            .store(in: &cancellables)

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appDidResignActive), name: NSApplication.didResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appDidBecomeActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        installKeyMonitor()
    }

    // MARK: Settings

    private func applyWindowSettings() {
        let p = settings.config.panel
        panel.level = p.alwaysOnTop ? .floating : .normal
        var behavior: NSWindow.CollectionBehavior = [.ignoresCycle]
        behavior.insert(p.allSpaces ? .canJoinAllSpaces : .moveToActiveSpace)
        if p.overFullScreen { behavior.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = behavior
        panel.minSize = NSSize(width: max(p.minWidth, 280), height: max(p.minHeight, 240))
    }

    private func applyAppearance() {
        let t = model.theme.tokens
        panel.appearance = model.theme.nsAppearance
        contentView.apply(material: t.profile.material, isDark: t.isDark)
        panel.hasShadow = t.profile.material.shadowIntensity > 0.01
        collapsedPanel?.refresh()
    }

    private func panelSettingsChanged() {
        applyWindowSettings()
        collapsedPanel.refresh()
        if state == .expanded && !isUserResizing && !programmaticFrame { reposition(animated: true) }
    }

    func sectionDidChange() {
        if settings.config.panel.separateSectionSizes && state == .expanded { reposition(animated: true) }
    }

    // MARK: Public transitions

    /// Global shortcut behaviour.
    func toggle() {
        switch state {
        case .expanded:
            if panel.isKeyWindow && NSApp.isActive { hide() } else { show() }
        case .collapsed: expand()
        case .hidden: show()
        }
    }

    func toggleCollapsed() {
        state == .collapsed ? expand() : collapse()
    }

    func show(activate: Bool = true) {
        if state == .collapsed { expand(activate: activate); return }
        present(from: nil, activate: activate)
    }

    func expand(activate: Bool = true) {
        let origin = collapsedPanel.window.isVisible ? collapsedPanel.window.frame : nil
        collapsedPanel.hide(animated: true)
        present(from: origin, activate: activate)
    }

    func hide() {
        guard state != .hidden else { return }
        let wasExpanded = state == .expanded
        state = .hidden
        cancelUnfocus()
        model.browser.prepareForHide()
        collapsedPanel.hide(animated: true)
        if wasExpanded {
            dismissPanel(toward: nil) { [weak self] in self?.returnFocus(hideApp: true) }
        }
        saveSessionSoon()
    }

    func collapse() {
        guard state != .collapsed else { return }
        let wasExpanded = state == .expanded
        state = .collapsed
        cancelUnfocus()
        model.browser.prepareForHide()
        if NSApp.isHidden { NSApp.unhide(nil) }
        let target = collapsedPanel.targetFrame()
        collapsedPanel.show(animated: wasExpanded)
        if wasExpanded {
            dismissPanel(toward: target) { [weak self] in self?.returnFocus(hideApp: false) }
        }
        saveSessionSoon()
    }

    var isExpanded: Bool { state == .expanded }

    // MARK: Presenting

    private func present(from origin: NSRect?, activate: Bool) {
        cancelUnfocus()
        undim()
        let wasVisible = panel.isVisible && state == .expanded
        state = .expanded
        if NSApp.isHidden { NSApp.unhide(nil) }
        if activate {
            activatedOnShow = !NSApp.isActive || activatedOnShow
            NSApp.activate(ignoringOtherApps: true)
        }
        if wasVisible {
            activate ? panel.makeKeyAndOrderFront(nil) : panel.orderFrontRegardless()
            model.focusActiveSection()
            return
        }

        let screen = screenForPresentation()
        let target = targetFrame(on: screen)
        animationToken += 1
        let token = animationToken
        programmaticFrame = true
        panel.setFrame(target, display: true)
        programmaticFrame = false
        panel.alphaValue = 0
        if activate { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        model.focusActiveSection()

        let tokens = model.theme.tokens
        guard tokens.motionEnabled, settings.config.panel.showAnimation != .none else {
            panel.alphaValue = 1
            return
        }
        let duration = settings.config.panel.animationDuration / tokens.speed
        let from = startTransform(target: target, origin: origin, on: screen)
        let timing = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
        contentView.animateTransform(from: from, to: CATransform3DIdentity, duration: duration, timing: timing)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration * (origin == nil ? 0.8 : 0.6)
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.animationToken == token else { return }
                self.panel.alphaValue = self.dimmed ? CGFloat(self.settings.config.panel.dimOpacity) : 1
            }
        }
    }

    private func dismissPanel(toward target: NSRect?, completion: @escaping () -> Void) {
        animationToken += 1
        let token = animationToken
        let finish = { [weak self] in
            guard let self, self.animationToken == token else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
            self.contentView.cancelAnimations()
            self.dimmed = false
            completion()
        }
        let tokens = model.theme.tokens
        guard tokens.motionEnabled, panel.isVisible, settings.config.panel.showAnimation != .none else { finish(); return }
        let duration = settings.config.panel.animationDuration * 0.7 / tokens.speed
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let to = startTransform(target: panel.frame, origin: target, on: screen)
        contentView.animateTransform(from: CATransform3DIdentity, to: to, duration: duration,
                                     timing: CAMediaTimingFunction(controlPoints: 0.4, 0, 0.8, 0.4))
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor in finish() }
        }
    }

    /// Transform that places the content at `origin` (the collapsed indicator)
    /// or slightly beyond the docked edge.
    private func startTransform(target: NSRect, origin: NSRect?, on screen: NSScreen) -> CATransform3D {
        if let origin, target.width > 0, target.height > 0 {
            let sx = max(origin.width / target.width, 0.05)
            let sy = max(origin.height / target.height, 0.05)
            let dx = origin.minX - target.minX
            let dy = origin.minY - target.minY
            return CATransform3DScale(CATransform3DMakeTranslation(dx, dy, 0), sx, sy, 1)
        }
        let d: CGFloat = 26
        let s: CGFloat = 0.985
        var t = CATransform3DIdentity
        switch settings.config.panel.showAnimation {
        case .fade, .none:
            return CATransform3DIdentity
        case .grow:
            let g: CGFloat = 0.9
            t = CATransform3DMakeTranslation(target.width * (1 - g) / 2, target.height * (1 - g) / 2, 0)
            return CATransform3DScale(t, g, g, 1)
        case .drop:
            t = CATransform3DMakeTranslation(target.width * 0.01, 44, 0)
            return CATransform3DScale(t, 0.98, 0.98, 1)
        case .slide:
            break
        }
        switch settings.config.panel.dock {
        case .right: t = CATransform3DMakeTranslation(d, 0, 0)
        case .left: t = CATransform3DMakeTranslation(-d, 0, 0)
        case .top: t = CATransform3DMakeTranslation(0, d, 0)
        case .bottom: t = CATransform3DMakeTranslation(0, -d, 0)
        case .floating:
            t = CATransform3DMakeTranslation(target.width * (1 - s) / 2, target.height * (1 - s) / 2 - 8, 0)
            t = CATransform3DScale(t, s, s, 1)
        }
        return t
    }

    private func returnFocus(hideApp: Bool) {
        guard activatedOnShow || NSApp.isActive else { return }
        activatedOnShow = false
        let otherVisible = NSApp.windows.contains {
            $0.isVisible && $0 !== panel && $0 !== collapsedPanel.window && $0.canBecomeKey && !($0 is NSPanel)
        }
        guard !otherVisible, NSApp.isActive else { return }
        if hideApp && state == .hidden {
            NSApp.hide(nil)
        } else {
            NSApp.deactivate()
        }
    }

    private func saveSessionSoon() {
        runLater(0.5) { [weak self] in self?.model.saveSession() }
    }

    // MARK: Focus loss

    @objc private func appDidResignActive() {
        guard state == .expanded else { return }
        if panel.attachedSheet != nil || NSApp.modalWindow != nil { return }
        let p = settings.config.panel
        guard p.unfocused != .stayExpanded else { return }
        unfocusDebouncer.schedule(after: max(p.unfocusedDelay, 0.05)) { [weak self] in
            guard let self, self.state == .expanded, !NSApp.isActive else { return }
            switch p.unfocused {
            case .hide: self.hide()
            case .collapse: self.collapse()
            case .dim: self.dim()
            case .stayExpanded: break
            }
        }
    }

    @objc private func appDidBecomeActive() {
        cancelUnfocus()
        undim()
    }

    private func cancelUnfocus() {
        unfocusDebouncer.cancel()
    }

    private func dim() {
        guard !dimmed else { return }
        dimmed = true
        let target = CGFloat(settings.config.panel.dimOpacity)
        if model.theme.tokens.motionEnabled {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = target
            }
        } else {
            panel.alphaValue = target
        }
    }

    private func undim() {
        guard dimmed else { return }
        dimmed = false
        panel.alphaValue = 1
    }

    func windowDidBecomeKey(_ notification: Notification) {
        undim()
        model.isWindowKey = true
    }

    func windowDidResignKey(_ notification: Notification) {
        model.isWindowKey = false
    }

    // MARK: Geometry

    func screenForPresentation() -> NSScreen {
        let p = settings.config.panel
        if p.dock == .floating, let saved = p.freeFrame {
            let r = NSRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
            if let s = NSScreen.screens.first(where: { $0.visibleFrame.intersects(r) }) { return s }
        }
        switch p.display {
        case .main: return NSScreen.main ?? NSScreen.screens[0]
        case .pointer, .all:
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        }
    }

    func targetFrame(on screen: NSScreen) -> NSRect {
        let p = settings.config.panel
        let vf = screen.visibleFrame
        let m = CGFloat(p.margin)
        let maxW = p.maxWidth > 0 ? min(CGFloat(p.maxWidth), vf.width - m * 2) : vf.width - m * 2
        let maxH = p.maxHeight > 0 ? min(CGFloat(p.maxHeight), vf.height - m * 2) : vf.height - m * 2
        let minW = min(CGFloat(p.minWidth), maxW), minH = min(CGFloat(p.minHeight), maxH)
        func clampW(_ w: CGFloat) -> CGFloat { min(max(w, minW), maxW) }
        func clampH(_ h: CGFloat) -> CGFloat { min(max(h, minH), maxH) }
        let terminalSizes = p.separateSectionSizes && model.section == .terminal
        let sideWidth = clampW(CGFloat(terminalSizes ? p.terminalWidth : p.width))
        let sideHeight = clampH(vf.height * CGFloat(terminalSizes ? p.terminalHeightFraction : p.heightFraction))

        switch p.dock {
        case .right:
            return NSRect(x: vf.maxX - sideWidth - m, y: vf.midY - sideHeight / 2, width: sideWidth, height: sideHeight).integral
        case .left:
            return NSRect(x: vf.minX + m, y: vf.midY - sideHeight / 2, width: sideWidth, height: sideHeight).integral
        case .top, .bottom:
            let w = clampW(vf.width * CGFloat(p.horizontalWidthFraction))
            let h = clampH(CGFloat(p.horizontalHeight))
            let y = p.dock == .top ? vf.maxY - h - m : vf.minY + m
            return NSRect(x: vf.midX - w / 2, y: y, width: w, height: h).integral
        case .floating:
            if let s = p.freeFrame {
                var f = NSRect(x: s.x, y: s.y, width: clampW(s.width), height: clampH(s.height))
                f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
                f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
                return f.integral
            }
            return NSRect(x: vf.midX - sideWidth / 2, y: vf.midY - sideHeight / 2, width: sideWidth, height: sideHeight).integral
        }
    }

    func reposition(animated: Bool) {
        guard state == .expanded else { return }
        let screen = panel.screen ?? screenForPresentation()
        let target = targetFrame(on: screen)
        guard target != panel.frame else { return }
        programmaticFrame = true
        if animated && model.theme.tokens.motionEnabled {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(target, display: true)
            } completionHandler: { [weak self] in
                Task { @MainActor in self?.programmaticFrame = false }
            }
        } else {
            panel.setFrame(target, display: true)
            programmaticFrame = false
        }
    }

    @objc private func screensChanged() {
        reposition(animated: false)
        collapsedPanel.refresh()
    }

    // MARK: NSWindowDelegate (user moves and resizes)

    func windowDidResize(_ notification: Notification) {
        // Only user resizes (mouse held on a resize edge) change the stored size.
        guard state == .expanded, !programmaticFrame, NSEvent.pressedMouseButtons != 0,
              let screen = panel.screen else { return }
        let f = panel.frame
        let vf = screen.visibleFrame
        settings.update { c in
            let terminalSizes = c.panel.separateSectionSizes && model.section == .terminal
            switch c.panel.dock {
            case .left, .right:
                if terminalSizes {
                    c.panel.terminalWidth = Double(f.width)
                    c.panel.terminalHeightFraction = Double(min(1, f.height / vf.height))
                } else {
                    c.panel.width = Double(f.width)
                    c.panel.heightFraction = Double(min(1, f.height / vf.height))
                }
            case .top, .bottom:
                c.panel.horizontalWidthFraction = Double(min(1, f.width / vf.width))
                c.panel.horizontalHeight = Double(f.height)
            case .floating:
                c.panel.freeFrame = StoredRect(x: f.minX, y: f.minY, width: f.width, height: f.height)
            }
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard state == .expanded, !programmaticFrame, !isUserResizing, NSEvent.pressedMouseButtons != 0 else { return }
        let f = panel.frame
        settings.update { c in
            if c.panel.dock != .floating { c.panel.dock = .floating }
            c.panel.freeFrame = StoredRect(x: f.minX, y: f.minY, width: f.width, height: f.height)
        }
        scheduleSnapCheck()
    }

    /// After a drag ends, dock to a screen edge the panel was dropped against.
    private func scheduleSnapCheck() {
        moveSettleTimer?.invalidate()
        let t = Timer(timeInterval: 0.12, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { timer.invalidate(); return }
                if NSEvent.pressedMouseButtons != 0 { return }
                timer.invalidate()
                self.moveSettleTimer = nil
                self.snapIfNeeded()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        moveSettleTimer = t
    }

    private func snapIfNeeded() {
        guard settings.config.panel.snapToEdges, let screen = panel.screen else { return }
        let f = panel.frame, vf = screen.visibleFrame
        let threshold: CGFloat = 28
        var edge: DockEdge?
        if f.minX - vf.minX < threshold { edge = .left }
        else if vf.maxX - f.maxX < threshold { edge = .right }
        else if vf.maxY - f.maxY < threshold && f.width > f.height { edge = .top }
        else if f.minY - vf.minY < threshold && f.width > f.height { edge = .bottom }
        guard let edge else { return }
        settings.update { c in
            c.panel.dock = edge
            if edge == .left || edge == .right { c.panel.width = Double(f.width) }
        }
        reposition(animated: true)
    }

    /// Double-clicking the drag area re-docks a floating panel to the nearest side.
    func redock() {
        guard settings.config.panel.dock == .floating, let screen = panel.screen else { return }
        let edge: DockEdge = panel.frame.midX < screen.visibleFrame.midX ? .left : .right
        settings.update { $0.panel.dock = edge }
        reposition(animated: true)
    }

    // MARK: Keyboard

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    /// Routes a key press to an Inset action. Returns true when consumed.
    private func handleKey(_ event: NSEvent) -> Bool {
        if ShortcutRecorderState.isRecording { return false }
        if panel.attachedSheet != nil { return false }
        let combo = KeyCombo(event: event)
        let shortcuts = settings.config.shortcuts

        // Escape: close transient UI first, then hide (unless the terminal wants it).
        if combo.keyCode == KeyCode.escape {
            if combo.modifiers.isEmpty && model.dismissTransientUI() { return true }
            if model.section == .terminal, model.terminals.wantsEscapeKey(for: combo) {
                if shortcuts.combo(for: .hideFromTerminal) == combo {
                    perform(.hideFromTerminal)
                    return true
                }
                return false
            }
        }
        // Global shortcuts also work while the panel is key.
        for action in ShortcutAction.allCases where action.scope == .global {
            if shortcuts.combo(for: action) == combo {
                model.perform(action)
                return true
            }
        }
        // Recorded macros with in-app shortcuts.
        if let m = settings.config.macros.macros.first(where: { !$0.global && $0.shortcut == combo }) {
            InputAutomation.shared.play(m)
            return true
        }
        // The user's own actions (in-app shortcuts) come before built-in ones.
        if let w = settings.config.actions.workflows.first(where: { !$0.global && $0.shortcut == combo }) {
            WorkflowRunner.shared.run(w)
            return true
        }
        guard let action = shortcuts.action(for: combo, activeScopes: model.activeScopes) else { return false }
        if action == .hidePanel && !settings.config.panel.escapeHides && combo.keyCode == KeyCode.escape { return false }
        perform(action)
        return true
    }

    private func perform(_ action: ShortcutAction) {
        model.perform(action)
    }
}
