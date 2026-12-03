import Foundation

// Layer content and animation added for the background editor: shapes, text,
// video, a unified position/size/rotation, keyframes on a timeline, and
// pointer interactions. Everything here is optional on `BackgroundLayer`, so
// backgrounds saved by older versions load unchanged.

// MARK: - Placement

/// Where a layer sits: the offset of its centre from the middle of the panel
/// (as a fraction of the panel's width and height), its scale and rotation.
public struct LayerPlacement: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var scale: Double
    public var rotation: Double   // degrees
    public init(x: Double = 0, y: Double = 0, scale: Double = 1, rotation: Double = 0) {
        self.x = x
        self.y = y
        self.scale = scale
        self.rotation = rotation
    }
}

// MARK: - Shapes

public enum ShapeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case rectangle, ellipse, polygon, star
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var symbol: String {
        switch self {
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .polygon: return "hexagon"
        case .star: return "star"
        }
    }
}

public enum ShapeFill: String, Codable, CaseIterable, Identifiable, Sendable {
    case solid, gradient, none
    public var id: String { rawValue }
    public var title: String { self == .none ? "None" : rawValue.capitalized }
}

public struct ShapeSpec: Codable, Hashable, Sendable {
    public var shape: ShapeKind
    /// Size as a fraction of the panel's shorter side.
    public var width: Double
    public var height: Double
    /// Rectangle corner radius as a fraction of the shape's shorter side (0...0.5).
    public var cornerRadius: Double
    /// Polygon sides / star points.
    public var sides: Int
    /// Star inner radius (0.1...0.95 of the outer radius).
    public var innerRadius: Double
    public var fill: ShapeFill
    public var color: RGBA
    public var gradient: GradientSpec
    public var strokeColor: RGBA
    public var strokeWidth: Double     // points
    public var glowColor: RGBA
    public var glowRadius: Double      // points

    public init(shape: ShapeKind = .ellipse, width: Double = 0.45, height: Double = 0.45, cornerRadius: Double = 0.18,
                sides: Int = 6, innerRadius: Double = 0.45, fill: ShapeFill = .solid, color: RGBA = RGBA(hex: 0xF07418),
                gradient: GradientSpec = GradientSpec(), strokeColor: RGBA = RGBA(1, 1, 1, 0.8), strokeWidth: Double = 0,
                glowColor: RGBA = RGBA(hex: 0xF07418), glowRadius: Double = 0) {
        self.shape = shape
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.sides = sides
        self.innerRadius = innerRadius
        self.fill = fill
        self.color = color
        self.gradient = gradient
        self.strokeColor = strokeColor
        self.strokeWidth = strokeWidth
        self.glowColor = glowColor
        self.glowRadius = glowRadius
    }
}

public enum ShapeGeometry {
    /// Corner points of a regular polygon or star inside the unit square
    /// (−0.5...0.5 on both axes), starting at the top and going clockwise.
    public static func points(_ kind: ShapeKind, sides: Int, innerRadius: Double) -> [(Double, Double)] {
        switch kind {
        case .polygon:
            let n = min(max(sides, 3), 24)
            return (0..<n).map { i in
                let a = -Double.pi / 2 + Double(i) * 2 * .pi / Double(n)
                return (0.5 * cos(a), 0.5 * sin(a))
            }
        case .star:
            let n = min(max(sides, 3), 24)
            let inner = min(max(innerRadius, 0.1), 0.95)
            return (0..<(n * 2)).map { i in
                let a = -Double.pi / 2 + Double(i) * .pi / Double(n)
                let r = i.isMultiple(of: 2) ? 0.5 : 0.5 * inner
                return (r * cos(a), r * sin(a))
            }
        case .rectangle:
            return [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)]
        case .ellipse:
            return []
        }
    }
}

// MARK: - Text

public enum TextFontStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, rounded, serif, monospaced
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .system: return "Default"
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .monospaced: return "Mono"
        }
    }
}

public enum TextWeightOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case thin, light, regular, medium, semibold, bold, heavy, black
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum TextAlignmentOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case leading, center, trailing
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .leading: return "Left"
        case .center: return "Center"
        case .trailing: return "Right"
        }
    }
    public var symbol: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }
}

