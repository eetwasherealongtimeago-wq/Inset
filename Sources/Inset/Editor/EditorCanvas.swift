import AppKit
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

/// The live preview, at the panel's proportions. Click an object to select it,
/// drag to move the selected layer, drag the corner handle to resize and the
/// round handle to rotate. Pictures and videos can be dropped in.
struct EditorCanvas: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.tokens) private var t
    @State private var dropTargeted = false
    @State private var dragStart: (x: Double, y: Double)?
    @State private var pinchStart: Double?

    /// The panel's size in points (what 100% zoom means).
    private var panelSize: CGSize {
        if let p = AppModel.shared?.panel?.panel, p.frame.width > 100 { return p.frame.size }
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let cfg = SettingsStore.shared.config.panel
        return CGSize(width: min(cfg.width, screen.width), height: screen.height * cfg.heightFraction)
    }

    var body: some View {
        GeometryReader { geo in
            let size = canvasSize(in: geo.size)
            ScrollView([.horizontal, .vertical], showsIndicators: editor.zoom != nil) {
                ZStack {
                    stage(size)
                }
                .frame(width: max(size.width + 64, geo.size.width), height: max(size.height + 64, geo.size.height))
            }
            .background(checkerboard)
            .overlay(alignment: .bottom) { statusBar }
            .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in editor.addMedia(from: url) }
                    }
                }
                return true
            }
        }
    }

    private func canvasSize(in area: CGSize) -> CGSize {
        let panel = panelSize
        if let z = editor.zoom { return CGSize(width: panel.width * z, height: panel.height * z) }
        let k = min((area.width - 64) / max(panel.width, 1), (area.height - 64) / max(panel.height, 1))
        return CGSize(width: max(panel.width * k, 80), height: max(panel.height * k, 120))
    }

    @ViewBuilder
    private func stage(_ size: CGSize) -> some View {
        let bg = editor.background
        ZStack {
            BackgroundStackView(background: bg, material: editor.profile.material, isDark: editor.editingDark,
                                framesPerSecond: theme.tokens.reduceMotion ? 0 : 30, isActive: true, renderScale: 0.5,
                                editorTime: editor.time, playing: editor.isPlaying)
            if editor.showGuides { guides(size) }
            if let layer = editor.selectedLayer, layer.visible {
                SelectionOverlay(layer: layer, size: size)
            }
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(t.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.28), radius: 22, y: 8)
        .contentShape(Rectangle())
        .coordinateSpace(name: "canvas")
        .gesture(moveGesture(size))
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { m in
                    guard let id = editor.selection, let l = editor.selectedLayer, !l.isLocked else { return }
                    if pinchStart == nil { pinchStart = l.value(.scale, at: editor.time); editor.beginGesture() }
                    let v = (pinchStart ?? 1) * Double(m)
                    let time = editor.time
                    editor.updateLayer(id) { $0.setValue(.scale, v, at: time) }
                }
                .onEnded { _ in pinchStart = nil; editor.endGesture() }
        )
    }

    /// Click selects the object under the pointer; dragging moves the selected layer.
    private func moveGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
            .onChanged { v in
                if dragStart == nil {
                    let p = (x: Double(v.startLocation.x / size.width), y: Double(v.startLocation.y / size.height))
                    if let hit = editor.background.objectLayer(at: p, aspect: Double(size.width / size.height), time: editor.time) {
                        editor.selection = hit
                    }
                    guard let l = editor.selectedLayer, !l.isLocked, l.kind != .color, l.kind != .glass else { return }
                    dragStart = (l.value(.positionX, at: editor.time), l.value(.positionY, at: editor.time))
                    editor.beginGesture()
                }
                guard let start = dragStart, let id = editor.selection else { return }
                var dx = Double(v.translation.width / size.width)
                var dy = Double(v.translation.height / size.height)
                // Shift: move along one axis only.
                if NSEvent.modifierFlags.contains(.shift) { if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 } }
                var x = start.x + dx, y = start.y + dy
                // Snap to the centre lines.
                if abs(x) < 0.012 { x = 0 }
                if abs(y) < 0.012 { y = 0 }
                let time = editor.time
                editor.updateLayer(id) { l in
                    l.setValue(.positionX, x, at: time)
                    l.setValue(.positionY, y, at: time)
                }
            }
            .onEnded { _ in
                if dragStart != nil { editor.endGesture() }
                dragStart = nil
            }
    }

    @ViewBuilder
    private func guides(_ size: CGSize) -> some View {
        ZStack {
            // A hint of the panel's search field, for judging contrast.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(editor.editingDark ? 0.08 : 0.55))
                .overlay(Text("Search or enter URL").font(.system(size: max(size.width / 48, 8)))
                    .foregroundStyle(editor.profile.colors.textSecondary.color)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12))
                .frame(width: size.width * 0.6, height: max(size.height * 0.045, 18))
                .position(x: size.width / 2, y: size.height * 0.36)
            if dragStart != nil {
                Path { p in
                    p.move(to: CGPoint(x: size.width / 2, y: 0)); p.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                    p.move(to: CGPoint(x: 0, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                }
                .stroke(t.accent.opacity(0.45), style: StrokeStyle(lineWidth: 0.75, dash: [4, 4]))
            }
        }
        .allowsHitTesting(false)
    }

    private var checkerboard: some View {
        Image(decorative: Checkerboard.image(dark: editor.editingDark), scale: 1)
            .resizable(resizingMode: .tile)
    }

    @ViewBuilder private var statusBar: some View {
        if let m = editor.message {
            HStack(spacing: 8) {
                Text(m).font(t.small).foregroundStyle(t.text)
                Button { editor.message = nil } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(t.textSecondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(.regularMaterial))
            .padding(.bottom, 12)
        } else if !editor.isApplied {
            Text("Not in use — Settings → Background is set to the theme.").font(t.small).foregroundStyle(t.textSecondary)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(.regularMaterial))
                .padding(.bottom, 12)
        }
    }
}

