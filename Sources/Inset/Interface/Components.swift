import AppKit
import InsetCore
import SwiftUI

/// A compact icon button with hover and pressed states. No permanent capsule:
/// the background appears only on hover, keeping the chrome quiet.
struct IconButton: View {
    @Environment(\.tokens) private var t
    @Environment(\.isEnabled) private var isEnabled
    let symbol: String
    var help: String = ""
    var shortcut: ShortcutAction?
    var active = false
    var size: CGFloat? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let side = size ?? t.buttonSize
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: t.iconSize * 0.95, weight: .medium))
                .foregroundStyle(active ? t.accent : (hovering ? t.text : t.textSecondary))
                .frame(width: side, height: side)
                .background(
                    RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
                        .fill(active ? t.accent.opacity(0.14) : (hovering ? t.fillHover : .clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .opacity(isEnabled ? 1 : 0.35)
        .onHover { hovering = $0 }
        .animation(t.quick, value: hovering)
        .help(tooltip)
        .accessibilityLabel(help)
    }

    private var tooltip: String {
        guard t.tooltips, !help.isEmpty else { return "" }
        if let shortcut, let combo = SettingsStore.shared.config.shortcuts.combo(for: shortcut) {
            return "\(help)  \(combo.display)"
        }
        return help
    }
}

struct PressableStyle: ButtonStyle {
    @Environment(\.tokens) private var t
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && t.motionEnabled ? 0.94 : 1)
            .animation(t.quick, value: configuration.isPressed)
    }
}

/// A text button used for small, clearly labelled actions.
struct TextButton: View {
    @Environment(\.tokens) private var t
    let title: String
    var prominent = false
    var destructive = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(t.ui(12, .medium))
                .foregroundStyle(prominent ? t.onAccent : (destructive ? t.danger : t.text))
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
                        .fill(prominent ? t.accent.opacity(hovering ? 0.9 : 1) : (hovering ? t.fillHover : t.fillSubtle))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
    }
}

/// Glass surface: tinted fill, optional backdrop blur, hairline border and a
/// faint top reflection. Blur is only used when the style asks for it.
struct GlassSurface: ViewModifier {
    @Environment(\.tokens) private var t
    var kind: SurfaceKind
    var cornerRadius: CGFloat? = nil
    var shadow = false

    func body(content: Content) -> some View {
        let s = t.surface(kind)
        let r = cornerRadius ?? CGFloat(s.cornerRadius)
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        let m = t.profile.material
        let tint = (s.tint ?? (t.isDark ? m.baseColor.mixed(with: RGBA(1, 1, 1), 0.06) : RGBA(1, 1, 1))).color
        content
            .background(
                ZStack {
                    if s.blur > 0.02 {
                        shape.fill(s.blur > 0.6 ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.ultraThinMaterial))
                    }
                    shape.fill(tint.opacity(s.fillOpacity))
                    if m.reflection > 0.01 {
                        shape.fill(LinearGradient(colors: [Color.white.opacity(0.10 * m.reflection * (t.isDark ? 0.6 : 1.2)), .clear],
                                                  startPoint: .top, endPoint: .center))
                    }
                }
                .shadow(color: Color.black.opacity(shadow ? 0.25 * m.shadowIntensity * (t.isDark ? 1.4 : 1) : 0),
                        radius: shadow ? 6 + 18 * m.shadowSoftness : 0, y: shadow ? 4 : 0)
            )
            .overlay(
                shape.strokeBorder((t.isDark ? Color.white : Color.black).opacity(s.borderOpacity * (t.isDark ? 1 : 0.9)),
                                   lineWidth: max(CGFloat(m.borderWidth) * 0.75, 0.5))
            )
            .clipShape(shape)
    }
}

extension View {
    func glass(_ kind: SurfaceKind, cornerRadius: CGFloat? = nil, shadow: Bool = false) -> some View {
        modifier(GlassSurface(kind: kind, cornerRadius: cornerRadius, shadow: shadow))
    }

    @ViewBuilder
    func `if`<V: View>(_ condition: Bool, transform: (Self) -> V) -> some View {
        if condition { transform(self) } else { self }
    }
}

/// A floating card used for menus, suggestion lists and popovers.
struct ElevatedCard: ViewModifier {
    @Environment(\.tokens) private var t
    var radius: CGFloat = 12
    func body(content: Content) -> some View {
        let m = t.profile.material
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(t.elevated)
                    .shadow(color: .black.opacity((t.isDark ? 0.45 : 0.16) * (0.4 + m.shadowIntensity)),
                            radius: 8 + 16 * m.shadowSoftness, y: 6)
            )
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.75))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func elevated(radius: CGFloat = 12) -> some View { modifier(ElevatedCard(radius: radius)) }
}

