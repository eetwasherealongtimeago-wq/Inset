import AppKit
import InsetCore
import SwiftUI

/// Picks the right backdrop for a theme: its custom layered background when it
/// has one, otherwise the classic animated blob background.
struct ThemeBackdrop: View {
    var profile: ThemeProfile
    var isDark: Bool
    var framesPerSecond: Int
    var isActive: Bool
    var renderScale: CGFloat
    /// Thumbnails: no GPU views, nothing animates.
    var still = false

    var body: some View {
        if let bg = profile.background {
            BackgroundStackView(background: bg, material: profile.material, isDark: isDark,
                                framesPerSecond: framesPerSecond, isActive: isActive, renderScale: renderScale, still: still)
        } else if still {
            AmbientThumbnail(profile: profile)
        } else {
            AmbientBackground(parameters: AmbientParameters(ambient: profile.ambient, material: profile.material, isDark: isDark),
                              framesPerSecond: framesPerSecond, isActive: isActive, renderScale: renderScale)
        }
    }
}

/// Renders a custom background: each layer bottom → top, with its own blend
/// mode, opacity, blur and animation. Animation runs only while visible and
/// only at the frame rate the performance settings allow.
struct BackgroundStackView: View {
    var background: CustomBackground
    var material: MaterialSettings
    var isDark: Bool
    var framesPerSecond: Int
    var isActive: Bool
    var renderScale: CGFloat = 0.5
    var still = false
    @ObservedObject private var store = BackgroundImageStore.shared

    private var animatesInSwiftUI: Bool {
        !still && isActive && framesPerSecond > 0 &&
            background.layers.contains { $0.visible && $0.kind != .blobs && $0.animation.motion != .none && $0.animation.speed > 0 }
    }

