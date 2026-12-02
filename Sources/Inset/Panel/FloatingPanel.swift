import AppKit
import InsetCore
import QuartzCore

/// The borderless floating window that hosts the expanded interface.
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .fullSizeContentView, .resizable],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        becomesKeyOnlyIfNeeded = false
        worksWhenModal = true
        title = "Inset"
        setAccessibilityTitle("Inset")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// ⌘W reaches here only when no shortcut claimed it; never close the panel window itself.
    override func performClose(_ sender: Any?) {
        AppModel.shared?.panel?.hide()
    }
}

/// Root content view: clips to the rounded shape, draws the hairline border
/// and optionally shows the desktop through a behind-window blur.
final class PanelContentView: NSView {
    let container = NSView()
    private let desktopBlur = NSVisualEffectView()
    private let border = CAShapeLayer()

    init(content: NSView) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous

        desktopBlur.material = .hudWindow
        desktopBlur.blendingMode = .behindWindow
        desktopBlur.state = .active
        desktopBlur.isHidden = true

        container.wantsLayer = true
        for v in [desktopBlur, container] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
            NSLayoutConstraint.activate([
                v.leadingAnchor.constraint(equalTo: leadingAnchor),
                v.trailingAnchor.constraint(equalTo: trailingAnchor),
                v.topAnchor.constraint(equalTo: topAnchor),
                v.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        border.fillColor = nil
        border.zPosition = 100
        layer?.addSublayer(border)
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(material m: MaterialSettings, isDark: Bool) {
        layer?.cornerRadius = CGFloat(m.cornerRadius)
        desktopBlur.isHidden = !m.revealDesktop
        desktopBlur.material = isDark ? .hudWindow : .popover
        border.isHidden = !m.borderVisible || m.borderWidth <= 0
        border.lineWidth = CGFloat(m.borderWidth)
        let base: NSColor = isDark ? .white : .black
        border.strokeColor = base.withAlphaComponent(CGFloat(m.borderOpacity) * (isDark ? 1 : 0.8)).cgColor
        needsLayout = true
        window?.invalidateShadow()
    }

    override func layout() {
        super.layout()
        let inset = border.lineWidth / 2
        let r = max((layer?.cornerRadius ?? 0) - inset, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        border.frame = bounds
        border.path = CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerWidth: r, cornerHeight: r, transform: nil)
        CATransaction.commit()
    }

    /// Plays a transform animation on the content (render-server only, no relayout).
    func animateTransform(from: CATransform3D, to: CATransform3D, duration: CFTimeInterval, timing: CAMediaTimingFunction) {
        guard let layer = container.layer else { return }
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = NSValue(caTransform3D: from)
        a.toValue = NSValue(caTransform3D: to)
        a.duration = duration
        a.timingFunction = timing
        a.fillMode = .both
        a.isRemovedOnCompletion = true
        layer.removeAnimation(forKey: "inset.transform")
        layer.add(a, forKey: "inset.transform")
    }

    func cancelAnimations() {
        container.layer?.removeAnimation(forKey: "inset.transform")
    }
}
