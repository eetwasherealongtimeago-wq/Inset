import Foundation

// MARK: - Radial opacity profile

/// One stop on a blob's radial opacity profile. `position` runs from the blob's
/// centre (0) to its outer edge (1).
public struct OpacityStop: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var position: Double
    public var opacity: Double

    public init(id: UUID = UUID(), position: Double, opacity: Double) {
        self.id = id
        self.position = position
        self.opacity = opacity
    }
}

public enum FalloffCurve: String, Codable, CaseIterable, Identifiable, Sendable {
    case linear, smooth, easeIn, easeOut
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .linear: return "Linear"
        case .smooth: return "Smooth"
        case .easeIn: return "Ease In"
        case .easeOut: return "Ease Out"
        }
    }

    /// Shapes the interpolation parameter between two stops.
    @inline(__always)
    public func apply(_ t: Double) -> Double {
        switch self {
        case .linear: return t
        case .smooth: return t * t * (3 - 2 * t)
        case .easeIn: return t * t
        case .easeOut: return 1 - (1 - t) * (1 - t)
        }
    }

    /// Index passed to the GPU shader.
    public var shaderIndex: Int32 {
        switch self {
        case .linear: return 0
        case .smooth: return 1
        case .easeIn: return 2
        case .easeOut: return 3
        }
    }
}

/// How opaque a blob is at each distance from its centre.
///
/// The default profile is deliberately *hollow*: the centre is mostly
/// transparent, opacity builds through the middle, peaks in the outer region
/// and then fades smoothly into the background between `fadeStart` and `fadeEnd`.
public struct BlobProfile: Codable, Hashable, Sendable {
    public static let maxStops = 8

    public var stops: [OpacityStop]
    /// Radius (0...1) where the final fade-out begins.
    public var fadeStart: Double
    /// Radius (0...1) where the blob is fully transparent.
    public var fadeEnd: Double
    public var curve: FalloffCurve

    public init(stops: [OpacityStop], fadeStart: Double = 0.78, fadeEnd: Double = 1.0, curve: FalloffCurve = .smooth) {
        self.stops = stops
        self.fadeStart = fadeStart
        self.fadeEnd = fadeEnd
        self.curve = curve
    }

    public static let hollow = BlobProfile(stops: [
        OpacityStop(position: 0.0, opacity: 0.16),
        OpacityStop(position: 0.42, opacity: 0.52),
        OpacityStop(position: 0.74, opacity: 0.9),
        OpacityStop(position: 1.0, opacity: 0.55),
    ], fadeStart: 0.7, fadeEnd: 1.0, curve: .smooth)

    /// The conventional "solid centre, transparent edge" glow (the reverse of `hollow`).
    public static let glow = BlobProfile(stops: [
        OpacityStop(position: 0.0, opacity: 0.9),
        OpacityStop(position: 0.45, opacity: 0.6),
        OpacityStop(position: 1.0, opacity: 0.0),
    ], fadeStart: 0.85, fadeEnd: 1.0, curve: .smooth)

    public static let ring = BlobProfile(stops: [
        OpacityStop(position: 0.0, opacity: 0.0),
        OpacityStop(position: 0.55, opacity: 0.1),
        OpacityStop(position: 0.8, opacity: 0.95),
        OpacityStop(position: 1.0, opacity: 0.4),
    ], fadeStart: 0.82, fadeEnd: 1.0, curve: .smooth)

    public static let even = BlobProfile(stops: [
        OpacityStop(position: 0.0, opacity: 0.6),
        OpacityStop(position: 1.0, opacity: 0.6),
    ], fadeStart: 0.55, fadeEnd: 1.0, curve: .smooth)

    /// Stops sorted by position and clamped into range (at most `maxStops`).
    public var normalizedStops: [OpacityStop] {
        var s = stops.map { OpacityStop(id: $0.id, position: min(max($0.position, 0), 1), opacity: min(max($0.opacity, 0), 1)) }
        s.sort { $0.position < $1.position }
        if s.count > BlobProfile.maxStops { s = Array(s.prefix(BlobProfile.maxStops)) }
        return s
    }

    /// Opacity at normalised radius `rho` (0 = centre, 1 = edge).
    public func opacity(at rho: Double) -> Double {
        BlobProfile.evaluate(stops: normalizedStops, rho: rho, fadeStart: fadeStart, fadeEnd: fadeEnd, curve: curve)
    }

