import AppKit
import InsetCore
import SwiftUI

/// Properties of the selected layer. Values marked with a diamond can be
/// keyframed: click the diamond to key the value at the playhead. Once a
/// property has keyframes, changing it updates (or adds) the key at the playhead.
struct EditorInspector: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let layer = editor.selectedLayer {
                    LayerInspectorContent(id: layer.id)
                } else {
                    Text("Select a layer to edit it.").font(t.small).foregroundStyle(t.textTertiary)
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(12)
        }
    }
}

private struct LayerInspectorContent: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t
    let id: UUID

    private var layer: Binding<BackgroundLayer> { editor.layerBinding(id) }
    private var l: BackgroundLayer { layer.wrappedValue }

    var body: some View {
        InspectorSection(title: l.kind.title, symbol: l.kind.symbol) {
            InspectorText(label: "Name", text: layer.name)
            KeyedSlider(property: .opacity, id: id, label: "Opacity", format: pct)
            InspectorPicker(label: "Blend", selection: layer.blend, options: LayerBlend.allCases, title: \.title)
            if l.kind != .glass {
                KeyedSlider(property: .blur, id: id, label: "Blur", range: 0...60, format: pts)
            }
            KeyedSlider(property: .hue, id: id, label: "Hue Shift", format: { "\(Int($0))°" })
        }

        if l.kind != .color && l.kind != .glass {
            InspectorSection(title: "Transform", symbol: "arrow.up.and.down.and.arrow.left.and.right",
                             trailing: AnyView(Button("Key All") { editor.keyAllTransform(layer: id) }
                                .buttonStyle(.borderless).controlSize(.small).help("Keyframe position, scale, rotation and opacity at the playhead"))) {
                KeyedSlider(property: .positionX, id: id, label: "X", format: signed)
                KeyedSlider(property: .positionY, id: id, label: "Y", format: signed)
                KeyedSlider(property: .scale, id: id, label: "Scale", range: 0.05...4, format: times)
                KeyedSlider(property: .rotation, id: id, label: "Rotation", range: -180...180, format: { "\(Int($0))°" })
                HStack {
                    Spacer()
                    Button("Reset") {
                        let time = editor.time
                        editor.updateLayer(id) { l in
                            l.setValue(.positionX, 0, at: time)
                            l.setValue(.positionY, 0, at: time)
                            l.setValue(.scale, l.kind == .gradient ? 1 : 1, at: time)
                            l.setValue(.rotation, l.kind == .gradient ? 135 : 0, at: time)
                        }
                    }
                    .controlSize(.small)
                }
            }
        }

        content

        if l.kind != .blobs {
            InspectorSection(title: "Motion", symbol: "wind") {
                InspectorPicker(label: "Preset", selection: Binding(get: { l.animation.motion }, set: { v in editor.updateLayer(id) { $0.animation.motion = v } }),
                                options: LayerMotion.allCases, title: \.title)
                if l.animation.motion != .none {
                    InspectorSlider(label: "Speed", value: Binding(get: { l.animation.speed }, set: { v in editor.updateLayer(id) { $0.animation.speed = v } }),
                                    range: 0.1...3, format: times)
                    InspectorSlider(label: "Amount", value: Binding(get: { l.animation.amount }, set: { v in editor.updateLayer(id) { $0.animation.amount = v } }))
                }
                InspectorNote("Presets loop on their own and add to keyframed values.")
            }
        }

        InspectorSection(title: "Interaction", symbol: "cursorarrow.motionlines") {
            let ia = Binding(get: { l.interaction ?? LayerInteraction() }, set: { v in editor.updateLayer(id) { $0.interaction = v.effect == .none ? nil : v } })
            InspectorPicker(label: "Pointer", selection: ia.effect, options: PointerEffect.allCases, title: \.title)
            if ia.wrappedValue.effect != .none {
                if ia.wrappedValue.effect == .spotlight {
                    InspectorSlider(label: "Radius", value: ia.radius, range: 0.05...1)
                } else {
                    InspectorSlider(label: "Strength", value: ia.strength, range: -1...1, format: signed)
                }
                InspectorSlider(label: "Smoothing", value: ia.smoothing)
            }
            InspectorNote(ia.wrappedValue.effect.summary)
        }

        if let m = editor.message {
            Text(m).font(t.caption).foregroundStyle(t.textTertiary)
        }
    }

    // MARK: Kind-specific

    @ViewBuilder private var content: some View {
        switch l.kind {
        case .color:
            InspectorSection(title: "Fill", symbol: "paintbucket") {
                InspectorColor(label: "Color", color: layer.color, opacity: true)
            }
        case .gradient:
            InspectorSection(title: "Gradient", symbol: "circle.lefthalf.filled") {
                GradientControls(spec: layer.gradient)
            }
        case .image:
            imageSection
        case .video:
            videoSection
        case .shape:
            shapeSection
        case .text:
            textSection
        case .blobs:
            InspectorSection(title: "Blobs", symbol: "aqi.medium") {
                BlobControls(blobs: Binding(get: { l.blobs ?? AmbientSettings(blobs: []) }, set: { v in editor.updateLayer(id) { $0.blobs = v } }))
            }
        case .noise:
            InspectorSection(title: "Grain", symbol: "circle.dotted") {
                InspectorSlider(label: "Amount", value: layer.grain)
            }
        case .glass:
            InspectorSection(title: "Frost", symbol: "square.on.square") {
                InspectorSlider(label: "Frost", value: layer.glassStrength)
                InspectorColor(label: "Tint", color: layer.glassTint)
            }
        }
    }

    private var image: Binding<ImageSpec> {
        Binding(get: { l.image ?? ImageSpec(assetID: "") }, set: { v in editor.updateLayer(id) { $0.image = v } })
    }

    @ViewBuilder private var imageSection: some View {
        InspectorSection(title: "Picture", symbol: "photo",
                         trailing: AnyView(Button("Replace…") { editor.chooseMedia(video: false, replacing: id) }
                            .buttonStyle(.borderless).controlSize(.small))) {
            InspectorPicker(label: "Fit", selection: image.fit, options: ImageFit.allCases, title: \.title)
            InspectorRow(label: "Flip") {
                Toggle("Horizontal", isOn: image.flipHorizontal)
                Toggle("Vertical", isOn: image.flipVertical)
            }
            InspectorSlider(label: "Saturation", value: image.saturation, range: 0...2)
            InspectorSlider(label: "Brightness", value: image.brightness, range: -0.5...0.5, format: signed)
            InspectorSlider(label: "Contrast", value: image.contrast, range: 0.5...2, format: times)
            InspectorSlider(label: "Hue", value: image.hueRotation, range: -180...180, format: { "\(Int($0))°" })
            InspectorColor(label: "Tint", color: image.tint)
            InspectorSlider(label: "Tint Amount", value: image.tintAmount)
        }
    }

    private var video: Binding<VideoSpec> {
        Binding(get: { l.video ?? VideoSpec(assetID: "") }, set: { v in editor.updateLayer(id) { $0.video = v } })
    }

    @ViewBuilder private var videoSection: some View {
        InspectorSection(title: "Video", symbol: "film",
                         trailing: AnyView(Button("Replace…") { editor.chooseMedia(video: true, replacing: id) }
                            .buttonStyle(.borderless).controlSize(.small))) {
            InspectorPicker(label: "Fit", selection: video.fit, options: [ImageFit.fill, .fit, .stretch], title: \.title)
            InspectorSlider(label: "Speed", value: video.rate, range: 0.25...2, format: times)
            InspectorSlider(label: "Saturation", value: video.saturation, range: 0...2)
            InspectorSlider(label: "Brightness", value: video.brightness, range: -0.5...0.5, format: signed)
            InspectorSlider(label: "Contrast", value: video.contrast, range: 0.5...2, format: times)
            InspectorNote("Videos play muted and loop. They pause whenever the panel is hidden.")
        }
    }

    private var shape: Binding<ShapeSpec> {
        Binding(get: { l.shape ?? ShapeSpec() }, set: { v in editor.updateLayer(id) { $0.shape = v } })
    }

    @ViewBuilder private var shapeSection: some View {
        InspectorSection(title: "Shape", symbol: "square.on.circle") {
            InspectorRow(label: "Type") {
                Picker("", selection: shape.shape) {
                    ForEach(ShapeKind.allCases) { k in Image(systemName: k.symbol).help(k.title).tag(k) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            InspectorSlider(label: "Width", value: shape.width, range: 0.02...2, format: pct)
            InspectorSlider(label: "Height", value: shape.height, range: 0.02...2, format: pct)
            switch shape.wrappedValue.shape {
            case .rectangle:
                InspectorSlider(label: "Corners", value: shape.cornerRadius, range: 0...0.5, format: pct)
            case .polygon:
                InspectorSlider(label: "Sides", value: Binding(get: { Double(shape.wrappedValue.sides) }, set: { shape.wrappedValue.sides = Int($0.rounded()) }),
                                range: 3...12, step: 1, format: { "\(Int($0))" })
            case .star:
                InspectorSlider(label: "Points", value: Binding(get: { Double(shape.wrappedValue.sides) }, set: { shape.wrappedValue.sides = Int($0.rounded()) }),
                                range: 3...12, step: 1, format: { "\(Int($0))" })
                InspectorSlider(label: "Inner Size", value: shape.innerRadius, range: 0.1...0.95, format: pct)
            case .ellipse:
                EmptyView()
            }
        }
        InspectorSection(title: "Fill & Outline", symbol: "paintpalette") {
            InspectorPicker(label: "Fill", selection: shape.fill, options: ShapeFill.allCases, title: \.title)
            if shape.wrappedValue.fill == .solid {
                InspectorColor(label: "Color", color: shape.color, opacity: true)
            } else if shape.wrappedValue.fill == .gradient {
                GradientControls(spec: shape.gradient, showCenter: true)
            }
            InspectorSlider(label: "Outline", value: shape.strokeWidth, range: 0...30, format: pts)
            if shape.wrappedValue.strokeWidth > 0 {
                InspectorColor(label: "Outline Color", color: shape.strokeColor, opacity: true)
            }
            InspectorSlider(label: "Glow", value: shape.glowRadius, range: 0...80, format: pts)
            if shape.wrappedValue.glowRadius > 0 {
                InspectorColor(label: "Glow Color", color: shape.glowColor, opacity: true)
            }
        }
    }

    private var text: Binding<TextSpec> {
        Binding(get: { l.text ?? TextSpec() }, set: { v in editor.updateLayer(id) { $0.text = v } })
    }

    @ViewBuilder private var textSection: some View {
        InspectorSection(title: "Text", symbol: "textformat") {
            TextEditor(text: text.text)
                .font(.system(size: 12.5))
                .frame(height: 56)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(t.fillSubtle))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(t.hairline, lineWidth: 0.5))
            InspectorPicker(label: "Font", selection: text.font, options: TextFontStyle.allCases, title: \.title)
            InspectorPicker(label: "Weight", selection: text.weight, options: TextWeightOption.allCases, title: \.title)
            InspectorSlider(label: "Size", value: text.size, range: 8...240, format: pts)
            InspectorColor(label: "Color", color: text.color, opacity: true)
            InspectorRow(label: "Align") {
                Picker("", selection: text.alignment) {
                    ForEach(TextAlignmentOption.allCases) { a in Image(systemName: a.symbol).help(a.title).tag(a) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Toggle(isOn: text.italic) { Image(systemName: "italic") }.toggleStyle(.button).help("Italic")
            }
            InspectorSlider(label: "Letter Spacing", value: text.tracking, range: -10...40, format: pts)
            InspectorSlider(label: "Line Spacing", value: text.lineSpacing, range: -10...60, format: pts)
            InspectorSlider(label: "Shadow", value: text.shadowRadius, range: 0...40, format: pts)
            if text.wrappedValue.shadowRadius > 0 {
                InspectorColor(label: "Shadow Color", color: text.shadowColor, opacity: true)
            }
        }
    }
}

func signed(_ v: Double) -> String { String(format: "%+.2f", v) }

// MARK: - Shared editors

struct GradientControls: View {
    @Binding var spec: GradientSpec
    var showCenter = false

    var body: some View {
        InspectorPicker(label: "Type", selection: $spec.kind, options: GradientKind.allCases, title: \.title)
        if spec.kind != .radial || showCenter {
            if spec.kind != .radial {
                InspectorSlider(label: "Angle", value: $spec.angle, range: 0...360, format: { "\(Int($0))°" })
            }
        }
        if showCenter && spec.kind != .linear {
            InspectorSlider(label: "Center X", value: $spec.centerX, range: 0...1, format: pct)
            InspectorSlider(label: "Center Y", value: $spec.centerY, range: 0...1, format: pct)
            if spec.kind == .radial {
                InspectorSlider(label: "Size", value: $spec.radius, range: 0.1...2, format: times)
            }
        }
        ForEach($spec.stops) { $stop in
            InspectorRow(label: "Stop") {
                ColorPicker("", selection: Binding(get: { stop.color.color }, set: { stop.color = NSColor($0).rgba }),
                            supportsOpacity: true).labelsHidden()
                Slider(value: $stop.position, in: 0...1).controlSize(.mini)
                Button {
                    spec.stops.removeAll { $0.id == stop.id }
                } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .disabled(spec.stops.count <= 2)
            }
        }
        HStack {
            Spacer()
            Button("Add Stop") {
                let s = spec.sortedStops
                let mid = s.count >= 2 ? (s[0].position + s[1].position) / 2 : 0.5
                spec.stops.append(GradientStop(position: mid, color: s.first?.color ?? RGBA(1, 1, 1)))
            }
            .controlSize(.small)
            .disabled(spec.stops.count >= 8)
        }
    }
}

struct BlobControls: View {
    @Binding var blobs: AmbientSettings

    var body: some View {
        InspectorRow(label: "Colors") {
            ForEach($blobs.blobs) { $b in
                ColorPicker("", selection: Binding(get: { b.color.color }, set: { b.color = NSColor($0).rgba }),
                            supportsOpacity: false).labelsHidden()
            }
            Button { addBlob() } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless).disabled(blobs.blobs.count >= AmbientSettings.maxBlobs)
            Button { if !blobs.blobs.isEmpty { blobs.blobs.removeLast() } } label: { Image(systemName: "minus") }
                .buttonStyle(.borderless)
        }
        InspectorSlider(label: "Blob Size", value: Binding(
            get: { blobs.blobs.map(\.size).max() ?? 0.4 },
            set: { new in
                let old = max(blobs.blobs.map(\.size).max() ?? 0.4, 0.01)
                for i in blobs.blobs.indices { blobs.blobs[i].size *= new / old }
            }), range: 0.08...0.9, format: pct)
        InspectorSlider(label: "Opacity", value: $blobs.overallOpacity)
        InspectorToggle(label: "Motion", isOn: $blobs.animated)
        InspectorSlider(label: "Speed", value: $blobs.movementSpeed, range: 0...3, format: times)
        InspectorSlider(label: "Range", value: $blobs.movementRange, range: 0...0.5, format: pct)
        InspectorToggle(label: "Merge Like Liquid", isOn: $blobs.mergesLikeLiquid)
        InspectorPicker(label: "Shape", selection: $blobs.shape, options: BlobShape.allCases, title: \.title)
        InspectorPicker(label: "Blending", selection: $blobs.blend, options: BlobBlend.allCases, title: \.title)
        HStack {
            Spacer()
            Button("Shuffle") { blobs = blobs.randomizedArrangement() }.controlSize(.small)
        }
    }

    private func addBlob() {
        let color = blobs.blobs.last?.color ?? RGBA(hex: 0x3E9BE0)
        blobs.blobs.append(Blob(color: color, size: 0.35, x: Double.random(in: 0.15...0.85), y: Double.random(in: 0.15...0.85),
                                seed: Double.random(in: 0...97)))
    }
}

// MARK: - Compact controls

struct InspectorSection<Content: View>: View {
    let title: String
    var symbol: String? = nil
    var trailing: AnyView? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.tokens) private var t
    @State private var open = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button { withAnimation(t.quick) { open.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold))
                            .rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(t.textTertiary)
                        if let symbol { Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(t.textSecondary) }
                        Text(title).font(t.ui(12, .semibold)).foregroundStyle(t.text)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer()
                if let trailing { trailing }
            }
            if open {
                VStack(alignment: .leading, spacing: 5) { content() }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(t.fillSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
            }
        }
    }
}