    var body: some View {
        let fps = Double(max(framesPerSecond, 1))
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !animatesInSwiftUI)) { ctx in
            let time = still ? 20 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
            GeometryReader { geo in
                ZStack {
                    material.baseColor.color
                    ForEach(background.layers) { layer in
                        if layer.visible {
                            LayerView(layer: layer, size: geo.size, time: time, material: material, isDark: isDark,
                                      framesPerSecond: framesPerSecond, isActive: isActive, renderScale: renderScale,
                                      still: still)
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
        }
        .allowsHitTesting(false)
    }
}

extension LayerBlend {
    var swiftUI: BlendMode {
        switch self {
        case .normal: return .normal
        case .multiply: return .multiply
        case .screen: return .screen
        case .overlay: return .overlay
        case .softLight: return .softLight
        case .add: return .plusLighter
        case .color: return .color
        case .luminosity: return .luminosity
        case .difference: return .difference
        }
    }
}

private struct LayerView: View {
    let layer: BackgroundLayer
    let size: CGSize
    let time: Double
    let material: MaterialSettings
    let isDark: Bool
    let framesPerSecond: Int
    let isActive: Bool
    let renderScale: CGFloat
    let still: Bool

    var body: some View {
        let seed = Double(layer.id.uuidString.hashValueStable % 97)
        let tr = LayerTransform.at(layer.animation, time: time, seed: seed)
        content(tr)
            .hueRotation(.degrees(tr.hue))
            .blur(radius: CGFloat(layer.blur))
            .opacity(min(max(layer.opacity * tr.opacity, 0), 1))
            .blendMode(layer.blend.swiftUI)
    }

    @ViewBuilder
    private func content(_ tr: LayerTransform) -> some View {
        switch layer.kind {
        case .color:
            Rectangle().fill(layer.color.color)
        case .gradient:
            GradientLayer(spec: layer.gradient, transform: tr, size: size)
        case .image:
            if let spec = layer.image {
                ImageLayer(spec: spec, transform: tr, size: size)
            }
        case .blobs:
            let blobs = layer.blobs ?? AmbientSettings(blobs: [])
            let params = AmbientParameters(ambient: blobs, material: material, isDark: isDark, transparentBase: true)
            if still {
                AmbientStillLayer(parameters: params)
            } else {
                AmbientBackground(parameters: params, framesPerSecond: framesPerSecond, isActive: isActive,
                                  renderScale: renderScale)
            }
        case .noise:
            Image(decorative: NoiseTexture.image, scale: 2)
                .resizable(resizingMode: .tile)
                .opacity(min(max(layer.grain, 0), 1))
        case .glass:
            ZStack {
                Rectangle().fill(layer.glassStrength > 0.55 ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.ultraThinMaterial))
                Rectangle().fill(layer.glassTint.color.opacity(0.15 + 0.35 * layer.glassStrength))
            }
        }
    }
}

private struct GradientLayer: View {
    let spec: GradientSpec
    let transform: LayerTransform
    let size: CGSize

    var body: some View {
        let stops = spec.sortedStops.map { Gradient.Stop(color: $0.color.color, location: CGFloat($0.position)) }
        let gradient = Gradient(stops: stops.isEmpty ? [.init(color: .clear, location: 0)] : stops)
        let cx = spec.centerX + transform.dx, cy = spec.centerY + transform.dy
        let center = UnitPoint(x: cx, y: cy)
        Group {
            switch spec.kind {
            case .linear:
                let p = GradientSpec.linearPoints(angle: spec.angle + transform.rotation)
                LinearGradient(gradient: gradient, startPoint: UnitPoint(x: p.start.0, y: p.start.1),
                               endPoint: UnitPoint(x: p.end.0, y: p.end.1))
            case .radial:
                RadialGradient(gradient: gradient, center: center, startRadius: 0,
                               endRadius: max(size.width, size.height) * CGFloat(spec.radius * transform.scale))
            case .angular:
                AngularGradient(gradient: gradient, center: center, angle: .degrees(spec.angle + transform.rotation))
            }
        }
        .scaleEffect(spec.kind == .linear ? CGFloat(transform.scale) : 1)
    }
}

private struct ImageLayer: View {
    let spec: ImageSpec
    let transform: LayerTransform
    let size: CGSize
    @ObservedObject private var store = BackgroundImageStore.shared

    var body: some View {
        if let img = store.image(for: spec.assetID) {
            let s = CGFloat(spec.scale * transform.scale)
            fitted(img)
                .scaleEffect(x: s * (spec.flipHorizontal ? -1 : 1), y: s * (spec.flipVertical ? -1 : 1))
                .rotationEffect(.degrees(spec.rotation + transform.rotation))
                .offset(x: CGFloat(spec.offsetX + transform.dx) * size.width,
                        y: CGFloat(spec.offsetY + transform.dy) * size.height)
                .saturation(spec.saturation)
                .brightness(spec.brightness)
                .contrast(spec.contrast)
                .hueRotation(.degrees(spec.hueRotation))
                .colorMultiply(RGBA(1, 1, 1).mixed(with: spec.tint, spec.tintAmount).color)
                .frame(width: size.width, height: size.height)
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func fitted(_ img: NSImage) -> some View {
        switch spec.fit {
        case .fill:
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height)
        case .fit:
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: size.width, height: size.height)
        case .stretch:
            Image(nsImage: img).resizable().frame(width: size.width, height: size.height)
        case .tile:
            Image(nsImage: img).resizable(resizingMode: .tile).frame(width: size.width * 3, height: size.height * 3)
        case .original:
            Image(nsImage: img).frame(width: size.width, height: size.height)
        }
    }
}

/// A CPU-rendered still of a blob layer (for thumbnails).
private struct AmbientStillLayer: NSViewRepresentable {
    let parameters: AmbientParameters
    func makeNSView(context: Context) -> NSView { AmbientStillView(frame: .zero) }
    func updateNSView(_ view: NSView, context: Context) { (view as? AmbientStillView)?.parameters = parameters }
}

/// A small grain texture generated once.
enum NoiseTexture {
    static let image: CGImage = {
        let n = 160
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        var state: UInt32 = 0x9E37_79B9
        for i in 0..<(n * n) {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            let v = UInt8(truncatingIfNeeded: state & 0xFF)
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = 255
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()
}