public struct TextSpec: Codable, Hashable, Sendable {
    public var text: String
    public var font: TextFontStyle
    public var weight: TextWeightOption
    /// Point size at a 720 pt tall panel; scales with the panel.
    public var size: Double
    public var color: RGBA
    public var alignment: TextAlignmentOption
    public var italic: Bool
    public var tracking: Double        // points
    public var lineSpacing: Double     // points
    public var shadowColor: RGBA
    public var shadowRadius: Double    // points

    public init(text: String = "Hello", font: TextFontStyle = .system, weight: TextWeightOption = .semibold,
                size: Double = 56, color: RGBA = RGBA(1, 1, 1), alignment: TextAlignmentOption = .center,
                italic: Bool = false, tracking: Double = 0, lineSpacing: Double = 0,
                shadowColor: RGBA = RGBA(0, 0, 0, 0.5), shadowRadius: Double = 0) {
        self.text = text
        self.font = font
        self.weight = weight
        self.size = size
        self.color = color
        self.alignment = alignment
        self.italic = italic
        self.tracking = tracking
        self.lineSpacing = lineSpacing
        self.shadowColor = shadowColor
        self.shadowRadius = shadowRadius
    }

    public static let referenceHeight = 720.0
}

// MARK: - Video

public struct VideoSpec: Codable, Hashable, Sendable {
    /// File name inside the background media store.
    public var assetID: String
    public var fit: ImageFit
    /// Playback speed (0.25...2).
    public var rate: Double
    public var saturation: Double   // 0...2
    public var brightness: Double   // -0.5...0.5
    public var contrast: Double     // 0.5...2

    public init(assetID: String, fit: ImageFit = .fill, rate: Double = 1, saturation: Double = 1,
                brightness: Double = 0, contrast: Double = 1) {
        self.assetID = assetID
        self.fit = fit
        self.rate = rate
        self.saturation = saturation
        self.brightness = brightness
        self.contrast = contrast
    }
}

// MARK: - Keyframes

/// Layer properties that can be keyframed.
public enum AnimatableProperty: String, Codable, CaseIterable, Identifiable, Sendable {
    case positionX, positionY, scale, rotation, opacity, blur, hue
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .positionX: return "Position X"
        case .positionY: return "Position Y"
        case .scale: return "Scale"
        case .rotation: return "Rotation"
        case .opacity: return "Opacity"
        case .blur: return "Blur"
        case .hue: return "Hue"
        }
    }
    public var range: ClosedRange<Double> {
        switch self {
        case .positionX, .positionY: return -1.5...1.5
        case .scale: return 0.05...6
        case .rotation: return -360...360
        case .opacity: return 0...1
        case .blur: return 0...60
        case .hue: return -180...180
        }
    }
}

public enum KeyframeEasing: String, Codable, CaseIterable, Identifiable, Sendable {
    case linear, easeIn, easeOut, easeInOut, hold
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .linear: return "Linear"
        case .easeIn: return "Ease In"
        case .easeOut: return "Ease Out"
        case .easeInOut: return "Ease In & Out"
        case .hold: return "Hold"
        }
    }

    /// Maps progress 0...1 to eased progress 0...1.
    public func apply(_ t: Double) -> Double {
        let x = min(max(t, 0), 1)
        switch self {
        case .linear: return x
        case .easeIn: return x * x * x
        case .easeOut: return 1 - pow(1 - x, 3)
        case .easeInOut: return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        case .hold: return x < 1 ? 0 : 1
        }
    }
}

public struct Keyframe: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Seconds from the start of the timeline.
    public var time: Double
    public var value: Double
    /// Easing towards the next keyframe.
    public var easing: KeyframeEasing
    public init(id: UUID = UUID(), time: Double, value: Double, easing: KeyframeEasing = .easeInOut) {
        self.id = id
        self.time = time
        self.value = value
        self.easing = easing
    }
}

public struct KeyframeTrack: Codable, Hashable, Identifiable, Sendable {
    public var property: AnimatableProperty
    public var keyframes: [Keyframe]
    public var id: String { property.rawValue }

    public init(property: AnimatableProperty, keyframes: [Keyframe] = []) {
        self.property = property
        self.keyframes = keyframes
    }

    public var sorted: [Keyframe] { keyframes.sorted { $0.time < $1.time } }

