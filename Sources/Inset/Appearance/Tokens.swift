import AppKit
import Combine
import InsetCore
import SwiftUI

extension RGBA {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    var rgba: RGBA {
        let c = usingColorSpace(.sRGB) ?? self
        return RGBA(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), Double(c.alphaComponent))
    }
}

/// Resolved design tokens for the current appearance. Views read these from
/// the environment instead of hard-coding colours, fonts and spacing.
struct Tokens {
    var isDark: Bool
    var profile: ThemeProfile
    var typography: TypographySettings
    var reduceMotion: Bool
    var animationsEnabled: Bool
    var tooltips: Bool

    // Colours
    var accent: Color { profile.colors.accent.color }
    var accentRGBA: RGBA { profile.colors.accent }
    var text: Color { profile.colors.textPrimary.color }
    var textSecondary: Color { profile.colors.textSecondary.color }
    var textTertiary: Color { profile.colors.textSecondary.color.opacity(0.65) }
    var base: Color { profile.material.baseColor.color }
    /// Text colour that reads on top of the accent.
    var onAccent: Color { profile.colors.accent.luminance > 0.45 ? Color(white: 0.08) : .white }
    var hairline: Color { (isDark ? Color.white : Color.black).opacity(isDark ? 0.10 : 0.09) }
    var fillSubtle: Color { (isDark ? Color.white : Color.black).opacity(isDark ? 0.06 : 0.045) }
    var fillHover: Color { (isDark ? Color.white : Color.black).opacity(isDark ? 0.09 : 0.065) }
    var fillPressed: Color { (isDark ? Color.white : Color.black).opacity(isDark ? 0.14 : 0.1) }
    /// Background of surfaces that float above content (menus, suggestion lists).
    var elevated: Color {
        isDark ? profile.material.baseColor.mixed(with: RGBA(1, 1, 1), 0.07).color
               : profile.material.baseColor.mixed(with: RGBA(1, 1, 1), 0.75).color
    }
    var danger: Color { isDark ? Color(red: 1, green: 0.47, blue: 0.47) : Color(red: 0.84, green: 0.2, blue: 0.2) }
    var success: Color { isDark ? Color(red: 0.45, green: 0.88, blue: 0.68) : Color(red: 0.1, green: 0.6, blue: 0.38) }

    func selectionFill(active: Bool = true) -> Color {
        switch profile.colors.selectionStyle {
        case .filled: return accent.opacity(active ? 0.9 : 0.5)
        case .tinted: return accent.opacity(isDark ? 0.18 : 0.14)
        case .outline: return Color.clear
        }
    }

    var selectionStroke: Color {
        profile.colors.selectionStyle == .outline ? accent.opacity(0.8) : Color.clear
    }

    var selectionText: Color {
        profile.colors.selectionStyle == .filled ? onAccent : text
    }

    // Metrics
    var scale: CGFloat { CGFloat(typography.scale) }
    var density: CGFloat { CGFloat(typography.density.factor) }
    var pad: CGFloat { 8 * density * CGFloat(typography.padding) * scale }
    var gap: CGFloat { 6 * density * CGFloat(typography.spacing) * scale }
    var buttonSize: CGFloat { CGFloat(typography.buttonSize) * scale * (0.85 + 0.15 * density) }
    var iconSize: CGFloat { CGFloat(typography.iconSize) * scale }
    var cornerRadius: CGFloat { CGFloat(profile.material.cornerRadius) }
    var innerRadius: CGFloat { max(cornerRadius - 6, 4) }
    var controlRadius: CGFloat { max(min(cornerRadius * 0.5, 9), 4) }

    // Fonts
    func ui(_ size: CGFloat, _ weight: Font.Weight? = nil) -> Font {
        let s = size * CGFloat(typography.fontSize / 13) * scale
        let w = weight ?? baseWeight
        if typography.interfaceFont.isEmpty {
            return .system(size: s, weight: w)
        }
        return .custom(typography.interfaceFont, size: s).weight(w)
    }

    var baseWeight: Font.Weight {
        switch typography.fontWeight {
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        }
    }

    var body: Font { ui(13) }
    var small: Font { ui(11.5) }
    var caption: Font { ui(10.5) }
    var tracking: CGFloat { CGFloat(typography.letterSpacing) }

    func uiNSFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let s = size * CGFloat(typography.fontSize / 13) * scale
        if !typography.interfaceFont.isEmpty, let f = NSFont(name: typography.interfaceFont, size: s) { return f }
        return .systemFont(ofSize: s, weight: weight)
    }

    // Motion
    var motionEnabled: Bool { animationsEnabled && !reduceMotion }
    var speed: Double { max(typography.animationSpeed, 0.1) }

    var snappy: Animation? {
        motionEnabled ? .spring(response: 0.3 / speed, dampingFraction: 0.86) : nil
    }
    var gentle: Animation? {
        motionEnabled ? .easeInOut(duration: 0.22 / speed) : nil
    }
    var quick: Animation? {
        motionEnabled ? .easeOut(duration: 0.12 / speed) : nil
    }

    func surface(_ kind: SurfaceKind) -> SurfaceStyle { profile.surface(kind) }

    static let fallback = Tokens(isDark: true, profile: BuiltInPresets.inset.dark, typography: TypographySettings(),
                                 reduceMotion: false, animationsEnabled: true, tooltips: true)
}

private struct TokensKey: EnvironmentKey {
    static let defaultValue = Tokens.fallback
}

extension EnvironmentValues {
    var tokens: Tokens {
        get { self[TokensKey.self] }
        set { self[TokensKey.self] = newValue }
    }
}

/// Resolves light/dark and publishes the current tokens.
@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    @Published private(set) var tokens: Tokens = .fallback
    @Published private(set) var systemIsDark = false

    private let settings = SettingsStore.shared
    private var cancellables = Set<AnyCancellable>()
    private var appearanceObservation: NSKeyValueObservation?

    private init() {
        systemIsDark = ThemeManager.currentSystemIsDark()
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                let dark = ThemeManager.currentSystemIsDark()
                if dark != self.systemIsDark { self.systemIsDark = dark; self.recompute() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.recompute() }
        }
        settings.$config
            .map { [$0.appearance.hashValue, $0.interface.hashValue, $0.performance.motion.hashValue,
                    $0.panel.animations.hashValue] }
            .removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.recompute() }
            }
            .store(in: &cancellables)
        recompute()
    }

    static func currentSystemIsDark() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    var isDark: Bool {
        switch settings.config.appearance.mode {
        case .system: return systemIsDark
        case .light: return false
        case .dark: return true
        }
    }

    var nsAppearance: NSAppearance? {
        NSAppearance(named: isDark ? .darkAqua : .aqua)
    }

    var reduceMotion: Bool {
        switch settings.config.performance.motion {
        case .system: return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        case .reduce: return true
        case .full: return false
        }
    }

    func recompute() {
        let c = settings.config
        let dark = isDark
        let t = Tokens(isDark: dark, profile: c.appearance.profile(dark: dark), typography: c.appearance.typography,
                       reduceMotion: reduceMotion, animationsEnabled: c.panel.animations, tooltips: c.interface.tooltips)
        tokens = t
    }
}
