import AppKit
import Combine
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

/// The document behind the background editor: the background being edited,
/// selection, playhead, undo history. Every change is written straight to
/// settings, so the panel shows it live.
@MainActor
final class BackgroundEditorModel: ObservableObject {
    let settings: SettingsStore
    let store = BackgroundImageStore.shared

    @Published private(set) var background: CustomBackground
    @Published var editingDark: Bool {
        didSet { if editingDark != oldValue { reload(); selection = background.layers.last?.id; selectedKeyframe = nil } }
    }
    @Published var selection: UUID? {
        didSet { if selection != oldValue { selectedKeyframe = nil } }
    }
    @Published var selectedKeyframe: UUID?
    /// Playhead, seconds.
    @Published var time: Double = 0
    @Published private(set) var isPlaying = false
    /// nil = fit the window; otherwise points per panel point.
    @Published var zoom: Double?
    @Published var showGuides = true
    @Published var message: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private var undoStack: [CustomBackground] = []
    private var redoStack: [CustomBackground] = []
    private var lastUndoPush = Date.distantPast
    private var inGesture = false
    private var playTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(settings: SettingsStore, isDark: Bool) {
        self.settings = settings
        self.editingDark = isDark
        let profile = isDark ? settings.config.appearance.dark : settings.config.appearance.light
        background = profile.background ?? CustomBackground.starter(from: profile)
        selection = background.layers.last?.id
        if profile.background == nil { commit() }

        // Follow changes made elsewhere (Settings, theme import, presets).
        settings.$config
            .map { [weak self] c -> CustomBackground? in
                guard let self else { return nil }
                return self.editingDark ? c.appearance.dark.background : c.appearance.light.background
            }
            .removeDuplicates()
            .sink { [weak self] incoming in
                Task { @MainActor in
                    guard let self, let incoming, incoming != self.background else { return }
                    self.background = incoming
                    if let s = self.selection, !incoming.layers.contains(where: { $0.id == s }) { self.selection = incoming.layers.last?.id }
                }
            }
            .store(in: &cancellables)
    }

    var profile: ThemeProfile { editingDark ? settings.config.appearance.dark : settings.config.appearance.light }
    var isApplied: Bool { profile.background != nil }

    var selectedLayer: BackgroundLayer? { background.layers.first { $0.id == selection } }
    var selectedIndex: Int? { background.layers.firstIndex { $0.id == selection } }
    var duration: Double { background.timing.duration }

    // MARK: Editing

    /// Applies a change. Rapid changes (slider drags) collapse into one undo step.
    func edit(_ body: (inout CustomBackground) -> Void) {
        var bg = background
        body(&bg)
        guard bg != background else { return }
        if !inGesture && Date().timeIntervalSince(lastUndoPush) > 0.6 { pushUndo() }
        background = bg
        commit()
    }

    func updateLayer(_ id: UUID?, _ body: (inout BackgroundLayer) -> Void) {
        guard let id else { return }
        edit { bg in
            if let i = bg.layers.firstIndex(where: { $0.id == id }) { body(&bg.layers[i]) }
        }
    }

    /// A binding to one layer, for inspector controls.
    func layerBinding(_ id: UUID) -> Binding<BackgroundLayer> {
        Binding(
            get: { [weak self] in self?.background.layers.first { $0.id == id } ?? BackgroundLayer(kind: .color) },
            set: { [weak self] new in self?.updateLayer(id) { $0 = new } }
        )
    }

    /// The value of an animatable property at the playhead; setting it keys it when it's keyframed.
    func valueBinding(_ p: AnimatableProperty, layer id: UUID) -> Binding<Double> {
        Binding(
            get: { [weak self] in
                guard let self, let l = self.background.layers.first(where: { $0.id == id }) else { return 0 }
                return l.value(p, at: self.time)
            },
            set: { [weak self] v in
                guard let self else { return }
                let t = self.time
                self.updateLayer(id) { $0.setValue(p, v, at: t) }
            }
        )
    }

    func beginGesture() {
        guard !inGesture else { return }
        pushUndo()
        inGesture = true
    }

    func endGesture() { inGesture = false }

