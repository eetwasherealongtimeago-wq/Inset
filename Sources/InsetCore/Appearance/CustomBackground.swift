import Foundation

// MARK: - Layer kinds

public enum LayerKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case image, gradient, color, blobs, noise, glass, shape, text, video
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .image: return "Photo"
        case .gradient: return "Gradient"
        case .color: return "Color"
        case .blobs: return "Blobs"
        case .noise: return "Grain"
        case .glass: return "Frosted Glass"
        case .shape: return "Shape"
        case .text: return "Text"
        case .video: return "Video"
        }
    }
    public var symbol: String {
        switch self {
        case .image: return "photo"
        case .gradient: return "circle.lefthalf.filled"
        case .color: return "paintbucket"
        case .blobs: return "aqi.medium"
        case .noise: return "circle.dotted"
        case .glass: return "square.on.square.squareshape.controlhandles"
        case .shape: return "square.on.circle"
        case .text: return "textformat"
        case .video: return "film"
        }
    }
    public var summary: String {
        switch self {
        case .image: return "A picture you can move, scale, rotate and filter."
        case .gradient: return "Linear, radial or angular colour blend."
        case .color: return "A flat colour."
        case .blobs: return "Drifting colour blobs that merge like liquid."
        case .noise: return "Fine film grain."
        case .glass: return "Frosts everything below it."
        case .shape: return "A rectangle, ellipse, polygon or star with fill, outline and glow."
        case .text: return "A line or two of text in any style."
        case .video: return "A looping, muted video clip."
        }
    }
}

public enum LayerBlend: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, multiply, screen, overlay, softLight, add, color, luminosity, difference
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .softLight: return "Soft Light"
        case .add: return "Add"
        default: return rawValue.capitalized
        }
    }
}

public enum GradientKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case linear, radial, angular
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct GradientStop: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var position: Double
    public var color: RGBA
    public init(id: UUID = UUID(), position: Double, color: RGBA) {
        self.id = id
        self.position = position
        self.color = color
    }
}

public struct GradientSpec: Codable, Hashable, Sendable {
    public var kind: GradientKind
    public var stops: [GradientStop]
    /// Direction for linear/angular gradients, degrees (0 = left → right).
    public var angle: Double
    /// Centre for radial/angular gradients (0...1).
    public var centerX: Double
    public var centerY: Double
    /// Radial size relative to the larger side.
    public var radius: Double

    public init(kind: GradientKind = .linear, stops: [GradientStop]? = nil, angle: Double = 135,
                centerX: Double = 0.5, centerY: Double = 0.5, radius: Double = 0.8) {
        self.kind = kind
        self.stops = stops ?? [GradientStop(position: 0, color: RGBA(hex: 0xF07418)),
                               GradientStop(position: 1, color: RGBA(hex: 0x0A1426))]
        self.angle = angle
        self.centerX = centerX
        self.centerY = centerY
        self.radius = radius
    }

    public var sortedStops: [GradientStop] {
        stops.map { GradientStop(id: $0.id, position: min(max($0.position, 0), 1), color: $0.color) }
            .sorted { $0.position < $1.position }
    }

    /// Start and end points (unit square) for a linear gradient at `angle` degrees.
    public static func linearPoints(angle: Double) -> (start: (Double, Double), end: (Double, Double)) {
        let r = angle * .pi / 180
        let dx = cos(r) * 0.5, dy = sin(r) * 0.5
        return ((0.5 - dx, 0.5 - dy), (0.5 + dx, 0.5 + dy))
    }
}

public enum ImageFit: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill, fit, stretch, tile, original
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public struct ImageSpec: Codable, Hashable, Sendable {
    /// File name inside the background image store.
    public var assetID: String
    public var fit: ImageFit
    /// Offset of the image centre as a fraction of the panel size (−1...1).
    public var offsetX: Double
    public var offsetY: Double
    public var scale: Double
    public var rotation: Double
    public var flipHorizontal: Bool
    public var flipVertical: Bool
    public var saturation: Double   // 0...2
    public var brightness: Double   // -0.5...0.5
    public var contrast: Double     // 0.5...2
    public var hueRotation: Double  // degrees
    public var tint: RGBA
    public var tintAmount: Double   // 0...1

    public init(assetID: String, fit: ImageFit = .fill, offsetX: Double = 0, offsetY: Double = 0, scale: Double = 1,
                rotation: Double = 0, flipHorizontal: Bool = false, flipVertical: Bool = false, saturation: Double = 1,
                brightness: Double = 0, contrast: Double = 1, hueRotation: Double = 0,
                tint: RGBA = RGBA(hex: 0xF07418), tintAmount: Double = 0) {
        self.assetID = assetID
        self.fit = fit
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.scale = scale
        self.rotation = rotation
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
        self.saturation = saturation
        self.brightness = brightness
        self.contrast = contrast
        self.hueRotation = hueRotation
        self.tint = tint
        self.tintAmount = tintAmount
    }
}

