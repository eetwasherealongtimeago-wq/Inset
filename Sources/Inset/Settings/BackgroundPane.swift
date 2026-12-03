import AppKit
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Background: build a background from layers (photos, gradients,
/// colours, blobs, grain, frosted glass), arrange them on a live canvas, and
/// save, export or import the result.
struct BackgroundPane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var theme: ThemeManager
    @ObservedObject private var store = BackgroundImageStore.shared
    @Environment(\.tokens) private var t
    @State private var editingDark: Bool? = nil
    @State private var selectedLayer: UUID?
    @State private var message: String?
    @State private var renaming: CustomBackground?
    @State private var newName = ""

    private var isDark: Bool { editingDark ?? theme.isDark }

    private var profile: ThemeProfile {
        isDark ? settings.config.appearance.dark : settings.config.appearance.light
    }

    /// The custom background being edited (nil = the theme's own background).
    private var background: Binding<CustomBackground?> {
        Binding(
            get: { profile.background },
            set: { newValue in
                settings.update { c in
                    if isDark { c.appearance.dark.background = newValue } else { c.appearance.light.background = newValue }
                    c.appearance.presetID = nil
                }
            }
        )
    }

    var body: some View {
        SettingsPage(category: .background) {
            Text("Build your own background from layers. The bottom of the list is drawn first; layers higher up cover the ones below.")
                .font(t.small).foregroundStyle(t.textSecondary).fixedSize(horizontal: false, vertical: true)

            SettingsSection(title: "Source") {
                SettingRow(label: "Background", help: "“Theme” uses the animated blobs from Appearance.") {
                    Picker("", selection: Binding(
                        get: { background.wrappedValue != nil },
                        set: { useCustom in
                            if useCustom {
                                background.wrappedValue = background.wrappedValue ?? CustomBackground.starter(from: profile)
                                selectedLayer = background.wrappedValue?.layers.last?.id
                            } else {
                                background.wrappedValue = nil
                            }
                        }
                    )) {
                        Text("Theme").tag(false)
                        Text("Custom").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
                }
                RowDivider()
                SettingRow(label: "Editing", help: "Light and dark appearance can each have their own background.") {
                    Picker("", selection: Binding(get: { isDark }, set: { editingDark = $0; selectedLayer = nil })) {
                        Text("Light").tag(false)
                        Text("Dark").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
                }
                if background.wrappedValue != nil {
                    RowDivider()
                    SettingRow(label: "Copy to the Other Appearance") {
                        Button("Use for \(isDark ? "Light" : "Dark") Too") {
                            let bg = background.wrappedValue
                            settings.update { c in
                                if isDark { c.appearance.light.background = bg } else { c.appearance.dark.background = bg }
                            }
                            message = "Copied to \(isDark ? "light" : "dark") appearance."
                        }
                        .controlSize(.small)
                    }
                }
            }

            if let bg = background.wrappedValue {
                canvas(bg)
                layersSection(bg).id("demo-anchor")
                if let id = selectedLayer, let index = bg.layers.firstIndex(where: { $0.id == id }) {
                    LayerInspector(layer: layerBinding(index), isDark: isDark, material: profile.material,
                                   onReplacePhoto: { replacePhoto(id) })
                } else {
                    Text("Select a layer to edit it.").font(t.small).foregroundStyle(t.textTertiary)
                        .frame(maxWidth: .infinity).padding(10)
                }
            }

            librarySection
            if let message {
                Text(message).font(t.caption).foregroundStyle(t.textTertiary)
            }
        }
        .onAppear {
            if selectedLayer == nil { selectedLayer = background.wrappedValue?.layers.first?.id }
        }
        .sheet(item: $renaming) { bg in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Background").font(.headline)
                TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 240)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }.keyboardShortcut(.cancelAction)
                    Button("Rename") {
                        if let i = settings.config.appearance.savedBackgrounds.firstIndex(where: { $0.id == bg.id }) {
                            settings.config.appearance.savedBackgrounds[i].name = newName
                        }
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
        }
    }

    private func layerBinding(_ index: Int) -> Binding<BackgroundLayer> {
        Binding(
            get: {
                let layers = background.wrappedValue?.layers ?? []
                return layers.indices.contains(index) ? layers[index] : BackgroundLayer(kind: .color)
            },
            set: { newValue in
                guard var bg = background.wrappedValue, bg.layers.indices.contains(index) else { return }
                bg.layers[index] = newValue
                background.wrappedValue = bg
            }
        )
    }

    private func mutate(_ body: (inout CustomBackground) -> Void) {
        guard var bg = background.wrappedValue else { return }
        body(&bg)
        background.wrappedValue = bg
    }

    // MARK: Canvas

    @State private var dragStart: (Double, Double)?
    @State private var scaleStart: Double?
    @State private var dropTargeted = false

    private func canvas(_ bg: CustomBackground) -> some View {
        let selected = bg.layers.first { $0.id == selectedLayer }
        let movable = selected?.kind == .image || (selected?.kind == .gradient && selected?.gradient.kind != .linear)
        return SettingsSection(title: "Preview", footer: movable
            ? "Drag to move the selected layer. Pinch or use the Scale slider to resize. Drop pictures here to add them."
            : "Drop pictures here to add them. Select a photo layer to drag it around.") {
            GeometryReader { geo in
                ZStack {
                    BackgroundStackView(background: bg, material: profile.material, isDark: isDark,
                                        framesPerSecond: theme.tokens.reduceMotion ? 0 : 30, isActive: true, renderScale: 0.5)
                    // A hint of the panel's search field, for judging contrast.
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill((isDark ? Color.white : Color.white).opacity(isDark ? 0.08 : 0.55))
                        .overlay(Text("Search or enter URL").font(t.ui(11)).foregroundStyle(profile.colors.textSecondary.color)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12))
                        .frame(width: geo.size.width * 0.55, height: 30)
                        .allowsHitTesting(false)
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(t.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { v in drag(v.translation, in: geo.size, layer: selected) }
                        .onEnded { _ in dragStart = nil }
                )
                .simultaneousGesture(
                    MagnificationGesture()
                        .onChanged { m in magnify(Double(m), layer: selected) }
                        .onEnded { _ in scaleStart = nil }
                )
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(12)
            .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in addPhoto(from: url) }
                    }
                }
                return true
            }
        }
    }

    private func drag(_ translation: CGSize, in size: CGSize, layer: BackgroundLayer?) {
        guard let layer, let i = background.wrappedValue?.layers.firstIndex(where: { $0.id == layer.id }) else { return }
        let dx = Double(translation.width / max(size.width, 1))
        let dy = Double(translation.height / max(size.height, 1))
        switch layer.kind {
        case .image:
            if dragStart == nil { dragStart = (layer.image?.offsetX ?? 0, layer.image?.offsetY ?? 0) }
            mutate { bg in
                bg.layers[i].image?.offsetX = min(max(dragStart!.0 + dx, -1.5), 1.5)
                bg.layers[i].image?.offsetY = min(max(dragStart!.1 + dy, -1.5), 1.5)
            }
        case .gradient:
            if dragStart == nil { dragStart = (layer.gradient.centerX, layer.gradient.centerY) }
            mutate { bg in
                bg.layers[i].gradient.centerX = min(max(dragStart!.0 + dx, -0.5), 1.5)
                bg.layers[i].gradient.centerY = min(max(dragStart!.1 + dy, -0.5), 1.5)
            }
        default:
            break
        }
    }

    private func magnify(_ m: Double, layer: BackgroundLayer?) {
        guard let layer, layer.kind == .image, let i = background.wrappedValue?.layers.firstIndex(where: { $0.id == layer.id }) else { return }
        if scaleStart == nil { scaleStart = layer.image?.scale ?? 1 }
        mutate { $0.layers[i].image?.scale = min(max(scaleStart! * m, 0.1), 6) }
    }

    // MARK: Layers

    private func layersSection(_ bg: CustomBackground) -> some View {
        SettingsSection(title: "Layers", footer: "The top of this list is the front-most layer.") {
            VStack(spacing: 2) {
                ForEach(Array(bg.layers.reversed())) { layer in
                    LayerRow(layer: layer, selected: layer.id == selectedLayer,
                             onSelect: { selectedLayer = layer.id },
                             onToggle: { mutate { bg in
                                 if let i = bg.layers.firstIndex(where: { $0.id == layer.id }) { bg.layers[i].visible.toggle() }
                             } })
                        .onDrag { NSItemProvider(object: layer.id.uuidString as NSString) }
                        .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                            providers.first?.loadObject(ofClass: NSString.self) { obj, _ in
                                guard let s = obj as? String, let id = UUID(uuidString: s) else { return }
                                Task { @MainActor in mutate { $0.move(id, before: layer.id) } }
                            }
                            return true
                        }
                }
                if bg.layers.isEmpty {
                    Text("No layers yet — add one below.").font(t.small).foregroundStyle(t.textTertiary).padding(10)
                }
            }
            .padding(6)
            RowDivider()
            HStack(spacing: 6) {
                Menu {
                    Button("Photo…") { choosePhotos() }
                    Divider()
                    ForEach([LayerKind.gradient, .color, .blobs, .noise, .glass]) { kind in
                        Button(kind.title) { addLayer(kind) }
                    }
                } label: {
                    Label("Add Layer", systemImage: "plus")
                }
                .fixedSize()
                Button("Duplicate") {
                    if let id = selectedLayer { var newID: UUID?; mutate { newID = $0.duplicate(id) }; selectedLayer = newID }
                }
                .disabled(selectedLayer == nil)
                Button("Delete") {
                    if let id = selectedLayer { mutate { $0.remove(id) }; selectedLayer = nil }
                }
                .disabled(selectedLayer == nil)
                Spacer()
                Button { if let id = selectedLayer { mutate { $0.move(id, by: 1) } } } label: { Image(systemName: "arrow.up") }
                    .help("Bring Forward")
                    .disabled(selectedLayer == nil)
                Button { if let id = selectedLayer { mutate { $0.move(id, by: -1) } } } label: { Image(systemName: "arrow.down") }
                    .help("Send Backward")
                    .disabled(selectedLayer == nil)
            }
            .controlSize(.small)
            .padding(10)
        }
    }

    private func addLayer(_ kind: LayerKind) {
        var layer = BackgroundLayer(kind: kind)
        switch kind {
        case .color:
            layer.color = profile.material.baseColor
        case .gradient:
            layer.gradient = GradientSpec(stops: [GradientStop(position: 0, color: profile.colors.accent),
                                                  GradientStop(position: 1, color: profile.material.baseColor)])
            layer.opacity = 0.8
        case .blobs:
            var b = profile.ambient
            b.enabled = true
            layer.blobs = b
        case .noise:
            layer.blend = .overlay
            layer.grain = 0.3
        case .glass:
            layer.glassTint = profile.material.glassTint.with(alpha: 1)
            layer.glassStrength = 0.4
        case .image:
            break
        }
        mutate { $0.layers.append(layer) }
        selectedLayer = layer.id
    }

    private func choosePhotos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose pictures to add as background layers."
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { addPhoto(from: url) }
    }

    private func addPhoto(from url: URL) {
        do {
            let id = try store.importImage(from: url)
            if background.wrappedValue == nil { background.wrappedValue = CustomBackground(name: "My Background", layers: []) }
            // Photos go in above other content but below grain and glass, so those still apply.
            let layer = BackgroundLayer(name: url.deletingPathExtension().lastPathComponent, kind: .image,
                                        image: ImageSpec(assetID: id))
            mutate { bg in
                let insertAt = bg.layers.firstIndex { $0.kind == .noise || $0.kind == .glass } ?? bg.layers.count
                bg.layers.insert(layer, at: insertAt)
            }
            selectedLayer = layer.id
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func replacePhoto(_ layerID: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let id = try store.importImage(from: url)
            mutate { bg in
                if let i = bg.layers.firstIndex(where: { $0.id == layerID }) { bg.layers[i].image?.assetID = id }
            }
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: Library

    private var librarySection: some View {
        let saved = settings.config.appearance.savedBackgrounds
        return SettingsSection(title: "Library", footer: "Exported backgrounds include their pictures, so they work on another Mac.") {
            if saved.isEmpty {
                Text("Saved backgrounds appear here.").font(t.small).foregroundStyle(t.textTertiary).padding(12)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    ForEach(saved) { bg in
                        Button {
                            var copy = bg
                            copy.id = UUID().uuidString
                            background.wrappedValue = copy
                            selectedLayer = copy.layers.last?.id
                        } label: {
                            VStack(spacing: 5) {
                                BackgroundStackView(background: bg, material: profile.material, isDark: isDark,
                                                    framesPerSecond: 0, isActive: true, still: true)
                                    .frame(height: 66)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.75))
                                Text(bg.name).font(t.ui(11.5)).foregroundStyle(t.text).lineLimit(1)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Use this background")
                        .contextMenu {
                            Button("Use") { var c = bg; c.id = UUID().uuidString; background.wrappedValue = c }
                            Button("Rename…") { renaming = bg; newName = bg.name }
                            Button("Export…") { export(bg) }
                            Divider()
                            Button("Delete", role: .destructive) {
                                settings.config.appearance.savedBackgrounds.removeAll { $0.id == bg.id }
                            }
                        }
                    }
                }
                .padding(12)
            }
            RowDivider()
            HStack(spacing: 8) {
                Button("Save Current to Library") {
                    guard var bg = background.wrappedValue else { return }
                    bg.id = UUID().uuidString
                    if bg.name == "My Background" || bg.name == "Custom Background" {
                        bg.name = "Background \(settings.config.appearance.savedBackgrounds.count + 1)"
                    }
                    settings.config.appearance.savedBackgrounds.append(bg)
                    message = "Saved “\(bg.name)”."
                }
                .disabled(background.wrappedValue == nil)
                Button("Export Current…") { if let bg = background.wrappedValue { export(bg) } }
                    .disabled(background.wrappedValue == nil)
                Spacer()
                Button("Import…") { importBackground() }
            }
            .controlSize(.small)
            .padding(12)
        }
    }

    private func export(_ bg: CustomBackground) {
        guard let data = store.exportBundle(bg) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(bg.name).inset-background.json"
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url); message = "Exported “\(bg.name)”." } catch { message = error.localizedDescription }
        }
    }

    private func importBackground() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var imported: [CustomBackground] = []
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let bg = try? store.importBundle(data) { imported.append(bg) }
        }
        guard !imported.isEmpty else { message = "No Inset backgrounds were found in that file."; return }
        settings.config.appearance.savedBackgrounds.append(contentsOf: imported)
        var first = imported[0]
        first.id = UUID().uuidString
        background.wrappedValue = first
        selectedLayer = first.layers.last?.id
        message = "Imported \(imported.count) background\(imported.count == 1 ? "" : "s")."
    }
}

