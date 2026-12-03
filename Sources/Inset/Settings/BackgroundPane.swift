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
            Text("Build your own background from layers in the editor — photos, video, shapes, text and more, with keyframe animation and pointer effects.")
                .font(t.small).foregroundStyle(t.textSecondary).fixedSize(horizontal: false, vertical: true)

            SettingsSection(title: "Source") {
                SettingRow(label: "Background", help: "“Theme” uses the animated blobs from Appearance.") {
                    Picker("", selection: Binding(
                        get: { background.wrappedValue != nil },
                        set: { useCustom in
                            if useCustom {
                                background.wrappedValue = background.wrappedValue ?? CustomBackground.starter(from: profile)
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
                    Picker("", selection: Binding(get: { isDark }, set: { editingDark = $0 })) {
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

            SettingsSection(title: "Editor", footer: "The editor has layers (photos, videos, shapes, text, gradients, blobs, grain, glass), a canvas with handles, keyframe animation on a timeline and pointer effects. Changes show in the panel as you make them.") {
                ZStack {
                    if let bg = background.wrappedValue {
                        BackgroundStackView(background: bg, material: profile.material, isDark: isDark,
                                            framesPerSecond: theme.tokens.reduceMotion ? 0 : 30, isActive: true, renderScale: 0.5)
                    } else {
                        ThemeBackdrop(profile: profile, isDark: isDark, framesPerSecond: 30, isActive: true, renderScale: 0.5)
                    }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
                .padding(12)
                .id("demo-anchor")
                RowDivider()
                HStack(spacing: 8) {
                    if let bg = background.wrappedValue {
                        Text("\(bg.layers.count) layer\(bg.layers.count == 1 ? "" : "s")\(bg.hasKeyframes ? " · animated" : "")\(bg.isInteractive ? " · interactive" : "")")
                            .font(t.small).foregroundStyle(t.textSecondary)
                    } else {
                        Text("Opening the editor starts from the theme’s look.").font(t.small).foregroundStyle(t.textSecondary)
                    }
                    Spacer()
                    Button {
                        BackgroundEditorController.shared.show(isDark: isDark)
                    } label: {
                        Label("Open Editor", systemImage: "slider.horizontal.below.square.and.square.filled")
                    }
                    .keyboardShortcut("e", modifiers: .command)
                }
                .controlSize(.regular)
                .padding(12)
            }

            librarySection
            if let message {
                Text(message).font(t.caption).foregroundStyle(t.textTertiary)
            }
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
        message = "Imported \(imported.count) background\(imported.count == 1 ? "" : "s")."
    }
}