    private func pushUndo() {
        undoStack.append(background)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        lastUndoPush = Date()
        canUndo = true
        canRedo = false
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(background)
        background = prev
        lastUndoPush = .distantPast
        fixSelection()
        commit()
        canUndo = !undoStack.isEmpty
        canRedo = true
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(background)
        background = next
        lastUndoPush = .distantPast
        fixSelection()
        commit()
        canUndo = true
        canRedo = !redoStack.isEmpty
    }

    private func fixSelection() {
        if let s = selection, !background.layers.contains(where: { $0.id == s }) { selection = background.layers.last?.id }
    }

    private func commit() {
        let bg = background
        let dark = editingDark
        settings.update { c in
            if dark { c.appearance.dark.background = bg } else { c.appearance.light.background = bg }
            c.appearance.presetID = nil
        }
    }

    private func reload() {
        let profile = self.profile
        background = profile.background ?? CustomBackground.starter(from: profile)
        undoStack.removeAll()
        redoStack.removeAll()
        canUndo = false
        canRedo = false
        if profile.background == nil { commit() }
    }

    /// Replaces the whole background (library, import), undoably.
    func replace(with bg: CustomBackground) {
        edit { $0 = bg }
        selection = bg.layers.last?.id
    }

    func copyToOtherAppearance() {
        let bg = background
        let dark = editingDark
        settings.update { c in
            if dark { c.appearance.light.background = bg } else { c.appearance.dark.background = bg }
        }
        message = "Copied to the \(dark ? "light" : "dark") appearance."
    }

    // MARK: Layers

    func addLayer(_ kind: LayerKind, shape: ShapeKind? = nil) {
        let p = profile
        var layer = BackgroundLayer(kind: kind)
        switch kind {
        case .color:
            layer.color = p.material.baseColor
        case .gradient:
            layer.gradient = GradientSpec(stops: [GradientStop(position: 0, color: p.colors.accent),
                                                  GradientStop(position: 1, color: p.material.baseColor)])
            layer.opacity = 0.8
        case .blobs:
            var b = p.ambient
            b.enabled = true
            layer.blobs = b
        case .noise:
            layer.blend = .overlay
            layer.grain = 0.3
        case .glass:
            layer.glassTint = p.material.glassTint.with(alpha: 1)
            layer.glassStrength = 0.4
        case .shape:
            let k = shape ?? .ellipse
            layer.name = k.title
            layer.shape = ShapeSpec(shape: k, width: k == .rectangle ? 0.6 : 0.42, height: k == .rectangle ? 0.34 : 0.42,
                                    sides: k == .star ? 5 : 6, color: p.colors.accent, glowColor: p.colors.accent)
            layer.placement = LayerPlacement()
        case .text:
            layer.text = TextSpec(text: "Hello", color: p.colors.textPrimary)
            layer.placement = LayerPlacement(y: -0.25)
        case .image, .video:
            break
        }
        insert(layer)
    }

    /// New layers go above the selection (or on top).
    private func insert(_ layer: BackgroundLayer) {
        edit { bg in
            if let s = selection, let i = bg.layers.firstIndex(where: { $0.id == s }) {
                bg.layers.insert(layer, at: i + 1)
            } else {
                bg.layers.append(layer)
            }
        }
        selection = layer.id
    }

    func duplicateSelection() {
        guard let id = selection else { return }
        var newID: UUID?
        edit { newID = $0.duplicate(id) }
        if let newID { selection = newID }
    }

    func deleteSelection() {
        guard let id = selection, let i = selectedIndex else { return }
        edit { $0.remove(id) }
        let layers = background.layers
        selection = layers.isEmpty ? nil : layers[min(max(i - 1, 0), layers.count - 1)].id
    }

    func move(_ id: UUID, by delta: Int) { edit { $0.move(id, by: delta) } }
    func move(_ id: UUID, before target: UUID) { edit { $0.move(id, before: target) } }

    func toggleVisible(_ id: UUID) { updateLayer(id) { $0.visible.toggle() } }
    func toggleLocked(_ id: UUID) { updateLayer(id) { $0.locked = !$0.isLocked } }

    // MARK: Media

    func chooseMedia(video: Bool, replacing id: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = video ? [.movie, .mpeg4Movie, .quickTimeMovie] : [.image]
        panel.allowsMultipleSelection = id == nil
        panel.message = video ? "Choose a video (it plays muted and loops)." : "Choose pictures to add as layers."
        guard panel.runModal() == .OK else { return }
        if let id, let url = panel.url {
            replaceMedia(id, with: url)
        } else {
            for url in panel.urls { addMedia(from: url) }
        }
    }