    /// The interpolated value at `time` (nil when the track is empty).
    public func value(at time: Double) -> Double? {
        let k = sorted
        guard let first = k.first, let last = k.last else { return nil }
        if time <= first.time { return first.value }
        if time >= last.time { return last.value }
        for i in 0..<(k.count - 1) where time >= k[i].time && time <= k[i + 1].time {
            let span = k[i + 1].time - k[i].time
            guard span > 1e-9 else { return k[i + 1].value }
            let p = k[i].easing.apply((time - k[i].time) / span)
            return k[i].value + (k[i + 1].value - k[i].value) * p
        }
        return last.value
    }

    /// Adds a keyframe at `time`, or updates the one already within `tolerance` seconds of it.
    @discardableResult
    public mutating func set(_ value: Double, at time: Double, tolerance: Double = 0.04) -> UUID {
        if let i = keyframes.firstIndex(where: { abs($0.time - time) <= tolerance }) {
            keyframes[i].value = value
            return keyframes[i].id
        }
        let easing = sorted.last(where: { $0.time < time })?.easing ?? .easeInOut
        let k = Keyframe(time: max(time, 0), value: value, easing: easing)
        keyframes.append(k)
        return k.id
    }

    public func keyframe(near time: Double, tolerance: Double = 0.04) -> Keyframe? {
        keyframes.first { abs($0.time - time) <= tolerance }
    }
}

public enum TimelineLoop: String, Codable, CaseIterable, Identifiable, Sendable {
    case loop, pingPong, once
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .loop: return "Loop"
        case .pingPong: return "Back and Forth"
        case .once: return "Play Once"
        }
    }
}

public struct BackgroundTimeline: Codable, Hashable, Sendable {
    /// Seconds (1...120).
    public var duration: Double
    public var loop: TimelineLoop
    public init(duration: Double = 8, loop: TimelineLoop = .loop) {
        self.duration = duration
        self.loop = loop
    }

    /// Maps an ever-increasing clock to a position on the timeline.
    public func localTime(_ clock: Double) -> Double {
        let d = max(duration, 0.1)
        let t = max(clock, 0)
        switch loop {
        case .loop: return t.truncatingRemainder(dividingBy: d)
        case .once: return min(t, d)
        case .pingPong:
            let p = t.truncatingRemainder(dividingBy: d * 2)
            return p <= d ? p : 2 * d - p
        }
    }
}

// MARK: - Pointer interaction

public enum PointerEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, parallax, follow, tilt, spotlight
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .none: return "None"
        case .parallax: return "Parallax"
        case .follow: return "Follow Pointer"
        case .tilt: return "Tilt"
        case .spotlight: return "Spotlight"
        }
    }
    public var summary: String {
        switch self {
        case .none: return "The layer ignores the pointer."
        case .parallax: return "Shifts against the pointer, for depth. Use different strengths on different layers."
        case .follow: return "Drifts towards the pointer."
        case .tilt: return "Tilts in 3D towards the pointer."
        case .spotlight: return "Only shows around the pointer."
        }
    }
}

public struct LayerInteraction: Codable, Hashable, Sendable {
    public var effect: PointerEffect
    /// −1...1 (negative reverses parallax and follow).
    public var strength: Double
    /// Spotlight radius as a fraction of the panel's larger side.
    public var radius: Double
    /// 0 = instant, 1 = very lazy.
    public var smoothing: Double
    public init(effect: PointerEffect = .none, strength: Double = 0.5, radius: Double = 0.3, smoothing: Double = 0.6) {
        self.effect = effect
        self.strength = strength
        self.radius = radius
        self.smoothing = smoothing
    }
}

// MARK: - Resolved state

/// Everything about a layer's appearance at one moment, after its base
/// values, keyframes, motion preset and pointer effect are combined.
public struct LayerState: Equatable, Sendable {
    public var x = 0.0
    public var y = 0.0
    public var scale = 1.0
    public var rotation = 0.0
    public var opacity = 1.0
    public var blur = 0.0
    public var hue = 0.0
    public var tiltX = 0.0       // degrees around the horizontal axis
    public var tiltY = 0.0       // degrees around the vertical axis
    /// Spotlight centre (0...1) and radius, when the layer is masked to the pointer.
    public var spotlight: Spotlight?
    public init() {}

    public struct Spotlight: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var radius: Double
    }
}

