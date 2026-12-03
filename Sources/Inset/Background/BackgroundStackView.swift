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
/// mode, opacity, blur, keyframes, motion preset and pointer effect.
/// Animation runs only while visible and only at the frame rate the
/// performance settings allow.
struct BackgroundStackView: View {
    var background: CustomBackground
    var material: MaterialSettings
    var isDark: Bool
    var framesPerSecond: Int
    var isActive: Bool
    var renderScale: CGFloat = 0.5
    var still = false
    /// Editor: show this moment of the timeline instead of the running clock.
    var editorTime: Double? = nil
    /// Editor: whether videos play.
    var playing = true
    @ObservedObject private var store = BackgroundImageStore.shared
    @State private var origin = Date()
    @State private var tracker = PointerTracker()

    private var ticking: Bool {
        guard !still, isActive, framesPerSecond > 0 else { return false }
        if editorTime != nil { return background.isInteractive }
        return background.needsClock
    }

    var body: some View {
        let fps = Double(max(framesPerSecond, 1))
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !ticking)) { ctx in
            let clock: Double = editorTime ?? (still ? 20 : ctx.date.timeIntervalSince(origin))
            let timelineTime = editorTime ?? (still ? 0 : background.timing.localTime(clock))
            GeometryReader { geo in
                ZStack {
                    material.baseColor.color
                    ForEach(background.layers) { layer in
                        if layer.visible {
                            let seed = Double(layer.id.uuidString.hashValueStable % 97)
                            let pointer = layer.isInteractive && !still
                                ? tracker.pointer(for: layer.id, smoothing: layer.interaction?.smoothing ?? 0.5) : nil
                            LayerView(layer: layer, size: geo.size,
                                      state: layer.state(clock: clock, timelineTime: timelineTime, pointer: pointer, seed: seed),
                                      material: material, isDark: isDark, framesPerSecond: framesPerSecond,
                                      isActive: isActive, renderScale: renderScale, still: still,
                                      playing: playing && isActive && !still)
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
        }
        .background(background.isInteractive && !still ? PointerProbe(tracker: tracker) : nil)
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

// MARK: - Pointer

/// Reads the pointer position relative to the background (no event
/// monitoring; it just asks where the mouse is on each frame) and eases it.
final class PointerTracker {
    weak var view: NSView?
    private var eased: [UUID: (x: Double, y: Double)] = [:]

    /// The pointer in 0...1 view coordinates (y down), or nil when it's outside.
    @MainActor func current() -> (x: Double, y: Double)? {
        guard let v = view, let w = v.window else { return nil }
        let local = v.convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let b = v.bounds
        guard b.width > 1, b.height > 1 else { return nil }
        let x = Double((local.x - b.minX) / b.width)
        let yUp = Double((local.y - b.minY) / b.height)
        let y = v.isFlipped ? yUp : 1 - yUp
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return (x, y)
    }

    @MainActor func pointer(for id: UUID, smoothing: Double) -> (x: Double, y: Double) {
        let target = current() ?? (x: 0.5, y: 0.5)
        let prev = eased[id] ?? target
        let k = 1 - min(max(smoothing, 0), 1) * 0.93
        let next = (x: prev.x + (target.x - prev.x) * k, y: prev.y + (target.y - prev.y) * k)
        eased[id] = next
        return next
    }
}

private struct PointerProbe: NSViewRepresentable {
    let tracker: PointerTracker
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        tracker.view = v
        return v
    }
    func updateNSView(_ view: NSView, context: Context) { tracker.view = view }
}

// MARK: - Layers

struct LayerView: View {
    let layer: BackgroundLayer
    let size: CGSize
    let state: LayerState
    let material: MaterialSettings
    let isDark: Bool
    let framesPerSecond: Int
    let isActive: Bool
    let renderScale: CGFloat
    let still: Bool
    let playing: Bool

    var body: some View {
        content
            .hueRotation(.degrees(state.hue))
            .blur(radius: layer.kind == .glass ? 0 : CGFloat(state.blur))
            .if(layer.interaction?.effect == .tilt) {
                $0.rotation3DEffect(.degrees(state.tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                    .rotation3DEffect(.degrees(state.tiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            }
            .if(state.spotlight != nil) { $0.mask { spotlightMask } }
            .opacity(state.opacity)
            .blendMode(layer.blend.swiftUI)
    }

    @ViewBuilder private var spotlightMask: some View {
        if let s = state.spotlight {
            let r = max(size.width, size.height) * CGFloat(s.radius)
            RadialGradient(colors: [.white, .white.opacity(0.85), .clear],
                           center: UnitPoint(x: s.x, y: s.y), startRadius: 0, endRadius: max(r, 1))
        } else {
            Rectangle()
        }
    }

    /// Full-bleed layers move as a whole: enlarged and shifted (never rotated, so edges stay covered).
    private func fullBleed<V: View>(_ v: V) -> some View {
        let s = CGFloat(max(state.scale, 0.05))
        return v.frame(width: size.width * s, height: size.height * s)
            .offset(x: CGFloat(state.x) * size.width, y: CGFloat(state.y) * size.height)
            .frame(width: size.width, height: size.height)
    }

    @ViewBuilder
    private var content: some View {
        switch layer.kind {
        case .color:
            Rectangle().fill(layer.color.color)
        case .gradient:
            GradientLayer(spec: layer.gradient, state: state, size: size)
        case .image:
            if let spec = layer.image {
                ImageLayer(spec: spec, state: state, size: size)
            }
        case .video:
            if let spec = layer.video {
                VideoLayer(spec: spec, state: state, size: size, playing: playing, still: still)
            }
        case .shape:
            ShapeLayerView(spec: layer.shape ?? ShapeSpec(), state: state, size: size)
        case .text:
            TextLayerView(spec: layer.text ?? TextSpec(), state: state, size: size)
        case .blobs:
            let blobs = layer.blobs ?? AmbientSettings(blobs: [])
            let params = AmbientParameters(ambient: blobs, material: material, isDark: isDark, transparentBase: true)
            if still {
                fullBleed(AmbientStillLayer(parameters: params))
            } else {
                fullBleed(AmbientBackground(parameters: params, framesPerSecond: framesPerSecond, isActive: isActive,
                                            renderScale: renderScale))
            }
        case .noise:
            fullBleed(Image(decorative: NoiseTexture.image, scale: 2)
                .resizable(resizingMode: .tile)
                .opacity(min(max(layer.grain, 0), 1)))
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
    let state: LayerState
    let size: CGSize

    var body: some View {
        let stops = spec.sortedStops.map { Gradient.Stop(color: $0.color.color, location: CGFloat($0.position)) }
        let gradient = Gradient(stops: stops.isEmpty ? [.init(color: .clear, location: 0)] : stops)
        let cx = 0.5 + state.x, cy = 0.5 + state.y
        let center = UnitPoint(x: cx, y: cy)
        switch spec.kind {
        case .linear:
            let p = GradientSpec.linearPoints(angle: state.rotation)
            let k = max(state.scale, 0.05)
            LinearGradient(gradient: gradient,
                           startPoint: UnitPoint(x: cx + (p.start.0 - 0.5) * k, y: cy + (p.start.1 - 0.5) * k),
                           endPoint: UnitPoint(x: cx + (p.end.0 - 0.5) * k, y: cy + (p.end.1 - 0.5) * k))
        case .radial:
            RadialGradient(gradient: gradient, center: center, startRadius: 0,
                           endRadius: max(size.width, size.height) * CGFloat(0.8 * max(state.scale, 0.01)))
        case .angular:
            AngularGradient(gradient: gradient, center: center, angle: .degrees(state.rotation))
        }
    }
}

private struct ImageLayer: View {
    let spec: ImageSpec
    let state: LayerState
    let size: CGSize
    @ObservedObject private var store = BackgroundImageStore.shared

    var body: some View {
        if let img = store.image(for: spec.assetID) {
            MediaFrame(image: img, fit: spec.fit, state: state, size: size,
                       flipH: spec.flipHorizontal, flipV: spec.flipVertical)
                .saturation(spec.saturation)
                .brightness(spec.brightness)
                .contrast(spec.contrast)
                .hueRotation(.degrees(spec.hueRotation))
                .colorMultiply(RGBA(1, 1, 1).mixed(with: spec.tint, spec.tintAmount).color)
        } else {
            Color.clear
        }
    }
}

/// A picture placed, scaled and rotated inside the panel.
private struct MediaFrame: View {
    let image: NSImage
    let fit: ImageFit
    let state: LayerState
    let size: CGSize
    var flipH = false
    var flipV = false

    var body: some View {
        let s = CGFloat(state.scale)
        fitted
            .scaleEffect(x: s * (flipH ? -1 : 1), y: s * (flipV ? -1 : 1))
            .rotationEffect(.degrees(state.rotation))
            .offset(x: CGFloat(state.x) * size.width, y: CGFloat(state.y) * size.height)
            .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private var fitted: some View {
        switch fit {
        case .fill:
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height)
        case .fit:
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(width: size.width, height: size.height)
        case .stretch:
            Image(nsImage: image).resizable().frame(width: size.width, height: size.height)
        case .tile:
            Image(nsImage: image).resizable(resizingMode: .tile).frame(width: size.width * 3, height: size.height * 3)
        case .original:
            Image(nsImage: image).frame(width: size.width, height: size.height)
        }
    }
}

private struct VideoLayer: View {
    let spec: VideoSpec
    let state: LayerState
    let size: CGSize
    let playing: Bool
    let still: Bool
    @ObservedObject private var store = BackgroundImageStore.shared

    var body: some View {
        if still {
            if let poster = store.poster(for: spec.assetID) {
                MediaFrame(image: poster, fit: spec.fit, state: state, size: size)
                    .saturation(spec.saturation).brightness(spec.brightness).contrast(spec.contrast)
            } else {
                Rectangle().fill(Color.black.opacity(0.4))
            }
        } else {
            let s = CGFloat(max(state.scale, 0.05))
            VideoPlayerSurface(url: store.url(for: spec.assetID), fit: spec.fit, rate: spec.rate, playing: playing,
                               rotation: state.rotation, saturation: spec.saturation, brightness: spec.brightness,
                               contrast: spec.contrast)
                .frame(width: size.width * s, height: size.height * s)
                .offset(x: CGFloat(state.x) * size.width, y: CGFloat(state.y) * size.height)
                .frame(width: size.width, height: size.height)
        }
    }
}

// MARK: - Shapes and text

struct InsetShape: Shape {
    var kind: ShapeKind
    var cornerRadius: Double
    var sides: Int
    var innerRadius: Double

    func path(in rect: CGRect) -> Path {
        switch kind {
        case .rectangle:
            let r = CGFloat(min(max(cornerRadius, 0), 0.5)) * min(rect.width, rect.height)
            return RoundedRectangle(cornerRadius: r, style: .continuous).path(in: rect)
        case .ellipse:
            return Ellipse().path(in: rect)
        case .polygon, .star:
            let pts = ShapeGeometry.points(kind, sides: sides, innerRadius: innerRadius)
            var p = Path()
            for (i, pt) in pts.enumerated() {
                let q = CGPoint(x: rect.midX + CGFloat(pt.0) * rect.width, y: rect.midY + CGFloat(pt.1) * rect.height)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            return p
        }
    }
}

struct ShapeLayerView: View {
    let spec: ShapeSpec
    let state: LayerState
    let size: CGSize

    var body: some View {
        let minSide = min(size.width, size.height)
        let shape = InsetShape(kind: spec.shape, cornerRadius: spec.cornerRadius, sides: spec.sides, innerRadius: spec.innerRadius)
        filled(shape)
            .overlay(spec.strokeWidth > 0 ? shape.stroke(spec.strokeColor.color, lineWidth: CGFloat(spec.strokeWidth)) : nil)
            .frame(width: max(CGFloat(spec.width) * minSide, 1), height: max(CGFloat(spec.height) * minSide, 1))
            .shadow(color: spec.glowRadius > 0 ? spec.glowColor.color : .clear, radius: CGFloat(spec.glowRadius))
            .scaleEffect(CGFloat(state.scale))
            .rotationEffect(.degrees(state.rotation))
            .position(x: size.width * CGFloat(0.5 + state.x), y: size.height * CGFloat(0.5 + state.y))
            .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private func filled(_ shape: InsetShape) -> some View {
        switch spec.fill {
        case .none:
            shape.fill(Color.clear)
        case .solid:
            shape.fill(spec.color.color)
        case .gradient:
            let g = spec.gradient
            let stops = g.sortedStops.map { Gradient.Stop(color: $0.color.color, location: CGFloat($0.position)) }
            let gradient = Gradient(stops: stops.isEmpty ? [.init(color: .clear, location: 0)] : stops)
            switch g.kind {
            case .linear:
                let p = GradientSpec.linearPoints(angle: g.angle)
                shape.fill(LinearGradient(gradient: gradient, startPoint: UnitPoint(x: p.start.0, y: p.start.1),
                                          endPoint: UnitPoint(x: p.end.0, y: p.end.1)))
            case .radial:
                GeometryReader { geo in
                    shape.fill(RadialGradient(gradient: gradient, center: UnitPoint(x: g.centerX, y: g.centerY), startRadius: 0,
                                              endRadius: max(geo.size.width, geo.size.height) * CGFloat(g.radius) * 0.7))
                }
            case .angular:
                shape.fill(AngularGradient(gradient: gradient, center: UnitPoint(x: g.centerX, y: g.centerY),
                                           angle: .degrees(g.angle)))
            }
        }
    }
}

struct TextLayerView: View {
    let spec: TextSpec
    let state: LayerState
    let size: CGSize

    var body: some View {
        let pointSize = max(CGFloat(spec.size) * size.height / CGFloat(TextSpec.referenceHeight), 1)
        Text(spec.text.isEmpty ? " " : spec.text)
            .font(.system(size: pointSize, weight: spec.weight.swiftUI, design: spec.font.swiftUI))
            .italic(spec.italic)
            .tracking(CGFloat(spec.tracking) * size.height / CGFloat(TextSpec.referenceHeight))
            .lineSpacing(CGFloat(spec.lineSpacing))
            .multilineTextAlignment(spec.alignment.swiftUI)
            .foregroundStyle(spec.color.color)
            .shadow(color: spec.shadowRadius > 0 ? spec.shadowColor.color : .clear, radius: CGFloat(spec.shadowRadius))
            .fixedSize()
            .scaleEffect(CGFloat(state.scale))
            .rotationEffect(.degrees(state.rotation))
            .position(x: size.width * CGFloat(0.5 + state.x), y: size.height * CGFloat(0.5 + state.y))
            .frame(width: size.width, height: size.height)
    }
}

extension TextWeightOption {
    var swiftUI: Font.Weight {
        switch self {
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }
}

extension TextFontStyle {
    var swiftUI: Font.Design {
        switch self {
        case .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }
}

extension TextAlignmentOption {
    var swiftUI: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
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