    func addMedia(from url: URL) {
        let isVideo = BackgroundImageStore.videoExtensions.contains(url.pathExtension.lowercased())
        do {
            var layer: BackgroundLayer
            if isVideo {
                let id = try store.importVideo(from: url)
                layer = BackgroundLayer(name: url.deletingPathExtension().lastPathComponent, kind: .video)
                layer.video = VideoSpec(assetID: id)
            } else {
                let id = try store.importImage(from: url)
                layer = BackgroundLayer(name: url.deletingPathExtension().lastPathComponent, kind: .image, image: ImageSpec(assetID: id))
            }
            insert(layer)
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func replaceMedia(_ layerID: UUID, with url: URL) {
        do {
            if BackgroundImageStore.videoExtensions.contains(url.pathExtension.lowercased()) {
                let id = try store.importVideo(from: url)
                updateLayer(layerID) { $0.video?.assetID = id }
            } else {
                let id = try store.importImage(from: url)
                updateLayer(layerID) { $0.image?.assetID = id }
            }
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: Keyframes

    func hasKeyframe(_ p: AnimatableProperty, layer: BackgroundLayer) -> Bool {
        layer.track(p)?.keyframe(near: time, tolerance: keyTolerance) != nil
    }

    var keyTolerance: Double { max(duration / 400, 0.02) }

    /// Adds a keyframe at the playhead, or removes the one that's there.
    func toggleKeyframe(_ p: AnimatableProperty, layer id: UUID) {
        guard let l = background.layers.first(where: { $0.id == id }) else { return }
        let t = time
        if let k = l.track(p)?.keyframe(near: t, tolerance: keyTolerance) {
            updateLayer(id) { $0.removeKeyframe(k.id) }
            if selectedKeyframe == k.id { selectedKeyframe = nil }
        } else {
            let v = l.value(p, at: t)
            var newID: UUID?
            updateLayer(id) { newID = $0.setKeyframe(p, v, at: t) }
            selectedKeyframe = newID
        }
    }

    /// Keys every transform property at the playhead.
    func keyAllTransform(layer id: UUID) {
        guard let l = background.layers.first(where: { $0.id == id }) else { return }
        let t = time
        updateLayer(id) { layer in
            for p in [AnimatableProperty.positionX, .positionY, .scale, .rotation, .opacity] {
                layer.setKeyframe(p, l.value(p, at: t), at: t)
            }
        }
    }

    func keyframe(_ id: UUID) -> (layer: BackgroundLayer, property: AnimatableProperty, key: InsetCore.Keyframe)? {
        for l in background.layers {
            for track in l.tracks ?? [] {
                if let k = track.keyframes.first(where: { $0.id == id }) { return (l, track.property, k) }
            }
        }
        return nil
    }

    func updateKeyframe(_ id: UUID, _ body: (inout InsetCore.Keyframe) -> Void) {
        guard let found = keyframe(id) else { return }
        updateLayer(found.layer.id) { $0.updateKeyframe(id, body) }
    }

    func deleteKeyframe(_ id: UUID) {
        guard let found = keyframe(id) else { return }
        updateLayer(found.layer.id) { $0.removeKeyframe(id) }
        if selectedKeyframe == id { selectedKeyframe = nil }
    }

    func setTiming(_ body: (inout BackgroundTimeline) -> Void) {
        edit { bg in
            var t = bg.timing
            body(&t)
            t.duration = min(max(t.duration, 1), 120)
            bg.timeline = t
        }
        time = min(time, duration)
    }

    // MARK: Playback

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard !isPlaying else { return }
        if time >= duration - 0.01 && background.timing.loop == .once { time = 0 }
        isPlaying = true
        let startClock = Date().addingTimeInterval(-time)
        playTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let elapsed = Date().timeIntervalSince(startClock)
                let timing = self.background.timing
                self.time = timing.localTime(elapsed)
                if timing.loop == .once && elapsed >= timing.duration { self.pause(); return }
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
    }

    func pause() {
        playTask?.cancel()
        playTask = nil
        isPlaying = false
    }

    func seek(_ t: Double) {
        if isPlaying { pause() }
        time = min(max(t, 0), duration)
    }
}