extension BackgroundLayer {
    public var isLocked: Bool { locked ?? false }
    public var hasKeyframes: Bool { (tracks ?? []).contains { !$0.keyframes.isEmpty } }
    public var isInteractive: Bool { (interaction?.effect ?? .none) != .none }

    /// Whether the layer has a position of its own (rather than filling the panel).
    public var isObject: Bool { kind == .shape || kind == .text }

    /// Position, scale and rotation, whichever kind of layer this is.
    public var frame: LayerPlacement {
        get {
            switch kind {
            case .image:
                let i = image ?? ImageSpec(assetID: "")
                return LayerPlacement(x: i.offsetX, y: i.offsetY, scale: i.scale, rotation: i.rotation)
            case .gradient:
                return LayerPlacement(x: gradient.centerX - 0.5, y: gradient.centerY - 0.5,
                                      scale: gradient.radius / 0.8, rotation: gradient.angle)
            default:
                return placement ?? LayerPlacement()
            }
        }
        set {
            switch kind {
            case .image:
                image?.offsetX = newValue.x
                image?.offsetY = newValue.y
                image?.scale = newValue.scale
                image?.rotation = newValue.rotation
            case .gradient:
                gradient.centerX = newValue.x + 0.5
                gradient.centerY = newValue.y + 0.5
                gradient.radius = newValue.scale * 0.8
                gradient.angle = newValue.rotation
            default:
                placement = newValue
            }
        }
    }

    /// The un-animated value of a property.
    public func baseValue(_ p: AnimatableProperty) -> Double {
        let f = frame
        switch p {
        case .positionX: return f.x
        case .positionY: return f.y
        case .scale: return f.scale
        case .rotation: return f.rotation
        case .opacity: return opacity
        case .blur: return blur
        case .hue: return 0
        }
    }

    public mutating func setBaseValue(_ p: AnimatableProperty, _ v: Double) {
        var f = frame
        switch p {
        case .positionX: f.x = v; frame = f
        case .positionY: f.y = v; frame = f
        case .scale: f.scale = v; frame = f
        case .rotation: f.rotation = v; frame = f
        case .opacity: opacity = v
        case .blur: blur = v
        case .hue: break
        }
    }

    public func track(_ p: AnimatableProperty) -> KeyframeTrack? {
        tracks?.first { $0.property == p && !$0.keyframes.isEmpty }
    }

    /// The value at a point on the timeline: from its keyframes when it has any, otherwise its base value.
    public func value(_ p: AnimatableProperty, at time: Double) -> Double {
        track(p)?.value(at: time) ?? baseValue(p)
    }

    /// Sets a property at a point on the timeline. When the property is keyframed this
    /// adds or updates the keyframe there; otherwise it changes the base value.
    public mutating func setValue(_ p: AnimatableProperty, _ v: Double, at time: Double) {
        let v = min(max(v, p.range.lowerBound), p.range.upperBound)
        if track(p) != nil { setKeyframe(p, v, at: time) } else { setBaseValue(p, v) }
    }

    /// Adds (or updates) a keyframe for `p` at `time`.
    @discardableResult
    public mutating func setKeyframe(_ p: AnimatableProperty, _ value: Double, at time: Double) -> UUID {
        var all = tracks ?? []
        if let i = all.firstIndex(where: { $0.property == p }) {
            let id = all[i].set(value, at: time)
            tracks = all
            return id
        }
        var t = KeyframeTrack(property: p)
        let id = t.set(value, at: time)
        all.append(t)
        all.sort { AnimatableProperty.allCases.firstIndex(of: $0.property)! < AnimatableProperty.allCases.firstIndex(of: $1.property)! }
        tracks = all
        return id
    }

    public mutating func removeKeyframe(_ id: UUID) {
        guard var all = tracks else { return }
        for i in all.indices { all[i].keyframes.removeAll { $0.id == id } }
        all.removeAll { $0.keyframes.isEmpty }
        tracks = all.isEmpty ? nil : all
    }

    public mutating func updateKeyframe(_ id: UUID, _ body: (inout Keyframe) -> Void) {
        guard var all = tracks else { return }
        for i in all.indices {
            if let k = all[i].keyframes.firstIndex(where: { $0.id == id }) { body(&all[i].keyframes[k]) }
        }
        tracks = all
    }