    /// Evaluation shared with the CPU renderer. The GPU shader mirrors it exactly.
    public static func evaluate(stops: [OpacityStop], rho: Double, fadeStart: Double, fadeEnd: Double, curve: FalloffCurve) -> Double {
        guard !stops.isEmpty else { return 0 }
        let rho = max(rho, 0)
        if rho >= 1 || rho >= fadeEnd { return 0 }
        var value: Double
        if rho <= stops[0].position {
            value = stops[0].opacity
        } else if rho >= stops[stops.count - 1].position {
            value = stops[stops.count - 1].opacity
        } else {
            value = stops[stops.count - 1].opacity
            for i in 1..<stops.count where rho <= stops[i].position {
                let a = stops[i - 1], b = stops[i]
                let span = max(b.position - a.position, 1e-6)
                let t = curve.apply((rho - a.position) / span)
                value = a.opacity + (b.opacity - a.opacity) * t
                break
            }
        }
        let start = min(fadeStart, fadeEnd - 1e-3)
        if rho > start {
            let t = (rho - start) / max(fadeEnd - start, 1e-6)
            let s = t * t * (3 - 2 * t)
            value *= 1 - s
        }
        return value
    }

    // Convenience accessors used by the "simple" controls (centre, middle, outer, edge).
    public mutating func setSimple(center: Double, middle: Double, outer: Double, edge: Double) {
        stops = [
            OpacityStop(position: 0, opacity: center),
            OpacityStop(position: 0.42, opacity: middle),
            OpacityStop(position: 0.74, opacity: outer),
            OpacityStop(position: 1.0, opacity: edge),
        ]
    }

    public func simpleValue(near position: Double) -> Double {
        opacity(at: position)
    }

    /// Swaps the profile inside-out (centre ↔ edge).
    public func reversed() -> BlobProfile {
        var p = self
        p.stops = normalizedStops.map { OpacityStop(position: 1 - $0.position, opacity: $0.opacity) }
            .sorted { $0.position < $1.position }
        return p
    }
}

// MARK: - Blobs

public enum BlobShape: String, Codable, CaseIterable, Identifiable, Sendable {
    case organic, round, elongated
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var shaderIndex: Int32 {
        switch self { case .organic: return 0; case .round: return 1; case .elongated: return 2 }
    }
}

public enum BlobBlend: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal, screen, additive, multiply
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .normal: return "Normal"
        case .screen: return "Light"
        case .additive: return "Additive"
        case .multiply: return "Deepen"
        }
    }
    public var shaderIndex: Int32 {
        switch self { case .normal: return 0; case .screen: return 1; case .additive: return 2; case .multiply: return 3 }
    }
}

public enum MotionDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case drift, clockwise, counterclockwise, horizontal, vertical
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .drift: return "Drift"
        case .clockwise: return "Clockwise"
        case .counterclockwise: return "Counter-clockwise"
        case .horizontal: return "Horizontal"
        case .vertical: return "Vertical"
        }
    }
}

public struct Blob: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var color: RGBA
    /// Radius as a fraction of the larger canvas dimension.
    public var size: Double
    /// Home position (0...1 in each axis, origin top-left).
    public var x: Double
    public var y: Double
    public var opacity: Double
    /// Per-blob multiplier on the global shape irregularity.
    public var irregularity: Double
    /// Per-blob multiplier on the global movement speed.
    public var speed: Double
    /// Seeds phases so every blob moves and deforms differently.
    public var seed: Double

    public init(id: UUID = UUID(), color: RGBA, size: Double, x: Double, y: Double,
                opacity: Double = 1, irregularity: Double = 1, speed: Double = 1, seed: Double? = nil) {
        self.id = id
        self.color = color
        self.size = size
        self.x = x
        self.y = y
        self.opacity = opacity
        self.irregularity = irregularity
        self.speed = speed
        self.seed = seed ?? Double(abs(id.hashValue % 10_000)) / 10_000 * 97
    }
}

public struct AmbientSettings: Codable, Hashable, Sendable {
    public static let maxBlobs = 8

