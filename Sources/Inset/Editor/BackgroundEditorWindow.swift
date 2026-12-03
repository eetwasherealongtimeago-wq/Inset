import AppKit
import Combine
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

/// The background editor's window: toolbar on top, layers on the left, the
/// canvas in the middle, the inspector on the right and the timeline below.
@MainActor
final class BackgroundEditorController: NSObject, NSWindowDelegate {
    static let shared = BackgroundEditorController()

    private var window: NSWindow?
    private(set) var editor: BackgroundEditorModel?
    private var cancellables = Set<AnyCancellable>()

    func show(isDark: Bool? = nil) {
        let theme = ThemeManager.shared
        let model: BackgroundEditorModel
        if let e = editor {
            model = e
            if let isDark { e.editingDark = isDark }
        } else {
            model = BackgroundEditorModel(settings: SettingsStore.shared, isDark: isDark ?? theme.isDark)
            editor = model
        }
        let w = window ?? makeWindow(model)
        window = w
        w.appearance = theme.nsAppearance
        NSApp.activate(ignoringOtherApps: true)
        if !w.isVisible { w.center() }
        w.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(_ model: BackgroundEditorModel) -> NSWindow {
        let demo = ProcessInfo.processInfo.environment["INSET_DEMO"] != nil
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: demo ? 860 : 820),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Background Editor"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 1040, height: 640)
        w.collectionBehavior = [.fullScreenPrimary, .moveToActiveSpace]
        w.delegate = self
        if !demo { w.setFrameAutosaveName("InsetBackgroundEditor") }
        let root = BackgroundEditorRoot()
            .environmentObject(model)
            .environmentObject(SettingsStore.shared)
            .environmentObject(ThemeManager.shared)
        w.contentView = NSHostingView(rootView: root)
        ThemeManager.shared.$tokens.sink { [weak w] _ in
            Task { @MainActor in w?.appearance = ThemeManager.shared.nsAppearance }
        }.store(in: &cancellables)
        return w
    }

    func windowWillClose(_ notification: Notification) {
        editor?.pause()
    }
}