    /// Removes every keyframe of `p`, keeping the value it has at `time` as the base value.
    public mutating func clearTrack(_ p: AnimatableProperty, keepingValueAt time: Double) {
        let v = value(p, at: time)
        tracks?.removeAll { $0.property == p }
        if tracks?.isEmpty == true { tracks = nil }
        setBaseValue(p, v)
    }

    /// Combines base values, keyframes (at `timelineTime`), the motion preset (at `clock`)
    /// and the pointer effect. `pointer` is in 0...1 panel coordinates (y down); nil = centred.
    public func state(clock: Double, timelineTime: Double, pointer: (x: Double, y: Double)?, seed: Double = 0) -> LayerState {
        var s = LayerState()
        s.x = value(.positionX, at: timelineTime)
        s.y = value(.positionY, at: timelineTime)
        s.scale = value(.scale, at: timelineTime)
        s.rotation = value(.rotation, at: timelineTime)
        s.opacity = value(.opacity, at: timelineTime)
        s.blur = value(.blur, at: timelineTime)
        s.hue = value(.hue, at: timelineTime)

        if kind != .blobs {
            let m = LayerTransform.at(animation, time: clock, seed: seed)
            s.x += m.dx
            s.y += m.dy
            s.scale *= m.scale
            s.rotation += m.rotation
            s.opacity *= m.opacity
            s.hue += m.hue
        }

        if let ia = interaction, ia.effect != .none {
            let p = pointer ?? (x: 0.5, y: 0.5)
            let px = min(max(p.x, 0), 1) - 0.5, py = min(max(p.y, 0), 1) - 0.5
            let k = min(max(ia.strength, -1), 1)
            switch ia.effect {
            case .none: break
            case .parallax:
                s.x -= px * k * 0.12
                s.y -= py * k * 0.12
                if !isObject { s.scale *= 1 + abs(k) * 0.14 }   // overscan so edges never show
            case .follow:
                s.x += px * k
                s.y += py * k
            case .tilt:
                s.tiltY = px * k * 30
                s.tiltX = -py * k * 30
            case .spotlight:
                s.spotlight = LayerState.Spotlight(x: p.x, y: p.y, radius: min(max(ia.radius, 0.03), 1.5))
            }
        }
        s.opacity = min(max(s.opacity, 0), 1)
        s.blur = max(s.blur, 0)
        return s
    }
}

extension CustomBackground {
    /// Topmost-first search for the object layer under a point (0...1 panel
    /// coordinates), for selecting on the editor canvas. `aspect` = width / height.
    public func objectLayer(at point: (x: Double, y: Double), aspect: Double, time: Double) -> UUID? {
        for layer in layers.reversed() where layer.visible && !layer.isLocked {
            guard let half = layer.halfExtent(aspect: aspect) else { continue }
            let s = layer.state(clock: 0, timelineTime: time, pointer: nil)
            // Undo the layer's rotation around its centre, then test against its box.
            let cx = 0.5 + s.x, cy = 0.5 + s.y
            let dx = (point.x - cx) * aspect, dy = point.y - cy
            let r = -s.rotation * .pi / 180
            let lx = (dx * cos(r) - dy * sin(r)) / aspect, ly = dx * sin(r) + dy * cos(r)
            if abs(lx) <= half.w * s.scale && abs(ly) <= half.h * s.scale { return layer.id }
        }
        return nil
    }
}

extension BackgroundLayer {
    /// Half the size of an object layer at scale 1, as fractions of the panel width and height.
    public func halfExtent(aspect: Double) -> (w: Double, h: Double)? {
        let a = max(aspect, 0.01)
        switch kind {
        case .shape:
            let sp = shape ?? ShapeSpec()
            let minSide = min(a, 1)   // in units of panel height
            return (sp.width * minSide / a / 2, sp.height * minSide / 2)
        case .text:
            let t = text ?? TextSpec()
            let lines = max(t.text.split(separator: "\n", omittingEmptySubsequences: false).count, 1)
            let longest = t.text.split(separator: "\n", omittingEmptySubsequences: false).map(\.count).max() ?? 1
            let h = t.size / TextSpec.referenceHeight * 1.25 * Double(lines)
            let w = Double(max(longest, 1)) * t.size / TextSpec.referenceHeight * 0.56 / a
            return (w / 2, h / 2)
        default:
            return nil
        }
    }
}