    public var enabled: Bool
    public var animated: Bool
    public var blobs: [Blob]
    public var shape: BlobShape
    public var irregularity: Double       // 0...1
    public var deformationSpeed: Double   // 0...3
    public var movementSpeed: Double      // 0...3
    public var movementRange: Double      // 0...0.5 (fraction of canvas)
    public var direction: MotionDirection
    public var overallOpacity: Double     // 0...1
    public var profile: BlobProfile
    public var blobBlur: Double           // 0...1
    public var softness: Double           // 0...1
    public var blend: BlobBlend
    public var animationIntensity: Double // 0...1 scales range + deformation together
    public var gradientLighting: Double   // 0...1
    /// Blobs that come near each other flow together like liquid (nil = default, on).
    public var liquid: Bool?
    /// How far apart blobs start to join, 0...1 (nil = default 0.5).
    public var liquidReach: Double?

    public var mergesLikeLiquid: Bool {
        get { liquid ?? true }
        set { liquid = newValue }
    }

    public var mergeReach: Double {
        get { liquidReach ?? 0.5 }
        set { liquidReach = min(max(newValue, 0), 1) }
    }

    /// Smoothing width of the liquid union (in blob radii). Larger = blobs reach for
    /// each other from further away and form wider bridges.
    public var liquidSmoothness: Double { 0.1 + mergeReach * 0.6 }

    public init(enabled: Bool = true, animated: Bool = true, blobs: [Blob], shape: BlobShape = .organic,
                irregularity: Double = 0.45, deformationSpeed: Double = 1, movementSpeed: Double = 1,
                movementRange: Double = 0.16, direction: MotionDirection = .drift, overallOpacity: Double = 0.85,
                profile: BlobProfile = .hollow, blobBlur: Double = 0.55, softness: Double = 0.6,
                blend: BlobBlend = .normal, animationIntensity: Double = 0.7, gradientLighting: Double = 0.35) {
        self.enabled = enabled
        self.animated = animated
        self.blobs = blobs
        self.shape = shape
        self.irregularity = irregularity
        self.deformationSpeed = deformationSpeed
        self.movementSpeed = movementSpeed
        self.movementRange = movementRange
        self.direction = direction
        self.overallOpacity = overallOpacity
        self.profile = profile
        self.blobBlur = blobBlur
        self.softness = softness
        self.blend = blend
        self.animationIntensity = animationIntensity
        self.gradientLighting = gradientLighting
    }

    /// New positions and sizes for every blob, keeping colours (and order).
    public func randomizedArrangement<G: RandomNumberGenerator>(using rng: inout G) -> AmbientSettings {
        var copy = self
        copy.blobs = blobs.map { b in
            var n = b
            n.x = Double.random(in: 0.05...0.95, using: &rng)
            n.y = Double.random(in: 0.05...0.95, using: &rng)
            n.size = Double.random(in: 0.28...0.62, using: &rng)
            n.seed = Double.random(in: 0...97, using: &rng)
            return n
        }
        return copy
    }

    public func randomizedArrangement() -> AmbientSettings {
        var g = SystemRandomNumberGenerator()
        return randomizedArrangement(using: &g)
    }
}

// MARK: - Motion and shape (shared by CPU renderer and GPU uniforms)

public struct BlobFrame: Sendable, Equatable {
    public var x: Double      // 0...1
    public var y: Double      // 0...1
    public var radius: Double // fraction of the larger dimension
}

public enum AmbientMotion {
    /// Where a blob is at `time` seconds. Movement is a sum of sines with
    /// incommensurate frequencies, so the path never visibly repeats.
    public static func frame(for blob: Blob, index: Int, settings: AmbientSettings, time: Double) -> BlobFrame {
        let intensity = settings.animationIntensity
        let range = settings.movementRange * intensity
        let s = settings.animated ? settings.movementSpeed * blob.speed : 0
        let t = time * s
        let p = blob.seed
        let i = Double(index)
        var dx = 0.0, dy = 0.0
        switch settings.direction {
        case .drift:
            dx = range * (0.62 * sin(t * (0.071 + 0.013 * i) + p) + 0.38 * sin(t * 0.0437 + p * 1.7))
            dy = range * (0.58 * sin(t * (0.059 + 0.011 * i) + p * 2.3) + 0.42 * cos(t * 0.0389 + p * 0.6))
        case .clockwise, .counterclockwise:
            let dir: Double = settings.direction == .clockwise ? 1 : -1
            let a = dir * t * (0.05 + 0.008 * i) + p
            dx = range * cos(a) + range * 0.18 * sin(t * 0.031 + p)
            dy = range * sin(a) + range * 0.18 * cos(t * 0.027 + p)
        case .horizontal:
            dx = range * 1.4 * sin(t * (0.055 + 0.009 * i) + p)
            dy = range * 0.25 * sin(t * 0.033 + p * 1.3)
        case .vertical:
            dx = range * 0.25 * sin(t * 0.033 + p * 1.3)
            dy = range * 1.4 * sin(t * (0.055 + 0.009 * i) + p)
        }
        // A gentle "breathing" of the radius keeps static-looking blobs alive.
        let breathe = 1 + 0.06 * intensity * sin(t * 0.083 + p * 0.9)
        return BlobFrame(x: blob.x + dx, y: blob.y + dy, radius: max(blob.size, 0.01) * breathe)
    }