public enum LayerMotion: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, drift, zoom, pan, rotate, sway, pulse, hueCycle
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .none: return "None"
        case .drift: return "Drift"
        case .zoom: return "Slow Zoom"
        case .pan: return "Pan"
        case .rotate: return "Rotate"
        case .sway: return "Sway"
        case .pulse: return "Breathe"
        case .hueCycle: return "Color Cycle"
        }
    }
}

public struct LayerAnimation: Codable, Hashable, Sendable {
    public var motion: LayerMotion
    /// 0...3 (1 = default pace).
    public var speed: Double
    /// 0...1 how far the motion goes.
    public var amount: Double
    public init(motion: LayerMotion = .none, speed: Double = 1, amount: Double = 0.5) {
        self.motion = motion
        self.speed = speed
        self.amount = amount
    }
}

/// The transform a layer's animation applies at a moment in time.
public struct LayerTransform: Equatable, Sendable {
    public var dx = 0.0          // fraction of width
    public var dy = 0.0          // fraction of height
    public var scale = 1.0
    public var rotation = 0.0    // degrees
    public var opacity = 1.0
    public var hue = 0.0         // degrees
    public init() {}

    public static func at(_ a: LayerAnimation, time: Double, seed: Double = 0) -> LayerTransform {
        var t = LayerTransform()
        let s = max(a.speed, 0)
        let amt = min(max(a.amount, 0), 1)
        let x = time * s
        switch a.motion {
        case .none: break
        case .drift:
            t.dx = amt * 0.08 * (0.6 * sin(x * 0.11 + seed) + 0.4 * sin(x * 0.067 + seed * 2))
            t.dy = amt * 0.08 * (0.6 * cos(x * 0.09 + seed) + 0.4 * sin(x * 0.053 + seed * 3))
            t.scale = 1 + amt * 0.06
        case .zoom:
            t.scale = 1 + amt * 0.18 * (0.5 - 0.5 * cos(x * 0.07 + seed))
        case .pan:
            t.dx = amt * 0.12 * sin(x * 0.05 + seed)
            t.scale = 1 + amt * 0.26  // overscan so edges never show
        case .rotate:
            t.rotation = (x * 4 * (0.25 + amt)).truncatingRemainder(dividingBy: 360)
        case .sway:
            t.rotation = amt * 8 * sin(x * 0.09 + seed)
            t.scale = 1 + amt * 0.08
        case .pulse:
            t.scale = 1 + amt * 0.05 * sin(x * 0.4 + seed)
            t.opacity = 1 - amt * 0.25 * (0.5 - 0.5 * cos(x * 0.4 + seed))
        case .hueCycle:
            t.hue = (x * 6 * (0.25 + amt)).truncatingRemainder(dividingBy: 360)
        }
        return t
    }
}

// MARK: - Layer

public struct BackgroundLayer: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: LayerKind
    public var visible: Bool
    public var opacity: Double
    public var blend: LayerBlend
    public var blur: Double            // points
    public var animation: LayerAnimation
    // Kind-specific values (unused ones are simply ignored).
    public var color: RGBA
    public var gradient: GradientSpec
    public var image: ImageSpec?
    public var blobs: AmbientSettings?
    public var grain: Double           // noise amount 0...1
    public var glassTint: RGBA
    public var glassStrength: Double   // 0...1 (frost thickness)
    // Added in 1.3 — optional so older files still load.
    public var shape: ShapeSpec?
    public var text: TextSpec?
    public var video: VideoSpec?
    /// Position, size and rotation for layers that don't keep their own (shapes, text, video, full-bleed layers).
    public var placement: LayerPlacement?
    /// Keyframed properties, played on the background's timeline.
    public var tracks: [KeyframeTrack]?
    /// How the layer reacts to the pointer.
    public var interaction: LayerInteraction?
    /// Locked layers can't be selected or moved on the editor canvas.
    public var locked: Bool?

    public init(id: UUID = UUID(), name: String? = nil, kind: LayerKind, visible: Bool = true, opacity: Double = 1,
                blend: LayerBlend = .normal, blur: Double = 0, animation: LayerAnimation = LayerAnimation(),
                color: RGBA = RGBA(hex: 0x0A1426), gradient: GradientSpec = GradientSpec(), image: ImageSpec? = nil,
                blobs: AmbientSettings? = nil, grain: Double = 0.3, glassTint: RGBA = RGBA(1, 1, 1, 1),
                glassStrength: Double = 0.5) {
        self.id = id
        self.name = name ?? kind.title
        self.kind = kind
        self.visible = visible
        self.opacity = opacity
        self.blend = blend
        self.blur = blur
        self.animation = animation
        self.color = color
        self.gradient = gradient
        self.image = image
        self.blobs = blobs
        self.grain = grain
        self.glassTint = glassTint
        self.glassStrength = glassStrength
    }

    public var isAnimated: Bool {
        guard visible else { return false }
        if kind == .video { return true }
        if hasKeyframes || isInteractive { return true }
        if kind == .blobs { return blobs?.animated ?? false }
        return animation.motion != .none && animation.speed > 0
    }

    /// Needs a clock tick to draw (motion presets, keyframes, pointer effects). Videos and blobs run their own clocks.
    public var needsClock: Bool {
        guard visible else { return false }
        if hasKeyframes || isInteractive { return true }
        return kind != .blobs && animation.motion != .none && animation.speed > 0
    }
}