/// Transparent strip that drags the borderless panel. Double-click re-docks it.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                AppModel.shared?.panel?.redock()
                return
            }
            window?.performDrag(with: event)
        }
    }
}

/// Invisible edge that resizes the panel.
struct ResizeEdge: NSViewRepresentable {
    enum Edge { case left, right, top, bottom }
    let edge: Edge

    func makeNSView(context: Context) -> NSView { ResizeView(edge: edge) }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView as? ResizeView)?.edge = edge }

    final class ResizeView: NSView {
        var edge: Edge
        private var startFrame = NSRect.zero
        private var startMouse = NSPoint.zero

        init(edge: Edge) {
            self.edge = edge
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: (edge == .left || edge == .right) ? .resizeLeftRight : .resizeUpDown)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            startFrame = window.frame
            startMouse = NSEvent.mouseLocation
            AppModel.shared?.panel?.isUserResizing = true
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let now = NSEvent.mouseLocation
            let dx = now.x - startMouse.x, dy = now.y - startMouse.y
            var f = startFrame
            let minW = window.minSize.width, minH = window.minSize.height
            switch edge {
            case .left:
                let w = max(minW, startFrame.width - dx)
                f.origin.x = startFrame.maxX - w
                f.size.width = w
            case .right:
                f.size.width = max(minW, startFrame.width + dx)
            case .bottom:
                let h = max(minH, startFrame.height - dy)
                f.origin.y = startFrame.maxY - h
                f.size.height = h
            case .top:
                f.size.height = max(minH, startFrame.height + dy)
            }
            if let screen = window.screen { f = f.intersection(screen.visibleFrame) }
            window.setFrame(f, display: true)
        }

        override func mouseUp(with event: NSEvent) {
            AppModel.shared?.panel?.isUserResizing = false
        }
    }
}

/// Hosts an existing NSView (a WKWebView or TerminalView) inside SwiftUI
/// without SwiftUI ever recreating it.
struct HostedView: NSViewRepresentable {
    let view: NSView
    var visible = true

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        if #available(macOS 14.0, *) { container.clipsToBounds = true }
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if container.subviews.first !== view {
            container.subviews.forEach { $0.removeFromSuperview() }
            view.removeFromSuperview()
            view.frame = container.bounds
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
        }
        // Hidden views are skipped by the compositor entirely.
        if container.isHidden == visible { container.isHidden = !visible }
    }
}

/// A one-line hint or notice that floats near the bottom of the panel.
struct ToastView: View {
    @Environment(\.tokens) private var t
    let message: String
    var body: some View {
        Text(message)
            .font(t.ui(12, .medium))
            .foregroundStyle(t.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .elevated(radius: 10)
    }
}

/// Section heading used in popovers and sidebars.
struct PaneHeader<Trailing: View>: View {
    @Environment(\.tokens) private var t
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(t.ui(12.5, .semibold)).foregroundStyle(t.text)
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}

/// Plain search field used in popovers, the palette and settings.
struct SearchBox: View {
    @Environment(\.tokens) private var t
    let placeholder: String
    @Binding var text: String
    var focus: FocusState<Bool>.Binding? = nil
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .medium)).foregroundStyle(t.textTertiary)
            field
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(t.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous).fill(t.fillSubtle))
    }

    @ViewBuilder private var field: some View {
        let f = TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(t.ui(12.5))
            .foregroundStyle(t.text)
            .onSubmit(onSubmit)
        if let focus { f.focused(focus) } else { f }
    }
}

/// Simple favicon-less site badge: first letter on a tinted square derived from the host.
struct SiteBadge: View {
    @Environment(\.tokens) private var t
    let host: String
    var size: CGFloat = 16

    var body: some View {
        let letter = host.replacingOccurrences(of: "www.", with: "").first.map { String($0).uppercased() } ?? "·"
        let hue = Double(abs(host.hashValueStable) % 360) / 360
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Color(hue: hue, saturation: t.isDark ? 0.35 : 0.3, brightness: t.isDark ? 0.42 : 0.88))
            .overlay(Text(letter).font(.system(size: size * 0.58, weight: .semibold, design: .rounded))
                .foregroundStyle(t.isDark ? Color.white.opacity(0.9) : Color.black.opacity(0.65)))
            .frame(width: size, height: size)
    }
}

extension String {
    /// Deterministic across launches (unlike `hashValue`).
    var hashValueStable: Int {
        var h: UInt32 = 2_166_136_261
        for b in utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int(h & 0x7FFF_FFFF)
    }
}