    /// Multiplier on the blob's radius in direction `theta`; this is what makes
    /// blobs irregular and slowly deforming rather than circles.
    public static func shapeFactor(theta: Double, time: Double, seed: Double, irregularity: Double,
                                   deformationSpeed: Double, shape: BlobShape, intensity: Double) -> Double {
        let d = time * deformationSpeed * 0.22
        var irr = irregularity * (0.6 + 0.4 * intensity)
        if shape == .round { irr *= 0.18 }
        // A first harmonic makes shapes lopsided rather than symmetric petals.
        let wobble = 0.40 * sin(theta + seed * 1.3 + d * 0.41)
            + 0.35 * sin(2 * theta + seed + d * 0.7)
            + 0.18 * sin(3 * theta + seed * 1.9 - d * 0.53)
            + 0.07 * sin(5 * theta + seed * 0.7 + d * 0.31)
        var f = 1 + irr * 0.3 * wobble
        if shape == .elongated {
            // Stretch along a slowly rotating axis.
            let axis = seed + d * 0.15
            f *= 1 + 0.32 * cos(2 * (theta - axis))
        }
        return max(f, 0.2)
    }
}

// MARK: - Material

public struct MaterialSettings: Codable, Hashable, Sendable {
    public var baseColor: RGBA
    public var glassTint: RGBA
    public var glassOpacity: Double          // how much of the glass tint covers the ambient layer
    public var backgroundTransparency: Double // 0 = opaque panel
    public var matte: Double                 // flattens contrast toward the average colour
    public var blurRadius: Double            // diffusion of the ambient layer (0...1)
    public var frost: Double                 // milky scatter
    public var saturation: Double            // 0...2
    public var brightness: Double            // 0.5...1.5
    public var vibrancy: Double              // extra saturation on ambient colours only (0...1)
    public var ambientLighting: Double       // multiplier on blob opacity (0...1.5)
    public var grain: Double                 // surface noise (0...1)
    public var reflection: Double            // diagonal sheen (0...1)
    public var revealDesktop: Bool           // transparency shows the desktop instead of Inset's own background
    public var borderVisible: Bool
    public var borderWidth: Double
    public var borderOpacity: Double
    public var cornerRadius: Double
    public var shadowIntensity: Double
    public var shadowSoftness: Double

    public init(baseColor: RGBA, glassTint: RGBA, glassOpacity: Double = 0.22, backgroundTransparency: Double = 0,
                matte: Double = 0.35, blurRadius: Double = 0.5, frost: Double = 0.35, saturation: Double = 1,
                brightness: Double = 1, vibrancy: Double = 0.2, ambientLighting: Double = 1, grain: Double = 0.25,
                reflection: Double = 0.3, revealDesktop: Bool = false, borderVisible: Bool = true,
                borderWidth: Double = 1, borderOpacity: Double = 0.14, cornerRadius: Double = 16,
                shadowIntensity: Double = 0.45, shadowSoftness: Double = 0.6) {
        self.baseColor = baseColor
        self.glassTint = glassTint
        self.glassOpacity = glassOpacity
        self.backgroundTransparency = backgroundTransparency
        self.matte = matte
        self.blurRadius = blurRadius
        self.frost = frost
        self.saturation = saturation
        self.brightness = brightness
        self.vibrancy = vibrancy
        self.ambientLighting = ambientLighting
        self.grain = grain
        self.reflection = reflection
        self.revealDesktop = revealDesktop
        self.borderVisible = borderVisible
        self.borderWidth = borderWidth
        self.borderOpacity = borderOpacity
        self.cornerRadius = cornerRadius
        self.shadowIntensity = shadowIntensity
        self.shadowSoftness = shadowSoftness
    }
}

