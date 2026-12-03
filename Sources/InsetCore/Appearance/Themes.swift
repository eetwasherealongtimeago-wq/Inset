import Foundation

public enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum SelectionStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case tinted, filled, outline
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct ThemeColors: Codable, Hashable, Sendable {
    public var accent: RGBA
    public var textPrimary: RGBA
    public var textSecondary: RGBA
    public var selectionStyle: SelectionStyle

    public init(accent: RGBA, textPrimary: RGBA, textSecondary: RGBA, selectionStyle: SelectionStyle = .tinted) {
        self.accent = accent
        self.textPrimary = textPrimary
        self.textSecondary = textSecondary
        self.selectionStyle = selectionStyle
    }
}

/// The interface regions that can override the global material.
public enum SurfaceKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case newTab, toolbar, tabBar, searchField, terminal, navigation, settings, collapsed
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .newTab: return "New Tab Page"
        case .toolbar: return "Browser Toolbar"
        case .tabBar: return "Tab Bar"
        case .searchField: return "Search Field"
        case .terminal: return "Terminal"
        case .navigation: return "Navigation Rail"
        case .settings: return "Settings"
        case .collapsed: return "Collapsed Panel"
        }
    }
}

/// Appearance of one glass surface. When `inherit` is true the global values apply.
public struct SurfaceStyle: Codable, Hashable, Sendable {
    public var inherit: Bool
    /// Opacity of the surface fill (0 = fully clear glass).
    public var fillOpacity: Double
    /// Backdrop blur strength 0...1 (0 disables the blur entirely, which is cheapest).
    public var blur: Double
    public var tint: RGBA?
    public var borderOpacity: Double
    public var cornerRadius: Double
    /// Terminal / new tab: how much of the ambient background shows through (0...1).
    public var ambientVisibility: Double

    public init(inherit: Bool = true, fillOpacity: Double = 0.5, blur: Double = 0, tint: RGBA? = nil,
                borderOpacity: Double = 0.12, cornerRadius: Double = 10, ambientVisibility: Double = 1) {
        self.inherit = inherit
        self.fillOpacity = fillOpacity
        self.blur = blur
        self.tint = tint
        self.borderOpacity = borderOpacity
        self.cornerRadius = cornerRadius
        self.ambientVisibility = ambientVisibility
    }

    /// The defaults each surface starts from.
    public static func defaults(for kind: SurfaceKind) -> SurfaceStyle {
        switch kind {
        case .newTab: return SurfaceStyle(fillOpacity: 0, blur: 0, borderOpacity: 0, cornerRadius: 12, ambientVisibility: 1)
        case .toolbar: return SurfaceStyle(fillOpacity: 0.0, blur: 0, borderOpacity: 0, cornerRadius: 0)
        case .tabBar: return SurfaceStyle(fillOpacity: 0.0, blur: 0, borderOpacity: 0, cornerRadius: 0)
        case .searchField: return SurfaceStyle(fillOpacity: 0.55, blur: 0.0, borderOpacity: 0.16, cornerRadius: 14)
        case .terminal: return SurfaceStyle(fillOpacity: 0.88, blur: 0, borderOpacity: 0.1, cornerRadius: 10, ambientVisibility: 0.35)
        case .navigation: return SurfaceStyle(fillOpacity: 0.0, blur: 0, borderOpacity: 0, cornerRadius: 0)
        case .settings: return SurfaceStyle(fillOpacity: 0.7, blur: 0, borderOpacity: 0.1, cornerRadius: 10)
        case .collapsed: return SurfaceStyle(fillOpacity: 0.78, blur: 0.6, borderOpacity: 0.2, cornerRadius: 20)
        }
    }
}

/// Everything that defines how Inset looks in one appearance (light or dark).
public struct ThemeProfile: Codable, Hashable, Sendable {
    public var material: MaterialSettings
    public var ambient: AmbientSettings
    public var colors: ThemeColors
    public var surfaces: [String: SurfaceStyle]
    /// A layered custom background; nil uses the theme's animated background.
    public var background: CustomBackground?

    public init(material: MaterialSettings, ambient: AmbientSettings, colors: ThemeColors,
                surfaces: [String: SurfaceStyle] = [:], background: CustomBackground? = nil) {
        self.material = material
        self.ambient = ambient
        self.colors = colors
        self.surfaces = surfaces
        self.background = background
    }

