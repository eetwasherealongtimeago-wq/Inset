import AppKit
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

/// Layer stack, front-most first. Drag rows to reorder.
struct EditorLayersPanel: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t
    @State private var renaming: UUID?
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Layers").font(t.ui(12, .semibold)).foregroundStyle(t.textSecondary)
                Spacer()
                Text("\(editor.background.layers.count)").font(t.caption).foregroundStyle(t.textTertiary)
            }
            .padding(.horizontal, 12).frame(height: 32)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(editor.background.layers.reversed())) { layer in
                        row(layer)
                    }
                    if editor.background.layers.isEmpty {
                        Text("No layers yet. Use Add Layer above.").font(t.small).foregroundStyle(t.textTertiary)
                            .padding(16)
                    }
                }
                .padding(.horizontal, 6)
            }
            Divider()
            HStack(spacing: 2) {
                ToolbarIconButton(symbol: "plus.square.on.square", help: "Duplicate (⌘D)", disabled: editor.selection == nil) {
                    editor.duplicateSelection()
                }
                ToolbarIconButton(symbol: "trash", help: "Delete (⌘⌫)", disabled: editor.selection == nil) {
                    editor.deleteSelection()
                }
                Spacer()
                ToolbarIconButton(symbol: "arrow.up", help: "Bring Forward", disabled: editor.selection == nil) {
                    if let id = editor.selection { editor.move(id, by: 1) }
                }
                ToolbarIconButton(symbol: "arrow.down", help: "Send Backward", disabled: editor.selection == nil) {
                    if let id = editor.selection { editor.move(id, by: -1) }
                }
            }
            .padding(.horizontal, 6).frame(height: 36)
        }
    }

    @ViewBuilder
    private func row(_ layer: BackgroundLayer) -> some View {
        let selected = layer.id == editor.selection
        HStack(spacing: 8) {
            LayerThumbnail(layer: layer)
            if renaming == layer.id {
                TextField("Name", text: $draft, onCommit: {
                    let name = draft.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { editor.updateLayer(layer.id) { $0.name = name } }
                    renaming = nil
                })
                .textFieldStyle(.roundedBorder).controlSize(.small)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(layer.name).font(t.ui(12.5, selected ? .medium : .regular))
                        .foregroundStyle(layer.visible ? t.text : t.textTertiary).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(detail(layer)).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1)
                        if layer.hasKeyframes { Image(systemName: "diamond.fill").font(.system(size: 7)).foregroundStyle(t.accent) }
                        if layer.isInteractive { Image(systemName: "cursorarrow.motionlines").font(.system(size: 8)).foregroundStyle(t.textTertiary) }
                        if layer.animation.motion != .none { Image(systemName: "wind").font(.system(size: 8)).foregroundStyle(t.textTertiary) }
                    }
                }
            }
            Spacer(minLength: 0)
            Button { editor.toggleLocked(layer.id) } label: {
                Image(systemName: layer.isLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 10)).frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(layer.isLocked ? t.text : t.textTertiary.opacity(0.6))
            .help(layer.isLocked ? "Unlock" : "Lock (can't be selected or moved on the canvas)")
            Button { editor.toggleVisible(layer.id) } label: {
                Image(systemName: layer.visible ? "eye" : "eye.slash")
                    .font(.system(size: 10.5)).frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .foregroundStyle(layer.visible ? t.textSecondary : t.textTertiary)
            .help(layer.visible ? "Hide" : "Show")
        }
        .padding(.horizontal, 6)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(selected ? t.selectionFill() : .clear))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { draft = layer.name; renaming = layer.id }
        .onTapGesture { editor.selection = layer.id }
        .onDrag { NSItemProvider(object: layer.id.uuidString as NSString) }
        .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
            providers.first?.loadObject(ofClass: NSString.self) { obj, _ in
                guard let s = obj as? String, let id = UUID(uuidString: s) else { return }
                // Dropping onto a row puts the dragged layer just in front of it.
                Task { @MainActor in
                    guard id != layer.id else { return }
                    editor.move(id, before: layer.id)
                    editor.move(id, by: 1)
                }
            }
            return true
        }
        .contextMenu {
            Button("Rename") { draft = layer.name; renaming = layer.id }
            Button("Duplicate") { editor.selection = layer.id; editor.duplicateSelection() }
            Button(layer.isLocked ? "Unlock" : "Lock") { editor.toggleLocked(layer.id) }
            Button(layer.visible ? "Hide" : "Show") { editor.toggleVisible(layer.id) }
            Divider()
            Button("Bring to Front") { editor.edit { bg in
                if let i = bg.layers.firstIndex(where: { $0.id == layer.id }) { let l = bg.layers.remove(at: i); bg.layers.append(l) }
            } }
            Button("Send to Back") { editor.edit { bg in
                if let i = bg.layers.firstIndex(where: { $0.id == layer.id }) { let l = bg.layers.remove(at: i); bg.layers.insert(l, at: 0) }
            } }
            Divider()
            Button("Delete", role: .destructive) { editor.selection = layer.id; editor.deleteSelection() }
        }
    }

    private func detail(_ layer: BackgroundLayer) -> String {
        var parts = [layer.kind.title]
        if layer.blend != .normal { parts.append(layer.blend.title) }
        if layer.opacity < 0.99 { parts.append("\(Int(layer.opacity * 100))%") }
        return parts.joined(separator: " · ")
    }
}

/// A small preview of what a layer contains.
struct LayerThumbnail: View {
    let layer: BackgroundLayer
    @ObservedObject private var store = BackgroundImageStore.shared
    @Environment(\.tokens) private var t

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Group {
            switch layer.kind {
            case .color: shape.fill(layer.color.color)
            case .gradient:
                shape.fill(LinearGradient(colors: layer.gradient.sortedStops.map { $0.color.color }, startPoint: .leading, endPoint: .trailing))
            case .image:
                if let id = layer.image?.assetID, let img = store.image(for: id) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    shape.fill(t.fillSubtle)
                }
            case .video:
                ZStack {
                    if let id = layer.video?.assetID, let img = store.poster(for: id) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        shape.fill(Color.black.opacity(0.6))
                    }
                    Image(systemName: "play.fill").font(.system(size: 8)).foregroundStyle(.white).shadow(radius: 1)
                }
            case .blobs:
                HStack(spacing: -4) {
                    ForEach(Array((layer.blobs?.blobs ?? []).prefix(3).enumerated()), id: \.offset) { _, b in
                        Circle().fill(b.color.color).frame(width: 12, height: 12)
                    }
                }
            case .shape:
                let s = layer.shape ?? ShapeSpec()
                ZStack {
                    shape.fill(t.fillSubtle)
                    InsetShape(kind: s.shape, cornerRadius: s.cornerRadius, sides: s.sides, innerRadius: s.innerRadius)
                        .fill(s.fill == .gradient ? (s.gradient.sortedStops.first?.color.color ?? s.color.color) : s.color.color)
                        .frame(width: 16, height: 16)
                }
            case .text:
                ZStack {
                    shape.fill(t.fillSubtle)
                    Text("Aa").font(.system(size: 11, weight: .semibold, design: (layer.text?.font ?? .system).swiftUI))
                        .foregroundStyle(t.text)
                }
            default:
                ZStack {
                    shape.fill(t.fillSubtle)
                    Image(systemName: layer.kind.symbol).font(.system(size: 11)).foregroundStyle(t.textSecondary)
                }
            }
        }
        .frame(width: 34, height: 26)
        .clipShape(shape)
        .overlay(shape.strokeBorder(t.hairline, lineWidth: 0.5))
    }
}