// MARK: - CPU reference renderer

/// Renders the ambient background on the CPU. Used for preset thumbnails, as a
/// fallback when Metal is unavailable, and by tests. The Metal shader in the
/// app implements the same function.
public enum AmbientRasterizer {
    public struct Output {
        public var width: Int
        public var height: Int
        /// Premultiplied RGBA8.
        public var pixels: [UInt8]
    }

    /// With `transparentBase`, only the blobs are drawn (premultiplied, with alpha) so the
    /// result can be layered over photos and gradients; material finishing is skipped.
    public static func render(width: Int, height: Int, ambient: AmbientSettings, material: MaterialSettings,
                              time: Double, isDark: Bool, transparentBase: Bool = false) -> Output {
        let w = max(width, 1), h = max(height, 1)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let scale = Double(max(w, h))
        let stops = ambient.profile.normalizedStops
        let frames = ambient.blobs.enumerated().map {
            AmbientMotion.frame(for: $0.element, index: $0.offset, settings: ambient, time: time)
        }
        let avg = averageColor(ambient: ambient, material: material)
        let blurSpan = (ambient.blobBlur + material.blurRadius * 0.6) * 0.07
        let frostColor: RGBA = isDark ? RGBA(0.62, 0.68, 0.78) : RGBA(1, 1, 1)
        let alpha = 1 - min(max(material.backgroundTransparency, 0), 1)

        for py in 0..<h {
            for px in 0..<w {
                let fx = (Double(px) + 0.5) / Double(w)
                let fy = (Double(py) + 0.5) / Double(h)
                var col = (material.baseColor.r, material.baseColor.g, material.baseColor.b)
                var pc = (0.0, 0.0, 0.0), pa = 0.0
                func over(_ c: (Double, Double, Double), _ a: Double) {
                    pc = (c.0 * a + pc.0 * (1 - a), c.1 * a + pc.1 * (1 - a), c.2 * a + pc.2 * (1 - a))
                    pa = a + pa * (1 - a)
                }
                if ambient.enabled {
                    for (i, blob) in ambient.blobs.enumerated() {
                        let f = frames[i]
                        let dx = (fx - f.x) * Double(w) / scale
                        let dy = (fy - f.y) * Double(h) / scale
                        let dist = sqrt(dx * dx + dy * dy)
                        let theta = atan2(dy, dx)
                        let shape = AmbientMotion.shapeFactor(theta: theta, time: time, seed: blob.seed,
                                                              irregularity: ambient.irregularity * blob.irregularity,
                                                              deformationSpeed: ambient.animated ? ambient.deformationSpeed : 0,
                                                              shape: ambient.shape, intensity: ambient.animationIntensity)
                        let rho = dist / (f.radius * shape)
                        var o = 0.0
                        let weights: [Double] = [1, 4, 6, 4, 1]
                        for k in 0..<5 {
                            o += weights[k] * BlobProfile.evaluate(stops: stops, rho: rho + Double(k - 2) * blurSpan,
                                                                   fadeStart: ambient.profile.fadeStart,
                                                                   fadeEnd: ambient.profile.fadeEnd, curve: ambient.profile.curve)
                        }
                        o /= 16
                        o = softened(o, ambient.softness)
                        let a = min(max(o * blob.opacity * ambient.overallOpacity * material.ambientLighting, 0), 1)
                        let c = vibrant(blob.color, material.vibrancy)
                        col = blend(col, c, a, ambient.blend)
                        over(c, a)
                    }
                    if ambient.mergesLikeLiquid,
                       let bridge = liquidBridge(fx: fx, fy: fy, w: w, h: h, scale: scale, frames: frames, ambient: ambient,
                                                 material: material, stops: stops, blurSpan: blurSpan, time: time) {
                        col = blend(col, bridge.color, bridge.alpha, ambient.blend)
                        over(bridge.color, bridge.alpha)
                    }
                    // Soft top-left light.
                    let lx = fx - 0.12, ly = fy + 0.05
                    let light = max(0, 1 - sqrt(lx * lx + ly * ly) * 1.15) * ambient.gradientLighting * 0.16
                    col = (col.0 + light, col.1 + light, col.2 + light)
                }
                let o = (py * w + px) * 4
                if transparentBase {
                    pixels[o] = UInt8(min(max(pc.0, 0), 1) * 255)
                    pixels[o + 1] = UInt8(min(max(pc.1, 0), 1) * 255)
                    pixels[o + 2] = UInt8(min(max(pc.2, 0), 1) * 255)
                    pixels[o + 3] = UInt8(min(max(pa, 0), 1) * 255)
                    continue
                }
                col = finish(col, fx: fx, fy: fy, px: px, py: py, material: material, avg: avg, frost: frostColor)
                pixels[o] = UInt8(min(max(col.0 * alpha, 0), 1) * 255)
                pixels[o + 1] = UInt8(min(max(col.1 * alpha, 0), 1) * 255)
                pixels[o + 2] = UInt8(min(max(col.2 * alpha, 0), 1) * 255)
                pixels[o + 3] = UInt8(alpha * 255)
            }
        }
        return Output(width: w, height: h, pixels: pixels)
    }