private struct LayerRow: View {
    let layer: BackgroundLayer
    let selected: Bool
    let onSelect: () -> Void
    let onToggle: () -> Void
    @Environment(\.tokens) private var t
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: layer.visible ? "eye" : "eye.slash")
                    .font(.system(size: 11))
                    .foregroundStyle(layer.visible ? t.textSecondary : t.textTertiary)
                    .frame(width: 20)
            }
            .buttonStyle(.plain)
            .help(layer.visible ? "Hide Layer" : "Show Layer")
            swatch
            VStack(alignment: .leading, spacing: 1) {
                Text(layer.name).font(t.ui(12.5)).foregroundStyle(layer.visible ? t.text : t.textTertiary).lineLimit(1)
                Text(detail).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1)
            }
            Spacer()
            if layer.isAnimated {
                Image(systemName: "wind").font(.system(size: 10)).foregroundStyle(t.textTertiary).help("Animated")
            }
            Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(t.textTertiary.opacity(hovering ? 1 : 0.4))
                .help("Drag to reorder")
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? t.selectionFill() : (hovering ? t.fillHover : .clear)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
    }

    private var detail: String {
        var parts = [layer.kind.title]
        if layer.blend != .normal { parts.append(layer.blend.title) }
        if layer.opacity < 0.99 { parts.append("\(Int(layer.opacity * 100))%") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Group {
            switch layer.kind {
            case .color: shape.fill(layer.color.color)
            case .gradient:
                shape.fill(LinearGradient(colors: layer.gradient.sortedStops.map { $0.color.color }, startPoint: .leading, endPoint: .trailing))
            case .image:
                if let id = layer.image?.assetID, let img = BackgroundImageStore.shared.image(for: id) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    shape.fill(t.fillSubtle)
                }
            case .blobs:
                HStack(spacing: -4) {
                    ForEach(Array((layer.blobs?.blobs ?? []).prefix(3).enumerated()), id: \.offset) { _, b in
                        Circle().fill(b.color.color).frame(width: 12, height: 12)
                    }
                }
            default:
                Image(systemName: layer.kind.symbol).font(.system(size: 11)).foregroundStyle(t.textSecondary)
            }
        }
        .frame(width: 30, height: 22)
        .clipShape(shape)
        .overlay(shape.strokeBorder(t.hairline, lineWidth: 0.5))
    }
}