    /// The effective style for a surface, applying inheritance.
    public func surface(_ kind: SurfaceKind) -> SurfaceStyle {
        if let s = surfaces[kind.rawValue], !s.inherit { return s }
        var d = SurfaceStyle.defaults(for: kind)
        d.inherit = true
        // Inherited surfaces track the global border and corner settings.
        if !material.borderVisible { d.borderOpacity = 0 }
        else if d.borderOpacity > 0 { d.borderOpacity = material.borderOpacity }
        if kind == .searchField || kind == .collapsed || kind == .settings || kind == .terminal {
            d.cornerRadius = min(d.cornerRadius, max(material.cornerRadius - 4, 2))
            if kind == .collapsed { d.cornerRadius = 100 } // pill
        }
        return d
    }

    public mutating func setSurface(_ kind: SurfaceKind, _ style: SurfaceStyle) {
        surfaces[kind.rawValue] = style
    }

    public var isDark: Bool { material.baseColor.isDark }
}

public struct AppearancePreset: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var builtIn: Bool
    public var light: ThemeProfile
    public var dark: ThemeProfile

    public init(id: String = UUID().uuidString, name: String, builtIn: Bool = false, light: ThemeProfile, dark: ThemeProfile) {
        self.id = id
        self.name = name
        self.builtIn = builtIn
        self.light = light
        self.dark = dark
    }
}

/// A file containing exported presets.
public struct PresetBundle: Codable, Sendable {
    public var format: String = "inset.presets"
    public var version: Int = 1
    public var presets: [AppearancePreset]
    /// Images used by custom backgrounds (assetID → base64), so themes travel complete.
    public var images: [String: String]?
    public init(presets: [AppearancePreset], images: [String: String]? = nil) {
        self.presets = presets
        self.images = images
    }
}

// MARK: - Built-in presets

public enum BuiltInPresets {
    public static let defaultID = "inset"

    public static var all: [AppearancePreset] {
        [inset, graphite, frost, midnight, silver, aurora, solid, clear]
    }

    public static func preset(id: String) -> AppearancePreset? { all.first { $0.id == id } }

    private static func blob(_ hex: UInt32, _ size: Double, _ x: Double, _ y: Double, _ seed: Double,
                             opacity: Double = 1, speed: Double = 1) -> Blob {
        Blob(id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012llX", UInt64(seed * 1000) ^ UInt64(hex))) ?? UUID(),
             color: RGBA(hex: hex), size: size, x: x, y: y, opacity: opacity, speed: speed, seed: seed)
    }

    private static func light(base: UInt32, tint: UInt32 = 0xFFFFFF, accent: UInt32, blobs: [Blob],
                              text: UInt32 = 0x1B1D22, secondary: UInt32 = 0x6A707B,
                              tweak: (inout MaterialSettings, inout AmbientSettings) -> Void = { _, _ in }) -> ThemeProfile {
        var m = MaterialSettings(baseColor: RGBA(hex: base), glassTint: RGBA(hex: tint), glassOpacity: 0.26,
                                 matte: 0.32, blurRadius: 0.5, frost: 0.45, saturation: 1.0, brightness: 1.0,
                                 vibrancy: 0.25, ambientLighting: 1.0, grain: 0.22, reflection: 0.35,
                                 borderOpacity: 0.1, shadowIntensity: 0.32)
        var a = AmbientSettings(blobs: blobs, overallOpacity: 0.9, blend: .normal, gradientLighting: 0.45)
        tweak(&m, &a)
        return ThemeProfile(material: m, ambient: a,
                            colors: ThemeColors(accent: RGBA(hex: accent), textPrimary: RGBA(hex: text),
                                                textSecondary: RGBA(hex: secondary)))
    }