    /// Liquid bridges: the blobs' normalised radii are combined with a smooth
    /// minimum. Wherever that union reaches further than any single blob — the
    /// gap between two blobs drifting close — colour flows in and joins them,
    /// like droplets of water. Inside the blobs nothing changes, so their rings
    /// and hollow centres keep their look. Colours blend across the bridge.
    static func liquidBridge(fx: Double, fy: Double, w: Int, h: Int, scale: Double,
                             frames: [BlobFrame], ambient: AmbientSettings, material: MaterialSettings,
                             stops: [OpacityStop], blurSpan: Double, time: Double) -> (color: (Double, Double, Double), alpha: Double)? {
        guard ambient.blobs.count > 1 else { return nil }
        let p = ambient.profile
        var rhos: [Double] = []
        var own: [Double] = []
        for (i, blob) in ambient.blobs.enumerated() {
            let f = frames[i]
            let dx = (fx - f.x) * Double(w) / scale
            let dy = (fy - f.y) * Double(h) / scale
            let shape = AmbientMotion.shapeFactor(theta: atan2(dy, dx), time: time, seed: blob.seed,
                                                  irregularity: ambient.irregularity * blob.irregularity,
                                                  deformationSpeed: ambient.animated ? ambient.deformationSpeed : 0,
                                                  shape: ambient.shape, intensity: ambient.animationIntensity)
            let rho = sqrt(dx * dx + dy * dy) / (f.radius * shape)
            rhos.append(rho)
            own.append(BlobProfile.evaluate(stops: stops, rho: rho, fadeStart: p.fadeStart, fadeEnd: p.fadeEnd, curve: p.curve))
        }
        let (rho, weights) = smoothUnion(rhos, k: ambient.liquidSmoothness)
        guard rho - 2 * blurSpan < 1 else { return nil }
        // What the blobs already show here (blended smoothly, so no crease where they meet).
        var strongest = 0.0
        for i in own.indices { strongest += weights[i] * own[i] }
        // Only outside the blobs' bright regions (a tight smooth minimum, again crease-free).
        let nearest = smoothUnion(rhos, k: 0.08).rho
        let gateT = min(max((nearest - p.fadeStart * 0.85) / max(1 - p.fadeStart * 0.85, 1e-3), 0), 1)
        let gate = gateT * gateT * (3 - 2 * gateT)
        guard gate > 0 else { return nil }
        var o = 0.0
        let kernel: [Double] = [1, 4, 6, 4, 1]
        for k in 0..<5 {
            o += kernel[k] * BlobProfile.evaluate(stops: stops, rho: rho + Double(k - 2) * blurSpan,
                                                  fadeStart: p.fadeStart, fadeEnd: p.fadeEnd, curve: p.curve)
        }
        let extra = max(o / 16 - strongest, 0) * gate
        guard extra > 0 else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, op = 0.0
        for (i, blob) in ambient.blobs.enumerated() {
            r += weights[i] * blob.color.r; g += weights[i] * blob.color.g; b += weights[i] * blob.color.b
            op += weights[i] * blob.opacity
        }
        let a = min(max(softened(extra, ambient.softness) * op * ambient.overallOpacity * material.ambientLighting, 0), 1)
        return (vibrant(RGBA(r, g, b), material.vibrancy), a)
    }