/// Controls for the selected layer.
private struct LayerInspector: View {
    @Binding var layer: BackgroundLayer
    let isDark: Bool
    let material: MaterialSettings
    let onReplacePhoto: () -> Void
    @Environment(\.tokens) private var t

    var body: some View {
        SettingsSection(title: "\(layer.kind.title) Layer", footer: layer.kind.summary) {
            TextRow(label: "Name", text: $layer.name)
            RowDivider()
            ToggleRow(label: "Visible", isOn: $layer.visible)
            SliderRow(label: "Opacity", value: $layer.opacity)
            PickerRow(label: "Blend", help: "How this layer mixes with the ones below.", selection: $layer.blend,
                      options: LayerBlend.allCases, title: \.title)
            if layer.kind != .glass {
                SliderRow(label: "Blur", value: $layer.blur, range: 0...60, format: pts)
            }
            RowDivider()
            switch layer.kind {
            case .image: imageControls
            case .gradient: gradientControls
            case .color: ColorRow(label: "Color", color: $layer.color, supportsOpacity: true)
            case .blobs: blobControls
            case .noise: SliderRow(label: "Grain", value: $layer.grain)
            case .glass:
                SliderRow(label: "Frost", value: $layer.glassStrength)
                ColorRow(label: "Tint", color: $layer.glassTint)
            }
            if layer.kind != .blobs && layer.kind != .glass && layer.kind != .noise {
                RowDivider()
                PickerRow(label: "Animation", help: "Moves slowly and only while the background is on screen.",
                          selection: motion.motion, options: LayerMotion.allCases, title: \.title)
                if layer.animation.motion != .none {
                    SliderRow(label: "Animation Speed", value: motion.speed, range: 0.1...3, format: times)
                    SliderRow(label: "Animation Amount", value: motion.amount)
                }
            }
        }
    }