    private static func dark(base: UInt32, tint: UInt32, accent: UInt32, blobs: [Blob],
                             text: UInt32 = 0xE7ECF4, secondary: UInt32 = 0x8E9AAE,
                             tweak: (inout MaterialSettings, inout AmbientSettings) -> Void = { _, _ in }) -> ThemeProfile {
        var m = MaterialSettings(baseColor: RGBA(hex: base), glassTint: RGBA(hex: tint), glassOpacity: 0.2,
                                 matte: 0.38, blurRadius: 0.5, frost: 0.18, saturation: 1.0, brightness: 1.0,
                                 vibrancy: 0.2, ambientLighting: 0.95, grain: 0.3, reflection: 0.25,
                                 borderOpacity: 0.12, shadowIntensity: 0.5)
        var a = AmbientSettings(blobs: blobs, overallOpacity: 0.72, blend: .screen, gradientLighting: 0.25)
        tweak(&m, &a)
        return ThemeProfile(material: m, ambient: a,
                            colors: ThemeColors(accent: RGBA(hex: accent), textPrimary: RGBA(hex: text),
                                                textSecondary: RGBA(hex: secondary)))
    }

    /// Default: white and silver with orange in light mode; dark navy with
    /// light blue and green in dark mode.
    public static let inset = AppearancePreset(
        id: defaultID, name: "Inset", builtIn: true,
        light: light(base: 0xF2F3F5, accent: 0xF07418, blobs: [
            blob(0xFF9F5A, 0.42, 0.16, 0.22, 1.3),
            blob(0xC7CCD4, 0.50, 0.82, 0.18, 7.1),
            blob(0xFFC9A0, 0.40, 0.78, 0.78, 13.7, speed: 0.8),
            blob(0xD9DDE3, 0.46, 0.30, 0.82, 21.9),
            blob(0xFFB37A, 0.26, 0.55, 0.48, 31.3, opacity: 0.7, speed: 1.2),
        ]),
        dark: dark(base: 0x0A1426, tint: 0x0D1A30, accent: 0x6FD6E6, blobs: [
            blob(0x3E9BE0, 0.44, 0.18, 0.24, 2.9),
            blob(0x3CCFA6, 0.40, 0.84, 0.30, 9.3),
            blob(0x1C4A8F, 0.52, 0.72, 0.84, 17.1, speed: 0.8),
            blob(0x2FAFB8, 0.34, 0.26, 0.80, 25.7),
            blob(0x7FC4F5, 0.24, 0.55, 0.50, 37.9, opacity: 0.6, speed: 1.2),
        ])
    )

    public static let graphite = AppearancePreset(
        id: "graphite", name: "Graphite", builtIn: true,
        light: light(base: 0xE8E9EC, accent: 0x5C6B80, blobs: [
            blob(0xB9C0CA, 0.48, 0.2, 0.25, 3.1),
            blob(0x9AA6B6, 0.40, 0.8, 0.7, 11.2),
            blob(0xD3D7DD, 0.46, 0.7, 0.18, 19.5),
        ]),
        dark: dark(base: 0x15171B, tint: 0x1A1C21, accent: 0xAEBBCC, blobs: [
            blob(0x8A94A3, 0.46, 0.2, 0.25, 3.1),
            blob(0x51627A, 0.50, 0.8, 0.72, 11.2),
            blob(0x6C7889, 0.40, 0.72, 0.2, 19.5),
            blob(0x3E4A5C, 0.44, 0.25, 0.82, 27.4),
        ], text: 0xE6E8EC, secondary: 0x8F96A1) { _, a in a.overallOpacity = 0.55 }
    )

    public static let frost = AppearancePreset(
        id: "frost", name: "Frost", builtIn: true,
        light: light(base: 0xEEF3F8, accent: 0x3D8FD6, blobs: [
            blob(0xBFD8EE, 0.5, 0.2, 0.2, 4.4),
            blob(0xD9E6F2, 0.46, 0.8, 0.3, 12.8),
            blob(0xA9C8E4, 0.4, 0.6, 0.85, 22.2),
        ]) { m, _ in m.frost = 0.7; m.matte = 0.45 },
        dark: dark(base: 0x0E1620, tint: 0x121C28, accent: 0x8CC4F2, blobs: [
            blob(0x4E7DA8, 0.48, 0.2, 0.22, 4.4),
            blob(0x7FA9CC, 0.36, 0.8, 0.35, 12.8),
            blob(0x2E557D, 0.5, 0.6, 0.85, 22.2),
        ]) { m, _ in m.frost = 0.4 }
    )