    /// Smooth minimum (log-sum-exp) of normalised radii, with each blob's share.
    /// A lone blob is returned unchanged; two touching blobs (ρ = 1 each) give
    /// 1 − k·ln 2, i.e. a visible bridge.
    public static func smoothUnion(_ rhos: [Double], k: Double) -> (rho: Double, weights: [Double]) {
        guard let m = rhos.min() else { return (.infinity, []) }
        let kk = max(k, 1e-4)
        let e = rhos.map { exp(-($0 - m) / kk) }
        let sum = e.reduce(0, +)
        return (m - kk * log(sum), e.map { $0 / sum })
    }

    public static func averageColor(ambient: AmbientSettings, material: MaterialSettings) -> RGBA {
        guard ambient.enabled, !ambient.blobs.isEmpty else { return material.baseColor }
        var r = 0.0, g = 0.0, b = 0.0, wsum = 0.0
        for blob in ambient.blobs {
            let w = blob.size * blob.opacity
            r += blob.color.r * w; g += blob.color.g * w; b += blob.color.b * w; wsum += w
        }
        guard wsum > 0 else { return material.baseColor }
        let blobAvg = RGBA(r / wsum, g / wsum, b / wsum)
        return material.baseColor.mixed(with: blobAvg, 0.35 * ambient.overallOpacity)
    }

    @inline(__always)
    static func softened(_ o: Double, _ softness: Double) -> Double {
        // Higher softness lifts low values and compresses peaks.
        let gamma = 1.25 - softness * 0.6
        return pow(max(o, 0), gamma)
    }

    @inline(__always)
    static func vibrant(_ c: RGBA, _ v: Double) -> (Double, Double, Double) {
        let l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        let k = 1 + v * 0.6
        return (l + (c.r - l) * k, l + (c.g - l) * k, l + (c.b - l) * k)
    }

    @inline(__always)
    static func blend(_ dst: (Double, Double, Double), _ src: (Double, Double, Double), _ a: Double,
                      _ mode: BlobBlend) -> (Double, Double, Double) {
        func one(_ d: Double, _ s: Double) -> Double {
            switch mode {
            case .normal: return d + (s - d) * a
            case .screen: return 1 - (1 - d) * (1 - s * a)
            case .additive: return d + s * a * 0.8
            case .multiply: return d * (1 - a + s * a)
            }
        }
        return (one(dst.0, src.0), one(dst.1, src.1), one(dst.2, src.2))
    }

    @inline(__always)
    static func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h & 0xFFFF) / 65_535
    }

    static func finish(_ c: (Double, Double, Double), fx: Double, fy: Double, px: Int, py: Int,
                       material m: MaterialSettings, avg: RGBA, frost: RGBA) -> (Double, Double, Double) {
        var (r, g, b) = c
        // Matte: pull toward the average colour, lowering contrast like a diffusing sheet.
        let matte = m.matte * 0.55
        r += (avg.r - r) * matte; g += (avg.g - g) * matte; b += (avg.b - b) * matte
        // Frost: milky scatter.
        let fr = m.frost * 0.2
        r += (frost.r - r) * fr; g += (frost.g - g) * fr; b += (frost.b - b) * fr
        // Glass tint.
        let gt = m.glassOpacity * m.glassTint.a
        r += (m.glassTint.r - r) * gt; g += (m.glassTint.g - g) * gt; b += (m.glassTint.b - b) * gt
        // Saturation.
        let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
        r = l + (r - l) * m.saturation; g = l + (g - l) * m.saturation; b = l + (b - l) * m.saturation
        // Brightness.
        r *= m.brightness; g *= m.brightness; b *= m.brightness
        // Reflection: a broad diagonal sheen across the upper half.
        let d = fx * 0.6 - fy + 0.15
        let sheen = exp(-d * d * 18) * m.reflection * 0.05
        r += sheen; g += sheen; b += sheen
        // Grain.
        let n = (hash(px, py) - 0.5) * m.grain * 0.05
        r += n; g += n; b += n
        return (r, g, b)
    }
}