/// Outline and handles for the selected layer.
private struct SelectionOverlay: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t
    let layer: BackgroundLayer
    let size: CGSize
    @State private var startScale: Double?
    @State private var startDistance: Double?
    @State private var startRotation: Double?
    @State private var startAngle: Double?

    var body: some View {
        let s = layer.state(clock: editor.time, timelineTime: editor.time, pointer: nil)
        let center = CGPoint(x: size.width * CGFloat(0.5 + s.x), y: size.height * CGFloat(0.5 + s.y))
        let box = boxSize(s)
        ZStack {
            if let box {
                ZStack {
                    Rectangle()
                        .strokeBorder(layer.isLocked ? t.textTertiary : t.accent, style: StrokeStyle(lineWidth: 1, dash: layer.isLocked ? [4, 3] : []))
                    if !layer.isLocked {
                        handle.position(x: box.width, y: box.height)
                            .gesture(scaleGesture(center: center))
                            .help("Drag to resize (hold Shift to keep steps)")
                        Rectangle().fill(t.accent).frame(width: 1, height: 18).position(x: box.width / 2, y: -9)
                        Circle().fill(Color.white).overlay(Circle().strokeBorder(t.accent, lineWidth: 1.5))
                            .frame(width: 11, height: 11)
                            .position(x: box.width / 2, y: -20)
                            .gesture(rotateGesture(center: center))
                            .help("Drag to rotate (hold Shift for 15° steps)")
                    }
                }
                .frame(width: box.width, height: box.height)
                .rotationEffect(.degrees(s.rotation))
                .position(center)
            } else if layer.kind == .gradient && layer.gradient.kind != .linear || layer.isInteractive || layer.kind == .blobs {
                // Full-bleed layers: show where their centre is.
                Image(systemName: "plus.circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(t.accent)
                    .shadow(color: .black.opacity(0.4), radius: 2)
                    .position(center)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 2).fill(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(t.accent, lineWidth: 1.5))
            .frame(width: 10, height: 10)
            .contentShape(Rectangle().inset(by: -6))
    }

    private func boxSize(_ s: LayerState) -> CGSize? {
        let aspect = Double(size.width / max(size.height, 1))
        if let half = layer.halfExtent(aspect: aspect) {
            return CGSize(width: max(size.width * CGFloat(half.w * 2 * s.scale), 6),
                          height: max(size.height * CGFloat(half.h * 2 * s.scale), 6))
        }
        if layer.kind == .image || layer.kind == .video {
            return CGSize(width: size.width * CGFloat(s.scale), height: size.height * CGFloat(s.scale))
        }
        return nil
    }

    private func scaleGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
            .onChanged { v in
                let d = Double(hypot(v.location.x - center.x, v.location.y - center.y))
                if startScale == nil {
                    startScale = layer.value(.scale, at: editor.time)
                    startDistance = max(Double(hypot(v.startLocation.x - center.x, v.startLocation.y - center.y)), 1)
                    editor.beginGesture()
                }
                var scale = (startScale ?? 1) * d / (startDistance ?? 1)
                if NSEvent.modifierFlags.contains(.shift) { scale = (scale * 10).rounded() / 10 }
                let time = editor.time
                editor.updateLayer(layer.id) { $0.setValue(.scale, max(scale, 0.05), at: time) }
            }
            .onEnded { _ in startScale = nil; startDistance = nil; editor.endGesture() }
    }

    private func rotateGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
            .onChanged { v in
                let a = Double(atan2(v.location.y - center.y, v.location.x - center.x)) * 180 / .pi
                if startRotation == nil {
                    startRotation = layer.value(.rotation, at: editor.time)
                    startAngle = Double(atan2(v.startLocation.y - center.y, v.startLocation.x - center.x)) * 180 / .pi
                    editor.beginGesture()
                }
                var r = (startRotation ?? 0) + a - (startAngle ?? 0)
                r = r.truncatingRemainder(dividingBy: 360)
                if r > 180 { r -= 360 } else if r < -180 { r += 360 }
                if NSEvent.modifierFlags.contains(.shift) { r = (r / 15).rounded() * 15 }
                let time = editor.time
                editor.updateLayer(layer.id) { $0.setValue(.rotation, r, at: time) }
            }
            .onEnded { _ in startRotation = nil; startAngle = nil; editor.endGesture() }
    }
}

/// A small checker tile drawn once per appearance (tiled behind the canvas).
@MainActor
enum Checkerboard {
    private static var cache: [Bool: CGImage] = [:]

    static func image(dark: Bool) -> CGImage {
        if let c = cache[dark] { return c }
        let n = 24, half = 12
        let a: UInt8 = dark ? 23 : 230, b: UInt8 = dark ? 28 : 222
        var bytes = [UInt8](repeating: 255, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let v = ((x < half) == (y < half)) ? a : b
                let i = (y * n + x) * 4
                bytes[i] = v; bytes[i + 1] = v; bytes[i + 2] = v
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let img = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        cache[dark] = img
        return img
    }
}
