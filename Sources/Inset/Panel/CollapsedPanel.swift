import AppKit
import Combine
import InsetCore
import SwiftUI

/// A tiny non-activating window: Inset's collapsed state. It renders only
/// this indicator — the full interface stays hidden and unrendered.
final class CollapsedWindow: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 12, height: 80),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .statusBar
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        setAccessibilityTitle("Inset (collapsed)")
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CollapsedPanelController {
    let window = CollapsedWindow()
    private unowned let model: AppModel
    private unowned let controller: PanelController
    private var settings: SettingsStore { model.settings }

    init(model: AppModel, controller: PanelController) {
        self.model = model
        self.controller = controller
        let view = CollapsedIndicator(onActivate: { [weak controller] in controller?.expand() },
                                      onDrag: { [weak self] ended in self?.drag(ended: ended) })
            .environmentObject(model)
            .environmentObject(model.theme)
            .environmentObject(model.terminals)
            .environmentObject(model.browser)
            .environmentObject(model.settings)
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
    }

    func refresh() {
        window.appearance = model.theme.nsAppearance
        guard window.isVisible else { return }
        window.setFrame(targetFrame(), display: true)
        window.invalidateShadow()
    }

    private var screen: NSScreen {
        let c = settings.config.panel.collapsed
        if c.edge == .floating, let r = c.freeOrigin {
            let rect = NSRect(x: r.x, y: r.y, width: r.width, height: r.height)
            if let s = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) { return s }
        }
        return controller.panel.screen ?? controller.screenForPresentation()
    }

    func size(for c: CollapsedSettings) -> NSSize {
        let vertical = c.edge == .left || c.edge == .right || c.edge == .floating
        switch c.style {
        case .icon: return NSSize(width: 38, height: 38)
        case .pill, .handle:
            let thickness = CGFloat(max(c.thickness, 6)) + (c.style == .pill ? 0 : -2)
            let length = CGFloat(max(c.length, 32))
            return vertical ? NSSize(width: thickness, height: length) : NSSize(width: length, height: thickness)
        }
    }

    func targetFrame() -> NSRect {
        let c = settings.config.panel.collapsed
        let vf = screen.visibleFrame
        let size = size(for: c)
        let inset: CGFloat = 3
        let pos = CGFloat(min(max(c.position, 0), 1))
        var origin = NSPoint.zero
        switch c.edge {
        case .right:
            origin = NSPoint(x: vf.maxX - size.width - inset, y: vf.minY + (vf.height - size.height) * pos)
        case .left:
            origin = NSPoint(x: vf.minX + inset, y: vf.minY + (vf.height - size.height) * pos)
        case .top:
            origin = NSPoint(x: vf.minX + (vf.width - size.width) * pos, y: vf.maxY - size.height - inset)
        case .bottom:
            origin = NSPoint(x: vf.minX + (vf.width - size.width) * pos, y: vf.minY + inset)
        case .floating:
            if let r = c.freeOrigin {
                origin = NSPoint(x: min(max(r.x, vf.minX), vf.maxX - size.width),
                                 y: min(max(r.y, vf.minY), vf.maxY - size.height))
            } else {
                origin = NSPoint(x: vf.maxX - size.width - inset, y: vf.midY - size.height / 2)
            }
        }
        return NSRect(origin: origin, size: size).integral
    }

    func show(animated: Bool) {
        let frame = targetFrame()
        window.appearance = model.theme.nsAppearance
        window.setFrame(frame, display: true)
        let opacity = CGFloat(settings.config.panel.collapsed.opacity)
        if animated && model.theme.tokens.motionEnabled {
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                window.animator().alphaValue = opacity
            }
        } else {
            window.alphaValue = opacity
            window.orderFrontRegardless()
        }
    }

    func hide(animated: Bool) {
        guard window.isVisible else { return }
        if animated && model.theme.tokens.motionEnabled {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                window.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.model.panelState != .collapsed else { return }
                    self.window.orderOut(nil)
                }
            }
        } else {
            window.orderOut(nil)
        }
    }

    // MARK: Dragging

    private var dragStart: (frame: NSRect, mouse: NSPoint)?

    /// Follows the pointer in screen coordinates (the window moves under it).
    private func drag(ended: Bool) {
        let mouse = NSEvent.mouseLocation
        if dragStart == nil { dragStart = (window.frame, mouse) }
        guard let start = dragStart else { return }
        var f = start.frame
        f.origin.x += mouse.x - start.mouse.x
        f.origin.y += mouse.y - start.mouse.y
        window.setFrameOrigin(f.origin)
        guard ended else { return }
        dragStart = nil
        // Re-attach to the nearest edge (or keep it free-floating).
        let vf = screen.visibleFrame
        let center = NSPoint(x: f.midX, y: f.midY)
        let distances: [(DockEdge, CGFloat)] = [
            (.left, center.x - vf.minX), (.right, vf.maxX - center.x),
            (.top, vf.maxY - center.y), (.bottom, center.y - vf.minY),
        ]
        let nearest = distances.min { $0.1 < $1.1 }!
        settings.update { c in
            if nearest.1 < 60 {
                c.panel.collapsed.edge = nearest.0
                switch nearest.0 {
                case .left, .right:
                    c.panel.collapsed.position = Double((f.minY - vf.minY) / max(vf.height - f.height, 1))
                default:
                    c.panel.collapsed.position = Double((f.minX - vf.minX) / max(vf.width - f.width, 1))
                }
            } else {
                c.panel.collapsed.edge = .floating
                c.panel.collapsed.freeOrigin = StoredRect(x: f.minX, y: f.minY, width: f.width, height: f.height)
            }
        }
        if model.theme.tokens.motionEnabled {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                window.animator().setFrame(targetFrame(), display: true)
            }
        } else {
            window.setFrame(targetFrame(), display: true)
        }
    }
}