    /// (`$layer.animation` would mean SwiftUI's Binding.animation(_:), hence this.)
    private var motion: Binding<LayerAnimation> {
        Binding(get: { layer.animation }, set: { layer.animation = $0 })
    }

    // MARK: Photo

    private var image: Binding<ImageSpec> {
        Binding(get: { layer.image ?? ImageSpec(assetID: "") }, set: { layer.image = $0 })
    }

    @ViewBuilder private var imageControls: some View {
        SettingRow(label: "Picture") {
            HStack(spacing: 6) {
                Button("Replace…", action: onReplacePhoto)
                Button("Center") { image.wrappedValue.offsetX = 0; image.wrappedValue.offsetY = 0; image.wrappedValue.scale = 1; image.wrappedValue.rotation = 0 }
            }
            .controlSize(.small)
        }
        PickerRow(label: "Fit", selection: image.fit, options: ImageFit.allCases, title: \.title, segmented: true)
        SliderRow(label: "Scale", value: image.scale, range: 0.1...6, format: times)
        SliderRow(label: "Rotation", value: image.rotation, range: -180...180, format: { "\(Int($0))°" })
        SliderRow(label: "Horizontal Position", value: image.offsetX, range: -1.5...1.5, format: { String(format: "%+.2f", $0) })
        SliderRow(label: "Vertical Position", value: image.offsetY, range: -1.5...1.5, format: { String(format: "%+.2f", $0) })
        SettingRow(label: "Flip") {
            HStack {
                Toggle("Horizontal", isOn: image.flipHorizontal)
                Toggle("Vertical", isOn: image.flipVertical)
            }
            .controlSize(.small)
        }
        AdvancedGroup(title: "Adjustments") {
            SliderRow(label: "Saturation", value: image.saturation, range: 0...2)
            SliderRow(label: "Brightness", value: image.brightness, range: -0.5...0.5, format: { String(format: "%+.2f", $0) })
            SliderRow(label: "Contrast", value: image.contrast, range: 0.5...2, format: times)
            SliderRow(label: "Hue", value: image.hueRotation, range: -180...180, format: { "\(Int($0))°" })
            ColorRow(label: "Tint Color", color: image.tint)
            SliderRow(label: "Tint Amount", value: image.tintAmount)
        }
    }