struct InspectorRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content
    @Environment(\.tokens) private var t

    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(t.ui(11.5)).foregroundStyle(t.textSecondary).lineLimit(1)
                .frame(width: 82, alignment: .leading)
            content()
        }
        .controlSize(.small)
        .frame(minHeight: 24)
    }
}

struct InspectorNote: View {
    let text: String
    @Environment(\.tokens) private var t
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(t.caption).foregroundStyle(t.textTertiary).fixedSize(horizontal: false, vertical: true)
    }
}

struct InspectorSlider: View {
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step: Double? = nil
    var format: (Double) -> String = pct
    @Environment(\.tokens) private var t

    var body: some View {
        InspectorRow(label: label) {
            Group {
                if let step {
                    Slider(value: clamped, in: range, step: step)
                } else {
                    Slider(value: clamped, in: range)
                }
            }
            .controlSize(.mini)
            Text(format(value)).font(t.ui(10.5).monospacedDigit()).foregroundStyle(t.textSecondary)
                .frame(width: 46, alignment: .trailing)
        }
    }

    private var clamped: Binding<Double> {
        Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: { value = $0 })
    }
}

/// A slider for a keyframable property, with its keyframe diamond.
struct KeyedSlider: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t
    let property: AnimatableProperty
    let id: UUID
    let label: String
    var range: ClosedRange<Double>? = nil
    var format: (Double) -> String = pct

    var body: some View {
        let layer = editor.background.layers.first { $0.id == id }
        let animated = layer?.track(property) != nil
        let onKey = layer.map { editor.hasKeyframe(property, layer: $0) } ?? false
        HStack(spacing: 4) {
            InspectorSlider(label: label, value: editor.valueBinding(property, layer: id), range: range ?? property.range, format: format)
            Button { editor.toggleKeyframe(property, layer: id) } label: {
                Image(systemName: onKey ? "diamond.fill" : "diamond")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(onKey || animated ? t.accent : t.textTertiary.opacity(0.7))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(onKey ? "Remove the keyframe at the playhead" : (animated ? "Add a keyframe at the playhead" : "Animate: add a keyframe at the playhead"))
        }
    }
}

struct InspectorPicker<T: Hashable & Identifiable>: View {
    let label: String
    @Binding var selection: T
    let options: [T]
    let title: (T) -> String

    var body: some View {
        InspectorRow(label: label) {
            Picker("", selection: $selection) {
                ForEach(options) { Text(title($0)).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct InspectorColor: View {
    let label: String
    @Binding var color: RGBA
    var opacity = false

    var body: some View {
        InspectorRow(label: label) {
            ColorPicker("", selection: Binding(get: { color.color }, set: { color = NSColor($0).rgba }), supportsOpacity: opacity)
                .labelsHidden()
            Spacer()
        }
    }
}

struct InspectorToggle: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        InspectorRow(label: label) {
            Spacer()
            Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.mini)
        }
    }
}

struct InspectorText: View {
    let label: String
    @Binding var text: String

    var body: some View {
        InspectorRow(label: label) {
            TextField("", text: $text).textFieldStyle(.roundedBorder)
        }
    }
}