    public static let midnight = AppearancePreset(
        id: "midnight", name: "Midnight", builtIn: true,
        light: light(base: 0xEEEEF6, accent: 0x5A55D6, blobs: [
            blob(0xC6C3F2, 0.48, 0.2, 0.25, 5.2),
            blob(0xB5C8F0, 0.42, 0.78, 0.7, 14.1),
            blob(0xDCD3F5, 0.4, 0.7, 0.2, 23.3),
        ]),
        dark: dark(base: 0x070A16, tint: 0x0A0E1E, accent: 0x9C94FF, blobs: [
            blob(0x3446B8, 0.5, 0.2, 0.25, 5.2),
            blob(0x5A39A8, 0.44, 0.8, 0.7, 14.1),
            blob(0x1C5E9E, 0.4, 0.7, 0.2, 23.3),
            blob(0x2A2F7A, 0.46, 0.3, 0.85, 33.7),
        ], text: 0xE8E8F6, secondary: 0x8D8FB0)
    )

    public static let silver = AppearancePreset(
        id: "silver", name: "Silver", builtIn: true,
        light: light(base: 0xEDEEF0, accent: 0x6B7380, blobs: [
            blob(0xD0D3D8, 0.5, 0.25, 0.3, 6.6),
            blob(0xBEC2C9, 0.44, 0.75, 0.7, 15.4),
            blob(0xE2E4E8, 0.46, 0.7, 0.2, 24.8),
        ]) { m, _ in m.saturation = 0.6 },
        dark: dark(base: 0x1B1C1F, tint: 0x202125, accent: 0xC4C9D1, blobs: [
            blob(0x6E727A, 0.48, 0.25, 0.3, 6.6),
            blob(0x8C9099, 0.38, 0.75, 0.7, 15.4),
            blob(0x4A4D54, 0.5, 0.7, 0.2, 24.8),
        ], text: 0xECEDEF, secondary: 0x9A9DA4) { m, a in m.saturation = 0.6; a.overallOpacity = 0.5 }
    )

    public static let aurora = AppearancePreset(
        id: "aurora", name: "Aurora", builtIn: true,
        light: light(base: 0xF0F5F3, accent: 0x14A37F, blobs: [
            blob(0x9FE8C9, 0.46, 0.2, 0.2, 8.8),
            blob(0xA6D4F2, 0.42, 0.8, 0.3, 16.6),
            blob(0xD0BDF6, 0.4, 0.6, 0.85, 26.4),
            blob(0xBDF0E0, 0.3, 0.3, 0.75, 35.2),
        ]),
        dark: dark(base: 0x061317, tint: 0x081A1F, accent: 0x5EE6B0, blobs: [
            blob(0x23C38C, 0.46, 0.2, 0.2, 8.8),
            blob(0x2490D0, 0.42, 0.8, 0.3, 16.6),
            blob(0x7A4FE0, 0.4, 0.6, 0.85, 26.4),
            blob(0x18A3A0, 0.3, 0.3, 0.75, 35.2),
        ]) { _, a in a.overallOpacity = 0.78; a.movementSpeed = 1.2 }
    )

    public static let solid = AppearancePreset(
        id: "solid", name: "Solid", builtIn: true,
        light: light(base: 0xF5F5F7, accent: 0xF07418, blobs: []) { m, a in
            a.enabled = false; m.grain = 0; m.reflection = 0; m.frost = 0; m.matte = 0; m.glassOpacity = 0
        },
        dark: dark(base: 0x111A2B, tint: 0x111A2B, accent: 0x6FD6E6, blobs: []) { m, a in
            a.enabled = false; m.grain = 0; m.reflection = 0; m.frost = 0; m.matte = 0; m.glassOpacity = 0
        }
    )

    public static let clear = AppearancePreset(
        id: "clear", name: "Clear", builtIn: true,
        light: light(base: 0xF4F5F7, accent: 0xF07418, blobs: []) { m, a in
            a.enabled = false; m.revealDesktop = true; m.backgroundTransparency = 0.55; m.grain = 0.1; m.glassOpacity = 0.1
        },
        dark: dark(base: 0x0A1426, tint: 0x0A1426, accent: 0x6FD6E6, blobs: []) { m, a in
            a.enabled = false; m.revealDesktop = true; m.backgroundTransparency = 0.5; m.grain = 0.15; m.glassOpacity = 0.1
        }
    )
}