struct BackgroundEditorRoot: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @EnvironmentObject var theme: ThemeManager

    var body: some View {
        let t = theme.tokens
        VStack(spacing: 0) {
            EditorToolbar()
            Divider()
            HStack(spacing: 0) {
                EditorLayersPanel()
                    .frame(width: 236)
                Divider()
                EditorCanvas()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                EditorInspector()
                    .frame(width: 318)
            }
            Divider()
            EditorTimeline()
                .frame(height: 196)
        }
        .background(t.isDark ? Color(white: 0.11) : Color(white: 0.955))
        .environment(\.tokens, t)
        .environment(\.colorScheme, t.isDark ? .dark : .light)
        .tint(t.accent)
        // Window-wide shortcuts.
        .background {
            Group {
                Button("") { editor.undo() }.keyboardShortcut("z", modifiers: .command)
                Button("") { editor.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
                Button("") { editor.duplicateSelection() }.keyboardShortcut("d", modifiers: .command)
                Button("") { editor.deleteSelection() }.keyboardShortcut(.delete, modifiers: .command)
                Button("") { editor.togglePlay() }.keyboardShortcut(.return, modifiers: .command)
                Button("") { editor.zoom = nil }.keyboardShortcut("0", modifiers: .command)
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Toolbar

struct EditorToolbar: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t

    var body: some View {
        HStack(spacing: 10) {
            Color.clear.frame(width: 64)   // traffic lights
            VStack(alignment: .leading, spacing: 0) {
                Text(editor.background.name).font(t.ui(13, .semibold)).foregroundStyle(t.text).lineLimit(1)
                Text("Background Editor").font(t.caption).foregroundStyle(t.textTertiary)
            }
            .frame(minWidth: 120, alignment: .leading)

            Picker("", selection: $editor.editingDark) {
                Text("Light").tag(false)
                Text("Dark").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("Light and dark appearance each have their own background")

            Divider().frame(height: 22)
            AddLayerMenu()
            ToolbarIconButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", disabled: !editor.canUndo) { editor.undo() }
            ToolbarIconButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", disabled: !editor.canRedo) { editor.redo() }

            Spacer()

            ToolbarIconButton(symbol: editor.isPlaying ? "pause.fill" : "play.fill",
                              help: editor.isPlaying ? "Pause (⌘↩)" : "Play the timeline (⌘↩)") { editor.togglePlay() }
            Text(timeString(editor.time) + " / " + timeString(editor.duration))
                .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(t.textSecondary)
                .frame(width: 104)

            Divider().frame(height: 22)
            Menu {
                Button("Fit to Window") { editor.zoom = nil }
                Divider()
                ForEach([0.25, 0.5, 0.75, 1.0, 1.5, 2.0], id: \.self) { z in
                    Button("\(Int(z * 100))%") { editor.zoom = z }
                }
            } label: {
                Text(editor.zoom.map { "\(Int($0 * 100))%" } ?? "Fit").font(t.ui(12)).frame(width: 40)
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help("Zoom (⌘0 fits)")
            Toggle(isOn: $editor.showGuides) { Image(systemName: "rectangle.dashed") }
                .toggleStyle(.button).help("Show the panel's search field and centre guides")

            Divider().frame(height: 22)
            LibraryMenu()
        }
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(t.isDark ? Color(white: 0.14) : Color(white: 0.985))
    }
}

func timeString(_ t: Double) -> String {
    let s = max(t, 0)
    return String(format: "%d:%05.2f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60))
}

struct ToolbarIconButton: View {
    let symbol: String
    let help: String
    var disabled = false
    let action: () -> Void
    @Environment(\.tokens) private var t
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering && !disabled ? t.fillHover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(disabled ? t.textTertiary : t.text)
        .disabled(disabled)
        .help(help)
        .onHover { hovering = $0 }
    }
}

struct AddLayerMenu: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t

    var body: some View {
        Menu {
            Button { editor.chooseMedia(video: false) } label: { Label("Photo…", systemImage: LayerKind.image.symbol) }
            Button { editor.chooseMedia(video: true) } label: { Label("Video…", systemImage: LayerKind.video.symbol) }
            Divider()
            Menu {
                ForEach(ShapeKind.allCases) { k in
                    Button { editor.addLayer(.shape, shape: k) } label: { Label(k.title, systemImage: k.symbol) }
                }
            } label: { Label("Shape", systemImage: LayerKind.shape.symbol) }
            Button { editor.addLayer(.text) } label: { Label("Text", systemImage: LayerKind.text.symbol) }
            Divider()
            ForEach([LayerKind.gradient, .color, .blobs, .noise, .glass]) { kind in
                Button { editor.addLayer(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
            }
        } label: {
            Label("Add Layer", systemImage: "plus")
        }
        .fixedSize()
        .help("Add a layer above the selected one")
    }
}

struct LibraryMenu: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @EnvironmentObject var settings: SettingsStore
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        Menu {
            Button("Rename…") { newName = editor.background.name; renaming = true }
            Button("Save to Library") { saveToLibrary() }
            Button("Export…") { export() }
            Button("Import…") { importFiles() }
            Divider()
            Button("Use for \(editor.editingDark ? "Light" : "Dark") Appearance Too") { editor.copyToOtherAppearance() }
            let saved = settings.config.appearance.savedBackgrounds
            if !saved.isEmpty {
                Divider()
                Menu("Open from Library") {
                    ForEach(saved) { bg in
                        Button(bg.name) {
                            var copy = bg
                            copy.id = UUID().uuidString
                            editor.replace(with: copy)
                        }
                    }
                }
            }
        } label: {
            Label("Library", systemImage: "square.stack")
        }
        .fixedSize()
        .sheet(isPresented: $renaming) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename Background").font(.headline)
                TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 260)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = false }.keyboardShortcut(.cancelAction)
                    Button("Rename") {
                        let name = newName.trimmingCharacters(in: .whitespaces)
                        if !name.isEmpty { editor.edit { $0.name = name } }
                        renaming = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
        }
    }

    private func saveToLibrary() {
        var bg = editor.background
        bg.id = UUID().uuidString
        if bg.name == "My Background" || bg.name == "Custom Background" {
            bg.name = "Background \(settings.config.appearance.savedBackgrounds.count + 1)"
        }
        settings.config.appearance.savedBackgrounds.append(bg)
        editor.message = "Saved “\(bg.name)” to the library."
    }

    private func export() {
        let bg = editor.background
        guard let data = BackgroundImageStore.shared.exportBundle(bg) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(bg.name).inset-background.json"
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url); editor.message = "Exported “\(bg.name)”." } catch { editor.message = error.localizedDescription }
        }
    }

    private func importFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var imported: [CustomBackground] = []
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let bg = try? BackgroundImageStore.shared.importBundle(data) { imported.append(bg) }
        }
        guard let first = imported.first else { editor.message = "No Inset backgrounds were found in that file."; return }
        settings.config.appearance.savedBackgrounds.append(contentsOf: imported)
        var copy = first
        copy.id = UUID().uuidString
        editor.replace(with: copy)
        editor.message = "Imported \(imported.count) background\(imported.count == 1 ? "" : "s")."
    }
}