/// The collapsed indicator itself.
struct CollapsedIndicator: View {
    var onActivate: () -> Void
    var onDrag: (Bool) -> Void

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var theme: ThemeManager
    @EnvironmentObject var terminals: TerminalManager
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @State private var hovering = false
    @State private var hoverTask: Task<Void, Never>?
    @State private var dragging = false

    var body: some View {
        let t = theme.tokens
        let c = settings.config.panel.collapsed
        let style = t.surface(.collapsed)
        let shape = RoundedRectangle(cornerRadius: c.style == .icon ? 11 : 100, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial).opacity(style.blur > 0.05 ? 1 : 0)
            shape.fill((style.tint ?? t.profile.material.baseColor).color.opacity(style.fillOpacity))
            if c.style == .handle {
                shape.fill(t.accent.opacity(hovering ? 0.55 : 0.32))
            } else {
                shape.fill(LinearGradient(colors: [t.accent.opacity(hovering ? 0.5 : 0.28), t.accent.opacity(0.08)],
                                          startPoint: .top, endPoint: .bottom))
            }
            shape.strokeBorder((t.isDark ? Color.white : Color.black).opacity(style.borderOpacity), lineWidth: 0.75)
            if c.style == .icon {
                InsetGlyph().stroke(t.text.opacity(0.85), lineWidth: 1.4).frame(width: 18, height: 15)
            }
            if c.showStatus, let status = statusColor(t) {
                Circle().fill(status).frame(width: 5, height: 5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: c.style == .icon ? .topTrailing : .center)
                    .padding(c.style == .icon ? 5 : 0)
            }
        }
        .scaleEffect(hovering && t.motionEnabled ? 1.06 : 1)
        .animation(t.quick, value: hovering)
        .contentShape(shape)
        .help(t.tooltips ? "Expand Inset" : "")
        .onHover { h in
            hovering = h
            hoverTask?.cancel()
            if h && c.expandOnHover {
                hoverTask = runLater(c.hoverDelay) { if hovering && !dragging { onActivate() } }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { v in
                    if dragging || hypot(v.translation.width, v.translation.height) > 3 {
                        dragging = true
                        onDrag(false)
                    }
                }
                .onEnded { _ in
                    if dragging { onDrag(true) } else { onActivate() }
                    dragging = false
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Expand Inset")
        .accessibilityAddTraits(.isButton)
    }

    private func statusColor(_ t: Tokens) -> Color? {
        if browser.downloads.activeCount > 0 { return t.accent }
        if terminals.hasUnseenOutput { return t.success }
        return nil
    }
}

/// The Inset mark: two offset rounded panels.
struct InsetGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        let back = CGRect(x: rect.minX, y: rect.minY, width: w * 0.72, height: h * 0.78)
        let front = CGRect(x: rect.minX + w * 0.36, y: rect.minY + h * 0.3, width: w * 0.64, height: h * 0.7)
        p.addRoundedRect(in: back, cornerSize: CGSize(width: w * 0.16, height: w * 0.16), style: .continuous)
        p.addRoundedRect(in: front, cornerSize: CGSize(width: w * 0.14, height: w * 0.14), style: .continuous)
        return p
    }
}