    // MARK: Gradient

    @ViewBuilder private var gradientControls: some View {
        PickerRow(label: "Type", selection: $layer.gradient.kind, options: GradientKind.allCases, title: \.title, segmented: true)
        if layer.gradient.kind != .radial {
            SliderRow(label: "Angle", value: $layer.gradient.angle, range: 0...360, format: { "\(Int($0))°" })
        }
        if layer.gradient.kind != .linear {
            SliderRow(label: "Center X", value: $layer.gradient.centerX, range: -0.5...1.5)
            SliderRow(label: "Center Y", value: $layer.gradient.centerY, range: -0.5...1.5)
        }
        if layer.gradient.kind == .radial {
            SliderRow(label: "Size", value: $layer.gradient.radius, range: 0.1...2, format: times)
        }
        ForEach($layer.gradient.stops) { $stop in
            SettingRow(label: "Color Stop") {
                HStack(spacing: 8) {
                    ColorPicker("", selection: Binding(get: { stop.color.color }, set: { stop.color = NSColor($0).rgba }),
                                supportsOpacity: true).labelsHidden()
                    Slider(value: $stop.position, in: 0...1).frame(width: 140).controlSize(.small)
                    Button {
                        layer.gradient.stops.removeAll { $0.id == stop.id }
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .disabled(layer.gradient.stops.count <= 2)
                }
            }
        }
        HStack {
            Spacer()
            Button("Add Color Stop") {
                let s = layer.gradient.sortedStops
                let mid = s.count >= 2 ? (s[0].position + s[1].position) / 2 : 0.5
                layer.gradient.stops.append(GradientStop(position: mid, color: s.first?.color ?? RGBA(1, 1, 1)))
            }
            .controlSize(.small)
            .disabled(layer.gradient.stops.count >= 8)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    // MARK: Blobs

    private var blobs: Binding<AmbientSettings> {
        Binding(get: { layer.blobs ?? AmbientSettings(blobs: []) }, set: { layer.blobs = $0 })
    }

    @ViewBuilder private var blobControls: some View {
        SettingRow(label: "Colors", help: "Click a colour to change it.") {
            HStack(spacing: 6) {
                ForEach(blobs.blobs) { $b in
                    ColorPicker("", selection: Binding(get: { b.color.color }, set: { b.color = NSColor($0).rgba }),
                                supportsOpacity: false).labelsHidden()
                }
                Button { addBlob() } label: { Image(systemName: "plus") }.disabled(blobs.wrappedValue.blobs.count >= AmbientSettings.maxBlobs)
                Button { if !blobs.wrappedValue.blobs.isEmpty { blobs.wrappedValue.blobs.removeLast() } } label: { Image(systemName: "minus") }
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        SliderRow(label: "Blob Size", value: Binding(
            get: { blobs.wrappedValue.blobs.map(\.size).max() ?? 0.4 },
            set: { new in
                let old = max(blobs.wrappedValue.blobs.map(\.size).max() ?? 0.4, 0.01)
                for i in blobs.wrappedValue.blobs.indices { blobs.wrappedValue.blobs[i].size *= new / old }
            }), range: 0.08...0.9)
        SliderRow(label: "Opacity", value: blobs.overallOpacity)
        ToggleRow(label: "Motion", isOn: blobs.animated)
        SliderRow(label: "Movement Speed", value: blobs.movementSpeed, range: 0...3, format: times)
        SliderRow(label: "Movement Range", value: blobs.movementRange, range: 0...0.5)
        ToggleRow(label: "Merge Like Liquid", isOn: blobs.mergesLikeLiquid)
        PickerRow(label: "Shape", selection: blobs.shape, options: BlobShape.allCases, title: \.title, segmented: true)
        PickerRow(label: "Color Blending", selection: blobs.blend, options: BlobBlend.allCases, title: \.title)
        HStack {
            Spacer()
            Button("Randomize Arrangement") { blobs.wrappedValue = blobs.wrappedValue.randomizedArrangement() }.controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private func addBlob() {
        var b = blobs.wrappedValue
        let color = b.blobs.last?.color ?? RGBA(hex: 0x3E9BE0)
        b.blobs.append(Blob(color: color, size: 0.35, x: Double.random(in: 0.15...0.85), y: Double.random(in: 0.15...0.85),
                            seed: Double.random(in: 0...97)))
        blobs.wrappedValue = b
    }
}
