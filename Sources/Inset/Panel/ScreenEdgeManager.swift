import AppKit
import Combine
import InsetCore

/// Reveals the panel when the pointer rests against a screen edge.
///
/// Event-driven: it listens to mouse-moved events (which need no special
/// permission) only while edge activation is enabled and the panel isn't
/// expanded, so an idle pointer costs nothing.
@MainActor
final class ScreenEdgeManager {
    private unowned let model: AppModel
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let dwell = Debouncer()
    private var armed = true
    private var dwellPending = false
    private var cooldownUntil = Date.distantPast
    private var cancellables = Set<AnyCancellable>()

    init(model: AppModel) {
        self.model = model
        model.settings.$config.map(\.panel.edgeActivation).removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.update() } }
            .store(in: &cancellables)
        model.$panelState.removeDuplicates()
            .sink { [weak self] state in
                DispatchQueue.main.async {
                    if state != .expanded {
                        let cooldown = self?.model.settings.config.panel.edgeActivation.cooldown ?? 0.8
                        self?.cooldownUntil = Date().addingTimeInterval(cooldown)
                    }
                    self?.update()
                }
            }
            .store(in: &cancellables)
    }

    private var shouldListen: Bool {
        model.settings.config.panel.edgeActivation.enabled && model.panelState != .expanded
    }

    private func update() {
        if shouldListen {
            guard globalMonitor == nil else { return }
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
                Task { @MainActor in self?.pointerMoved() }
            }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
                Task { @MainActor in self?.pointerMoved() }
                return event
            }
        } else {
            if let m = globalMonitor { NSEvent.removeMonitor(m) }
            if let m = localMonitor { NSEvent.removeMonitor(m) }
            globalMonitor = nil
            localMonitor = nil
            dwell.cancel()
            armed = true
        }
    }

    private func pointerMoved() {
        guard shouldListen else { return }
        let atEdge = pointerIsAtEdge()
        if !atEdge {
            dwell.cancel()
            dwellPending = false
            armed = true
            return
        }
        guard armed, !dwellPending, Date() >= cooldownUntil, NSEvent.pressedMouseButtons == 0 else { return }
        dwellPending = true
        let seconds = model.settings.config.panel.edgeActivation.dwell
        dwell.schedule(after: max(seconds, 0.05)) { [weak self] in
            guard let self else { return }
            self.dwellPending = false
            // Still there after the dwell time? Then it was intentional.
            guard self.shouldListen, self.pointerIsAtEdge(), NSEvent.pressedMouseButtons == 0 else { return }
            self.armed = false
            self.model.panel?.show()
        }
    }

    private func pointerIsAtEdge() -> Bool {
        let e = model.settings.config.panel.edgeActivation
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return false }
        if e.display == .main, screen != NSScreen.screens.first { return false }
        if e.display == .pointer, let main = NSScreen.main, screen != main { return false }
        let f = screen.frame
        let tol = CGFloat(max(e.sensitivity, 0.5))
        let fraction = CGFloat(min(max(e.activationLength, 0.05), 1))
        let vBand = (f.midY - f.height * fraction / 2)...(f.midY + f.height * fraction / 2)
        let hBand = (f.midX - f.width * fraction / 2)...(f.midX + f.width * fraction / 2)
        let edge = e.edge == .floating ? .right : e.edge
        switch edge {
        case .right: return p.x >= f.maxX - tol && vBand.contains(p.y) && !hasNeighbour(screen, edge: .right)
        case .left: return p.x <= f.minX + tol && vBand.contains(p.y) && !hasNeighbour(screen, edge: .left)
        case .top: return p.y >= f.maxY - tol && hBand.contains(p.x)
        case .bottom: return p.y <= f.minY + tol && hBand.contains(p.x)
        case .floating: return false
        }
    }

    /// The shared edge between two displays isn't a real edge.
    private func hasNeighbour(_ screen: NSScreen, edge: DockEdge) -> Bool {
        let f = screen.frame
        return NSScreen.screens.contains { other in
            guard other != screen else { return false }
            let o = other.frame
            let overlaps = o.maxY > f.minY && o.minY < f.maxY
            return overlaps && (edge == .right ? abs(o.minX - f.maxX) < 1 : abs(o.maxX - f.minX) < 1)
        }
    }
}
