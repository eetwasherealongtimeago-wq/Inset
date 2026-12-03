import AppKit
import InsetCore
import MetalKit
import QuartzCore
import SwiftUI

/// Shared GPU state: one device, one compiled pipeline for every ambient view.
@MainActor
final class AmbientGPU {
    static let shared = AmbientGPU()
    let device: MTLDevice?
    let queue: MTLCommandQueue?
    let pipeline: MTLRenderPipelineState?
    private(set) var failure: String?

    private init() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            self.device = nil; queue = nil; pipeline = nil
            failure = "No Metal device"
            Log.info("Ambient: no Metal device; using the CPU renderer")
            return
        }
        self.device = device
        queue = device.makeCommandQueue()
        var pipe: MTLRenderPipelineState?
        do {
            let library = try device.makeLibrary(source: AmbientShader.source, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "ambient_vertex")
            desc.fragmentFunction = library.makeFunction(name: "ambient_fragment")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipe = try device.makeRenderPipelineState(descriptor: desc)
            Log.info("Ambient: Metal pipeline ready")
        } catch {
            failure = "\(error)"
            Log.info("Ambient: shader failed to compile: \(error)")
        }
        pipeline = pipe
    }

    var isAvailable: Bool { pipeline != nil && queue != nil }
}

/// What an ambient view should draw.
struct AmbientParameters: Equatable {
    var ambient: AmbientSettings
    var material: MaterialSettings
    var isDark: Bool
    /// Draw only the blobs (with alpha), for use as a layer in a custom background.
    var transparentBase = false

    func uniforms(width: Float, height: Float, time: Float) -> [Float] {
        typealias U = AmbientShader.U
        var u = [Float](repeating: 0, count: U.count)
        let a = ambient, m = material
        u[U.resolution] = width
        u[U.resolution + 1] = height
        u[U.time] = time
        let blobs = Array(a.blobs.prefix(AmbientSettings.maxBlobs))
        u[U.blobCount] = Float(blobs.count)
        u[U.base] = Float(m.baseColor.r); u[U.base + 1] = Float(m.baseColor.g); u[U.base + 2] = Float(m.baseColor.b); u[U.base + 3] = 1
        u[U.tint] = Float(m.glassTint.r); u[U.tint + 1] = Float(m.glassTint.g); u[U.tint + 2] = Float(m.glassTint.b)
        u[U.tint + 3] = Float(m.glassTint.a)
        u[U.glassOpacity] = Float(m.glassOpacity)
        u[U.matte] = Float(m.matte)
        u[U.blurSpan] = Float((a.blobBlur + m.blurRadius * 0.6) * 0.07)
        u[U.frost] = Float(m.frost)
        u[U.saturation] = Float(m.saturation)
        u[U.brightness] = Float(m.brightness)
        u[U.vibrancy] = Float(m.vibrancy)
        u[U.lighting] = Float(m.ambientLighting)
        u[U.grain] = Float(m.grain)
        u[U.reflection] = Float(m.reflection)
        u[U.alpha] = Float(1 - min(max(m.backgroundTransparency, 0), 1))
        u[U.gradientLighting] = Float(a.gradientLighting)
        let avg = AmbientRasterizer.averageColor(ambient: a, material: m)
        u[U.avg] = Float(avg.r); u[U.avg + 1] = Float(avg.g); u[U.avg + 2] = Float(avg.b)
        u[U.avg + 3] = isDark ? 1 : 0
        u[U.overallOpacity] = Float(a.overallOpacity)
        u[U.softness] = Float(a.softness)
        u[U.blend] = Float(a.blend.shaderIndex)
        u[U.curve] = Float(a.profile.curve.shaderIndex)
        u[U.irregularity] = Float(a.irregularity)
        u[U.deformation] = Float(a.animated ? a.deformationSpeed : 0)
        u[U.shape] = Float(a.shape.shaderIndex)
        u[U.intensity] = Float(a.animationIntensity)
        let stops = a.profile.normalizedStops
        u[U.stopCount] = Float(stops.count)
        u[U.fadeStart] = Float(a.profile.fadeStart)
        u[U.fadeEnd] = Float(a.profile.fadeEnd)
        u[U.enabled] = a.enabled ? 1 : 0
        u[U.liquid] = a.mergesLikeLiquid ? 1 : 0
        u[U.liquidSmoothness] = Float(a.liquidSmoothness)
        u[U.transparentBase] = transparentBase ? 1 : 0
        for (i, s) in stops.enumerated() {
            u[U.stops + i * 2] = Float(s.position)
            u[U.stops + i * 2 + 1] = Float(s.opacity)
        }
        for (i, blob) in blobs.enumerated() {
            let f = AmbientMotion.frame(for: blob, index: i, settings: a, time: Double(time))
            let b = U.blobs + i * U.blobStride
            u[b] = Float(f.x); u[b + 1] = Float(f.y); u[b + 2] = Float(f.radius); u[b + 3] = Float(blob.seed)
            u[b + 4] = Float(blob.color.r); u[b + 5] = Float(blob.color.g); u[b + 6] = Float(blob.color.b)
            u[b + 7] = Float(blob.opacity); u[b + 8] = Float(blob.irregularity)
        }
        return u
    }
}

