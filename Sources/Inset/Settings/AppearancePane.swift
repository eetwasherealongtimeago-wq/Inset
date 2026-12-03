import AppKit
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

struct AppearancePane: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var theme: ThemeManager
    @Environment(\.tokens) private var t
    /// Which appearance the controls edit.
    @State private var editingDark: Bool? = nil
    @State private var selectedBlob = 0
    @State private var surface: SurfaceKind = .searchField
    @State private var renaming: AppearancePreset?
    @State private var newName = ""
    @State private var importError: String?

    private var isDark: Bool { editingDark ?? theme.isDark }

    /// Binding to the profile being edited; any edit detaches it from its preset.
    private var profile: Binding<ThemeProfile> {
        Binding(
            get: { isDark ? settings.config.appearance.dark : settings.config.appearance.light },
            set: { newValue in
                settings.update { c in
                    if isDark { c.appearance.dark = newValue } else { c.appearance.light = newValue }
                    c.appearance.presetID = nil
                }
            }
        )
    }

    var body: some View {
        SettingsPage(category: .appearance) {
            modeSection
            presetsSection
            glassSection
            blobsSection
            profileSection
            colorsSection
            typographySection
            interfaceSection
            overridesSection
        }
    }

    // MARK: Mode

    private var modeSection: some View {
        SettingsSection(title: "Theme") {
            PickerRow(label: "Appearance", selection: $settings.config.appearance.mode, options: AppearanceMode.allCases,
                      title: \.title, segmented: true)
            RowDivider()
            SettingRow(label: "Editing", help: "Light and dark each have their own look; the controls below change the one selected here.") {
                Picker("", selection: Binding(get: { isDark }, set: { editingDark = $0 })) {
                    Text("Light").tag(false)
                    Text("Dark").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
            }
            RowDivider()
            HStack(spacing: 12) {
                ThemeBackdrop(profile: profile.wrappedValue, isDark: isDark,
                              framesPerSecond: theme.tokens.reduceMotion ? 0 : 30, isActive: true, renderScale: 0.5)
                    .frame(height: 120)
                    .overlay(
                        Text("Search or enter URL")
                            .font(t.ui(11))
                            .foregroundStyle(profile.wrappedValue.colors.textSecondary.color)
                            .padding(.horizontal, 12)
                            .frame(width: 180, height: 28, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill((isDark ? Color.white : Color.white).opacity(isDark ? 0.07 : 0.6)))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CGFloat(profile.wrappedValue.material.cornerRadius) * 0.6, style: .continuous))
            }
            .padding(12)
        }
    }

    // MARK: Presets

    private var presetsSection: some View {
        let presets = settings.config.appearance.allPresets
        return SettingsSection(title: "Presets") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                ForEach(presets) { preset in
                    PresetTile(preset: preset, isDark: isDark, selected: settings.config.appearance.presetID == preset.id) {
                        settings.update { $0.appearance.apply(preset) }
                    }
                    .contextMenu {
                        Button("Duplicate") { duplicate(preset) }
                        Button("Export…") { export([preset]) }
                        if !preset.builtIn {
                            Button("Rename…") { renaming = preset; newName = preset.name }
                            Button("Delete", role: .destructive) {
                                settings.config.appearance.customPresets.removeAll { $0.id == preset.id }
                            }
                        }
                    }
                }
            }
            .padding(12)
            RowDivider()
            HStack(spacing: 8) {
                Button("Save Current as Theme") {
                    let p = AppearancePreset(name: "Custom \(settings.config.appearance.customPresets.count + 1)",
                                             light: settings.config.appearance.light, dark: settings.config.appearance.dark)
                    settings.update { c in
                        c.appearance.customPresets.append(p)
                        c.appearance.presetID = p.id
                    }
                }
                Button("Import Theme…") { importPresets() }
                Button("Export Current…") {
                    export([AppearancePreset(name: "My Theme", light: settings.config.appearance.light, dark: settings.config.appearance.dark)])
                }
                Button("Export Saved…") { export(settings.config.appearance.customPresets) }
                    .disabled(settings.config.appearance.customPresets.isEmpty)
                Spacer()
                Button("Restore Default") {
                    settings.update { $0.appearance.apply(BuiltInPresets.inset) }
                }
            }
            .controlSize(.small)
            .padding(12)
            if let importError {
                Text(importError).font(t.caption).foregroundStyle(t.danger).padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
        .sheet(item: $renaming) { preset in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Preset").font(.headline)
                TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 240)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }.keyboardShortcut(.cancelAction)
                    Button("Rename") {
                        if let i = settings.config.appearance.customPresets.firstIndex(where: { $0.id == preset.id }) {
                            settings.config.appearance.customPresets[i].name = newName
                        }
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
        }
    }

    private func duplicate(_ preset: AppearancePreset) {
        var copy = preset
        copy.id = UUID().uuidString
        copy.name = preset.name + " Copy"
        copy.builtIn = false
        settings.config.appearance.customPresets.append(copy)
    }

    private func export(_ presets: [AppearancePreset]) {
        // Themes travel complete: any pictures used by their custom backgrounds are embedded.
        let assets = presets.flatMap { ($0.light.background?.assetIDs ?? []) + ($0.dark.background?.assetIDs ?? []) }
        let images = BackgroundImageStore.shared.embedded(assets)
        guard let data = try? ConfigCoder.encode(PresetBundle(presets: presets, images: images.isEmpty ? nil : images)) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = presets.count == 1 ? "\(presets[0].name).insetpreset.json" : "Inset Presets.json"
        if panel.runModal() == .OK, let url = panel.url { try? data.write(to: url) }
    }

    private func importPresets() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var added = 0
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let bundle = try? JSONDecoder().decode(PresetBundle.self, from: data) {
                for (id, b64) in bundle.images ?? [:] { BackgroundImageStore.shared.restore(assetID: id, base64: b64) }
                for var p in bundle.presets {
                    p.id = UUID().uuidString
                    p.builtIn = false
                    settings.config.appearance.customPresets.append(p)
                    added += 1
                }
            }
        }
        importError = added == 0 ? "No presets were found in the selected file." : nil
    }

    // MARK: Glass

    private var glassSection: some View {
        let m = profile.material
        return SettingsSection(title: "Glass", footer: "Glass opacity, blur and matte are independent: opacity is how much tint covers the background, blur diffuses it, matte flattens its contrast.") {
            ColorRow(label: "Base Color", color: m.baseColor)
            RowDivider()
            ColorRow(label: "Glass Tint", color: m.glassTint, supportsOpacity: true)
            RowDivider()
            SliderRow(label: "Glass Opacity", value: m.glassOpacity)
            RowDivider()
            SliderRow(label: "Matte", value: m.matte)
            RowDivider()
            SliderRow(label: "Blur Radius", value: m.blurRadius)
            RowDivider()
            SliderRow(label: "Frost", value: m.frost)
            RowDivider()
            SliderRow(label: "Background Transparency", value: m.backgroundTransparency, range: 0...0.95)
            RowDivider()
            ToggleRow(label: "Show Desktop Through Inset", help: "Transparency reveals the windows behind Inset instead of its own background.",
                      isOn: m.revealDesktop)
            AdvancedGroup {
                SliderRow(label: "Saturation", value: m.saturation, range: 0...2)
                SliderRow(label: "Brightness", value: m.brightness, range: 0.6...1.4)
                SliderRow(label: "Vibrancy", value: m.vibrancy)
                SliderRow(label: "Ambient Lighting", value: m.ambientLighting, range: 0...1.5)
                SliderRow(label: "Grain", value: m.grain)
                SliderRow(label: "Reflection", value: m.reflection)
                RowDivider()
                SliderRow(label: "Corner Radius", value: m.cornerRadius, range: 0...32, format: pts)
                ToggleRow(label: "Border", isOn: m.borderVisible)
                SliderRow(label: "Border Width", value: m.borderWidth, range: 0.5...3, format: pts)
                SliderRow(label: "Border Opacity", value: m.borderOpacity, range: 0...0.6)
                SliderRow(label: "Shadow", value: m.shadowIntensity)
                SliderRow(label: "Shadow Softness", value: m.shadowSoftness)
            }
        }
    }

    // MARK: Blobs

    private var blobsSection: some View {
        let a = profile.ambient
        let blobs = profile.wrappedValue.ambient.blobs
        return SettingsSection(title: "Animated Background", footer: "Blobs move slowly behind a matte glass layer. They are drawn in one GPU pass and pause whenever Inset is hidden.") {
            ToggleRow(label: "Animated Blobs", isOn: a.enabled)
            if profile.wrappedValue.ambient.enabled {
                RowDivider()
                ToggleRow(label: "Motion", help: "Off keeps the blobs still (no animation at all).", isOn: a.animated)
                RowDivider()
                SettingRow(label: "Blobs") {
                    HStack(spacing: 6) {
                        ForEach(Array(blobs.enumerated()), id: \.element.id) { i, b in
                            Circle().fill(b.color.color)
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(i == selectedBlob ? t.accent : t.hairline, lineWidth: i == selectedBlob ? 2 : 0.5))
                                .onTapGesture { selectedBlob = i }
                        }
                        Button { addBlob() } label: { Image(systemName: "plus") }
                            .disabled(blobs.count >= AmbientSettings.maxBlobs)
                        Button { removeBlob() } label: { Image(systemName: "minus") }
                            .disabled(blobs.isEmpty)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
                if blobs.indices.contains(selectedBlob) {
                    let b = a.blobs[selectedBlob]
                    ColorRow(label: "Color", color: b.color)
                    SliderRow(label: "Size", value: b.size, range: 0.08...0.9)
                    SliderRow(label: "Horizontal Position", value: b.x, range: -0.2...1.2)
                    SliderRow(label: "Vertical Position", value: b.y, range: -0.2...1.2)
                    SliderRow(label: "Opacity", value: b.opacity, range: 0...1)
                    SliderRow(label: "Irregularity", value: b.irregularity, range: 0...2, format: times)
                    SliderRow(label: "Speed", value: b.speed, range: 0...3, format: times)
                    HStack {
                        Spacer()
                        Button("Apply Size & Opacity to All") {
                            let src = blobs[selectedBlob]
                            var p = profile.wrappedValue
                            for i in p.ambient.blobs.indices { p.ambient.blobs[i].size = src.size; p.ambient.blobs[i].opacity = src.opacity }
                            profile.wrappedValue = p
                        }
                        Button("Randomize Arrangement") {
                            var p = profile.wrappedValue
                            p.ambient = p.ambient.randomizedArrangement()
                            profile.wrappedValue = p
                        }
                    }
                    .controlSize(.small)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                RowDivider()
                PickerRow(label: "Shape", selection: a.shape, options: BlobShape.allCases, title: \.title, segmented: true)
                RowDivider()
                SliderRow(label: "Overall Opacity", value: a.overallOpacity)
                RowDivider()
                SliderRow(label: "Movement Speed", value: a.movementSpeed, range: 0...3, format: times)
                RowDivider()
                ToggleRow(label: "Merge Like Liquid", help: "Blobs that drift close together flow into one another.",
                          isOn: a.mergesLikeLiquid)
                if profile.wrappedValue.ambient.mergesLikeLiquid {
                    SliderRow(label: "Merge Distance", help: "How near blobs must come before they join.",
                              value: a.mergeReach)
                }
                AdvancedGroup {
                    SliderRow(label: "Irregularity", value: a.irregularity)
                    SliderRow(label: "Deformation Speed", value: a.deformationSpeed, range: 0...3, format: times)
                    SliderRow(label: "Movement Range", value: a.movementRange, range: 0...0.5)
                    PickerRow(label: "Direction", selection: a.direction, options: MotionDirection.allCases, title: \.title)
                    SliderRow(label: "Animation Intensity", value: a.animationIntensity)
                    SliderRow(label: "Blob Blur", value: a.blobBlur)
                    SliderRow(label: "Softness", value: a.softness)
                    PickerRow(label: "Color Blending", selection: a.blend, options: BlobBlend.allCases, title: \.title)
                    SliderRow(label: "Gradient Lighting", value: a.gradientLighting)
                }
            }
        }
    }

    private func addBlob() {
        var p = profile.wrappedValue
        let colors = p.ambient.blobs.map(\.color)
        let color = colors.isEmpty ? p.colors.accent : colors[p.ambient.blobs.count % colors.count]
        p.ambient.blobs.append(Blob(color: color, size: 0.35, x: Double.random(in: 0.15...0.85), y: Double.random(in: 0.15...0.85),
                                    seed: Double.random(in: 0...97)))
        profile.wrappedValue = p
        selectedBlob = p.ambient.blobs.count - 1
    }

    private func removeBlob() {
        var p = profile.wrappedValue
        guard p.ambient.blobs.indices.contains(selectedBlob) else { return }
        p.ambient.blobs.remove(at: selectedBlob)
        profile.wrappedValue = p
        selectedBlob = max(0, min(selectedBlob, p.ambient.blobs.count - 1))
    }

    // MARK: Opacity profile

    private var profileSection: some View {
        let pr = profile.ambient.profile
        let current = profile.wrappedValue.ambient.profile
        let color = profile.wrappedValue.ambient.blobs.first?.color ?? profile.wrappedValue.colors.accent
        return SettingsSection(title: "Blob Opacity Profile", footer: "By default the centre of each blob is mostly transparent and the colour gathers toward its outer region before fading out.") {
            GradientEditor(profile: pr, color: color).padding(12)
            RowDivider()
            SliderRow(label: "Center Opacity", value: simple(0, current))
            SliderRow(label: "Middle Opacity", value: simple(1, current))
            SliderRow(label: "Outer Opacity", value: simple(2, current))
            SliderRow(label: "Edge Opacity", value: simple(3, current))
            RowDivider()
            SliderRow(label: "Fade Start", value: pr.fadeStart, range: 0...1)
            SliderRow(label: "Fade End", value: pr.fadeEnd, range: 0.05...1)
            PickerRow(label: "Falloff Curve", selection: pr.curve, options: FalloffCurve.allCases, title: \.title, segmented: true)
        }
    }

    /// The four "simple" values map to stops at fixed positions.
    private func simple(_ index: Int, _ current: BlobProfile) -> Binding<Double> {
        let positions = [0.0, 0.42, 0.74, 1.0]
        return Binding(
            get: {
                current.normalizedStops.first { abs($0.position - positions[index]) < 0.02 }?.opacity
                    ?? current.opacity(at: min(positions[index], 0.999))
            },
            set: { v in
                var p = profile.wrappedValue
                var values = positions.map { pos in
                    p.ambient.profile.normalizedStops.first { abs($0.position - pos) < 0.02 }?.opacity
                        ?? p.ambient.profile.opacity(at: min(pos, 0.999))
                }
                values[index] = v
                p.ambient.profile.setSimple(center: values[0], middle: values[1], outer: values[2], edge: values[3])
                profile.wrappedValue = p
            }
        )
    }

    // MARK: Colors and typography

    private var colorsSection: some View {
        let c = profile.colors
        return SettingsSection(title: "Colors") {
            ColorRow(label: "Accent", color: c.accent)
            RowDivider()
            ColorRow(label: "Primary Text", color: c.textPrimary)
            RowDivider()
            ColorRow(label: "Secondary Text", color: c.textSecondary)
            RowDivider()
            PickerRow(label: "Selected Items", selection: c.selectionStyle, options: SelectionStyle.allCases, title: \.title, segmented: true)
        }
    }

    private var typographySection: some View {
        let ty = $settings.config.appearance.typography
        return SettingsSection(title: "Typography & Layout") {
            SettingRow(label: "Interface Font") {
                FontPicker(selection: ty.interfaceFont, monospacedOnly: false)
            }
            RowDivider()
            SliderRow(label: "Font Size", value: ty.fontSize, range: 10...18, step: 0.5, format: pts)
            RowDivider()
            PickerRow(label: "Font Weight", selection: ty.fontWeight, options: FontWeightSetting.allCases, title: \.title, segmented: true)
            RowDivider()
            PickerRow(label: "Density", selection: ty.density, options: LayoutDensity.allCases, title: \.title, segmented: true)
            AdvancedGroup {
                SliderRow(label: "Letter Spacing", value: ty.letterSpacing, range: -0.5...1.5, format: { String(format: "%.1f", $0) })
                SliderRow(label: "Interface Scale", value: ty.scale, range: 0.8...1.4, format: times)
                SliderRow(label: "Icon Size", value: ty.iconSize, range: 10...20, format: pts)
                SliderRow(label: "Button Size", value: ty.buttonSize, range: 22...38, format: pts)
                SliderRow(label: "Padding", value: ty.padding, range: 0.5...2, format: times)
                SliderRow(label: "Spacing", value: ty.spacing, range: 0.5...2, format: times)
                SliderRow(label: "Animation Speed", value: ty.animationSpeed, range: 0.5...2, format: times)
            }
        }
    }

    private var interfaceSection: some View {
        let i = $settings.config.interface
        return SettingsSection(title: "Interface") {
            PickerRow(label: "Section Switcher", selection: i.railPosition, options: RailPosition.allCases, title: \.title)
            RowDivider()
            ToggleRow(label: "Automatic Focus Mode", help: "Hide most chrome when the panel is very narrow.", isOn: i.autoFocusMode)
            if settings.config.interface.autoFocusMode {
                SliderRow(label: "Below Width", value: i.autoFocusWidth, range: 300...600, format: pts)
            }
            RowDivider()
            ToggleRow(label: "Tooltips", isOn: i.tooltips)
            RowDivider()
            ToggleRow(label: "Command Palette", isOn: i.commandPalette)
        }
    }

    // MARK: Section overrides

    private var overridesSection: some View {
        let current = profile.wrappedValue.surface(surface)
        let binding = Binding<SurfaceStyle>(
            get: { profile.wrappedValue.surfaces[surface.rawValue] ?? current },
            set: { newValue in
                var p = profile.wrappedValue
                p.setSurface(surface, newValue)
                profile.wrappedValue = p
            }
        )
        return SettingsSection(title: "Section Overrides", footer: "Each region uses the global glass unless you override it here.") {
            PickerRow(label: "Region", selection: $surface, options: SurfaceKind.allCases, title: \.title)
            RowDivider()
            ToggleRow(label: "Use Global Appearance", isOn: Binding(
                get: { binding.wrappedValue.inherit },
                set: { v in var s = binding.wrappedValue.inherit ? current : binding.wrappedValue; s.inherit = v; binding.wrappedValue = s }
            ))
            if !binding.wrappedValue.inherit {
                SliderRow(label: "Fill Opacity", value: binding.fillOpacity)
                SliderRow(label: "Blur", help: "Uses a live backdrop blur (costs more energy).", value: binding.blur)
                SliderRow(label: "Border Opacity", value: binding.borderOpacity, range: 0...0.6)
                SliderRow(label: "Corner Radius", value: binding.cornerRadius, range: 0...30, format: pts)
                if surface == .terminal || surface == .newTab {
                    SliderRow(label: "Ambient Visibility", value: binding.ambientVisibility)
                }
                SettingRow(label: "Tint") {
                    HStack {
                        if binding.wrappedValue.tint != nil {
                            ColorPicker("", selection: Binding(get: { (binding.wrappedValue.tint ?? .white).color },
                                                               set: { binding.wrappedValue.tint = NSColor($0).rgba }),
                                        supportsOpacity: false).labelsHidden()
                            Button("Use Base") { binding.wrappedValue.tint = nil }.controlSize(.small)
                        } else {
                            Button("Custom Tint") { binding.wrappedValue.tint = profile.wrappedValue.material.baseColor }.controlSize(.small)
                        }
                    }
                }
            }
        }
    }
}

struct PresetTile: View {
    let preset: AppearancePreset
    let isDark: Bool
    let selected: Bool
    let action: () -> Void
    @Environment(\.tokens) private var t
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                let p = isDark ? preset.dark : preset.light
                ThemeBackdrop(profile: p, isDark: isDark, framesPerSecond: 0, isActive: true, renderScale: 0.3, still: true)
                    .frame(height: 62)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4).fill(p.colors.accent.color).frame(width: 22, height: 4)
                            .padding(8), alignment: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(selected ? t.accent : (hovering ? t.textTertiary : t.hairline), lineWidth: selected ? 2 : 0.75))
                Text(preset.name).font(t.ui(11.5, selected ? .semibold : nil)).foregroundStyle(t.text).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(preset.name) preset")
    }
}

/// Font family picker (System + installed families).
struct FontPicker: View {
    @Binding var selection: String
    var monospacedOnly: Bool

    private var families: [String] {
        if monospacedOnly {
            let names = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []
            return Array(Set(names.compactMap { NSFont(name: $0, size: 12)?.familyName })).sorted()
        }
        return NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
    }

    var body: some View {
        Picker("", selection: $selection) {
            Text("System").tag("")
            Divider()
            ForEach(families, id: \.self) { Text($0).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
        .frame(width: 200)
    }
}