// MARK: - Background

public struct CustomBackground: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// Bottom → top.
    public var layers: [BackgroundLayer]

    public init(id: String = UUID().uuidString, name: String = "Custom Background", layers: [BackgroundLayer] = []) {
        self.id = id
        self.name = name
        self.layers = layers
    }

    /// Keyframe timeline settings (duration and looping). Optional so older files still load.
    public var timeline: BackgroundTimeline?

    public var timing: BackgroundTimeline {
        get { timeline ?? BackgroundTimeline() }
        set { timeline = newValue }
    }

    public var isAnimated: Bool { layers.contains { $0.isAnimated } }
    public var needsClock: Bool { layers.contains { $0.needsClock } }
    public var isInteractive: Bool { layers.contains { $0.visible && $0.isInteractive } }
    public var hasKeyframes: Bool { layers.contains { $0.hasKeyframes } }

    /// Every image and video file the background refers to.
    public var assetIDs: [String] { layers.flatMap { [$0.image?.assetID, $0.video?.assetID].compactMap { $0 } } }

    /// A sensible starting point built from the current theme.
    public static func starter(from profile: ThemeProfile) -> CustomBackground {
        var blobs = profile.ambient
        blobs.enabled = true
        return CustomBackground(name: "My Background", layers: [
            BackgroundLayer(name: "Base", kind: .color, color: profile.material.baseColor),
            BackgroundLayer(name: "Blobs", kind: .blobs, blobs: blobs),
            BackgroundLayer(name: "Grain", kind: .noise, opacity: 1, blend: .overlay, grain: profile.material.grain * 0.6),
        ])
    }

    /// The same background with image references renamed (used when importing).
    public func remappingAssets(_ map: [String: String]) -> CustomBackground {
        var c = self
        for i in c.layers.indices {
            if let old = c.layers[i].image?.assetID, let new = map[old] { c.layers[i].image?.assetID = new }
            if let old = c.layers[i].video?.assetID, let new = map[old] { c.layers[i].video?.assetID = new }
        }
        return c
    }

    // MARK: Layer editing

    public mutating func move(_ id: UUID, by delta: Int) {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard layers.indices.contains(j) else { return }
        layers.swapAt(i, j)
    }

    public mutating func move(_ id: UUID, before target: UUID) {
        guard id != target, let from = layers.firstIndex(where: { $0.id == id }) else { return }
        let l = layers.remove(at: from)
        let to = layers.firstIndex(where: { $0.id == target }) ?? layers.count
        layers.insert(l, at: to)
    }

    @discardableResult
    public mutating func duplicate(_ id: UUID) -> UUID? {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = layers[i]
        copy.id = UUID()
        copy.name += " Copy"
        if var tracks = copy.tracks {
            for t in tracks.indices { for k in tracks[t].keyframes.indices { tracks[t].keyframes[k].id = UUID() } }
            copy.tracks = tracks
        }
        layers.insert(copy, at: i + 1)
        return copy.id
    }

    public mutating func remove(_ id: UUID) {
        layers.removeAll { $0.id == id }
    }
}

/// File format for an exported background, with its images embedded.
public struct BackgroundBundle: Codable, Sendable {
    public var format: String = "inset.background"
    public var version: Int = 1
    public var background: CustomBackground
    /// assetID → base64 file contents.
    public var images: [String: String]
    public init(background: CustomBackground, images: [String: String]) {
        self.background = background
        self.images = images
    }
}