/// Draws the layered background: base colour, organic blobs, lighting, matte
/// glass and grain, in a single full-screen pass. Pauses completely when
/// it isn't animating; redraws once when parameters change.
@MainActor
final class AmbientMetalView: MTKView, MTKViewDelegate {
    var parameters: AmbientParameters? {
        didSet { if parameters != oldValue { requestFrame() } }
    }
    /// Frames per second while animating; 0 = static.
    var framesPerSecond: Int = 0 {
        didSet { if framesPerSecond != oldValue { updatePacing() } }
    }
    /// Whether the view is on screen and allowed to animate at all.
    var isActive: Bool = true {
        didSet { if isActive != oldValue { updatePacing() } }
    }
    /// Drawable resolution relative to the view's backing resolution.
    var renderScale: CGFloat = 0.5 {
        didSet { if renderScale != oldValue { updateDrawableSize() } }
    }

    private var animationTime: Double
    private var lastTimestamp: CFTimeInterval?
    private var uniformBuffer: MTLBuffer?

    init() {
        // Start each launch somewhere different along the motion path.
        animationTime = Double.random(in: 0...600)
        super.init(frame: .zero, device: AmbientGPU.shared.device)
        delegate = self
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        framebufferOnly = true
        autoResizeDrawable = false
        layer?.isOpaque = false
        layer?.magnificationFilter = .linear
        isPaused = true
        enableSetNeedsDisplay = true
        if let device = AmbientGPU.shared.device {
            uniformBuffer = device.makeBuffer(length: AmbientShader.U.count * MemoryLayout<Float>.stride,
                                              options: .storageModeShared)
        }
    }

    required init(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var shouldAnimate: Bool {
        isActive && framesPerSecond > 0 && (parameters?.ambient.animated ?? false) && (parameters?.ambient.enabled ?? false)
    }

    private func updatePacing() {
        if shouldAnimate {
            preferredFramesPerSecond = framesPerSecond
            enableSetNeedsDisplay = false
            lastTimestamp = nil
            isPaused = false
        } else {
            isPaused = true
            enableSetNeedsDisplay = true
            lastTimestamp = nil
            if isActive { needsDisplay = true }
        }
    }

    func requestFrame() {
        if !shouldAnimate { needsDisplay = true }
        updatePacing()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let backing = window?.backingScaleFactor ?? 2
        let s = max(min(renderScale, 1), 0.2) * backing
        let size = CGSize(width: max(bounds.width * s, 1).rounded(), height: max(bounds.height * s, 1).rounded())
        if drawableSize != size {
            drawableSize = size
            if !shouldAnimate { needsDisplay = true }
        }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        render()
    }

    private func render() {
        let gpu = AmbientGPU.shared
        guard let parameters, let pipeline = gpu.pipeline, let queue = gpu.queue, let uniformBuffer,
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        let now = CACurrentMediaTime()
        if !isPaused, let last = lastTimestamp {
            animationTime += min(now - last, 0.1)
        }
        lastTimestamp = isPaused ? nil : now

        let u = parameters.uniforms(width: Float(drawableSize.width), height: Float(drawableSize.height),
                                    time: Float(animationTime))
        u.withUnsafeBytes { raw in
            uniformBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: raw.count)
        }
        pass.colorAttachments[0].loadAction = .clear
        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBuffer(uniformBuffer, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

/// CPU fallback: renders one still frame at low resolution.
@MainActor
final class AmbientStillView: NSView {
    var parameters: AmbientParameters? {
        didSet { if parameters != oldValue { scheduleRender() } }
    }
    private var pending = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
        layer?.magnificationFilter = .linear
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(newSize.width - frame.width) > 40 || abs(newSize.height - frame.height) > 40
        super.setFrameSize(newSize)
        if changed { scheduleRender() }
    }

    private func scheduleRender() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.renderNow()
        }
    }

    private func renderNow() {
        guard let p = parameters, bounds.width > 0, bounds.height > 0 else { return }
        let w = 180, h = max(Int(180 * bounds.height / bounds.width), 1)
        DispatchQueue.global(qos: .utility).async {
            let image = AmbientImage.make(width: w, height: h, parameters: p, time: 30)
            DispatchQueue.main.async { [weak self] in self?.layer?.contents = image }
        }
    }
}

enum AmbientImage {
    static func make(width: Int, height: Int, parameters p: AmbientParameters, time: Double) -> CGImage? {
        let out = AmbientRasterizer.render(width: width, height: height, ambient: p.ambient, material: p.material,
                                           time: time, isDark: p.isDark, transparentBase: p.transparentBase)
        let data = Data(out.pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: out.width, height: out.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: out.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// SwiftUI wrapper. Animation is driven by the `AmbientController` passed in.
struct AmbientBackground: NSViewRepresentable {
    var parameters: AmbientParameters
    var framesPerSecond: Int
    var isActive: Bool
    var renderScale: CGFloat

    func makeNSView(context: Context) -> NSView {
        if AmbientGPU.shared.isAvailable {
            return AmbientMetalView()
        }
        return AmbientStillView(frame: .zero)
    }

    func updateNSView(_ view: NSView, context: Context) {
        if let v = view as? AmbientMetalView {
            v.parameters = parameters
            v.renderScale = renderScale
            v.framesPerSecond = framesPerSecond
            v.isActive = isActive
        } else if let v = view as? AmbientStillView {
            v.parameters = isActive ? parameters : v.parameters
        }
    }
}

/// Small still preview of a theme, used for preset thumbnails.
struct AmbientThumbnail: View {
    var profile: ThemeProfile
    var time: Double = 40
    var pixelWidth = 96
    var pixelHeight = 60
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.medium)
            } else {
                profile.material.baseColor.color
            }
        }
        .task(id: profile) {
            let p = AmbientParameters(ambient: profile.ambient, material: profile.material, isDark: profile.isDark)
            let t = time
            let w = pixelWidth, h = pixelHeight
            let img = await Task.detached(priority: .utility) {
                AmbientImage.make(width: w, height: h, parameters: p, time: t)
            }.value
            image = img
        }
    }
}
