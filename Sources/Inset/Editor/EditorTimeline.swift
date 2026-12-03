import AppKit
import InsetCore
import SwiftUI

/// The keyframe timeline: a ruler to scrub, one lane per layer (front-most
/// first) and, for the selected layer, one lane per animated property.
/// Click a diamond to select it, drag it to retime, right-click for easing.
struct EditorTimeline: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t
    private let labelWidth: CGFloat = 170

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { geo in
                let laneWidth = max(geo.size.width - labelWidth - 16, 50)
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ruler(width: laneWidth)
                        ForEach(Array(editor.background.layers.reversed())) { layer in
                            lane(layer, width: laneWidth)
                            if layer.id == editor.selection {
                                ForEach(layer.tracks ?? []) { track in
                                    propertyLane(layer, track, width: laneWidth)
                                }
                            }
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        // Playhead
                        Rectangle().fill(t.accent).frame(width: 1.5)
                            .offset(x: labelWidth + 8 + x(editor.time, laneWidth) - 0.75)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .background(t.isDark ? Color(white: 0.125) : Color(white: 0.975))
    }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat {
        CGFloat(time / max(editor.duration, 0.1)) * width
    }

    private func time(at x: CGFloat, _ width: CGFloat) -> Double {
        min(max(Double(x / max(width, 1)) * editor.duration, 0), editor.duration)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Text("Timeline").font(t.ui(12, .semibold)).foregroundStyle(t.textSecondary)
            ToolbarIconButton(symbol: "backward.end.fill", help: "Go to Start") { editor.seek(0) }
            ToolbarIconButton(symbol: editor.isPlaying ? "pause.fill" : "play.fill", help: "Play / Pause (⌘↩)") { editor.togglePlay() }
            Divider().frame(height: 18)
            Text("Length").font(t.caption).foregroundStyle(t.textTertiary)
            TextField("", value: Binding(get: { editor.duration }, set: { v in editor.setTiming { $0.duration = v } }),
                      format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder).frame(width: 48).multilineTextAlignment(.trailing)
            Text("s").font(t.caption).foregroundStyle(t.textTertiary)
            Picker("", selection: Binding(get: { editor.background.timing.loop }, set: { v in editor.setTiming { $0.loop = v } })) {
                ForEach(TimelineLoop.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
            Spacer()
            if let kid = editor.selectedKeyframe, let found = editor.keyframe(kid) {
                keyframeEditor(found)
            } else if editor.selection != nil {
                Text("Click a ◆ in the inspector to animate a property.").font(t.caption).foregroundStyle(t.textTertiary)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .frame(height: 38)
    }

    @ViewBuilder
    private func keyframeEditor(_ found: (layer: BackgroundLayer, property: AnimatableProperty, key: InsetCore.Keyframe)) -> some View {
        let k = found.key
        HStack(spacing: 8) {
            Image(systemName: "diamond.fill").font(.system(size: 9)).foregroundStyle(t.accent)
            Text("\(found.property.title) at \(timeString(k.time))").font(t.caption).foregroundStyle(t.textSecondary)
            TextField("", value: Binding(get: { k.value }, set: { v in
                let r = found.property.range
                editor.updateKeyframe(k.id) { $0.value = min(max(v, r.lowerBound), r.upperBound) }
            }), format: .number.precision(.fractionLength(0...2)))
            .textFieldStyle(.roundedBorder).frame(width: 60).multilineTextAlignment(.trailing)
            .help("Value")
            Picker("", selection: Binding(get: { k.easing }, set: { v in editor.updateKeyframe(k.id) { $0.easing = v } })) {
                ForEach(KeyframeEasing.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
            .help("How the value moves towards the next keyframe")
            Button { editor.deleteKeyframe(k.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).help("Delete Keyframe")
        }
    }

    // MARK: Ruler

    private func ruler(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: labelWidth + 8)
            let d = max(editor.duration, 0.1)
            let labelEvery: Double = d <= 10 ? 1 : (d <= 30 ? 5 : 10)
            ZStack(alignment: .topLeading) {
                RulerTicks(duration: d, step: d <= 10 ? 0.5 : (d <= 30 ? 1 : 5), labelEvery: labelEvery)
                    .stroke(t.textTertiary, lineWidth: 0.75)
                ForEach(Array(stride(from: 0.0, through: d + 1e-6, by: labelEvery)), id: \.self) { s in
                    Text("\(Int(s.rounded()))s").font(.system(size: 9)).foregroundStyle(t.textTertiary)
                        .fixedSize()
                        .offset(x: min(CGFloat(s / d) * width + 2, width - 16), y: 2)
                }
            }
            .frame(width: width, height: 24)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in editor.seek(time(at: v.location.x, width)) })
            .help("Drag to scrub")
            Spacer(minLength: 8)
        }
        .background(t.fillSubtle)
    }

    // MARK: Lanes

    private func lane(_ layer: BackgroundLayer, width: CGFloat) -> some View {
        let selected = layer.id == editor.selection
        let keys = (layer.tracks ?? []).flatMap { track in track.keyframes.map { LaneKey(property: track.property, key: $0) } }
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                LayerThumbnail(layer: layer).scaleEffect(0.75).frame(width: 26, height: 20)
                Text(layer.name).font(t.ui(11.5, selected ? .medium : .regular))
                    .foregroundStyle(layer.visible ? t.text : t.textTertiary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .frame(width: labelWidth, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { editor.selection = layer.id }
            Color.clear.frame(width: 8)
            ZStack(alignment: .leading) {
                Rectangle().fill(selected ? t.accent.opacity(0.07) : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { editor.selection = layer.id }
                if !keys.isEmpty {
                    let times = keys.map(\.key.time)
                    if let a = times.min(), let b = times.max(), b > a {
                        Capsule().fill(t.accent.opacity(0.18))
                            .frame(width: x(b, width) - x(a, width), height: 6)
                            .offset(x: x(a, width))
                    }
                }
                ForEach(keys) { item in
                    KeyframeDiamond(key: item.key, layerID: layer.id, width: width, compact: true)
                        .help("\(item.property.title): \(String(format: "%.2f", item.key.value)) at \(timeString(item.key.time))")
                }
            }
            .frame(width: width, height: 26)
            Spacer(minLength: 8)
        }
        .frame(height: 28)
        .overlay(alignment: .bottom) { Rectangle().fill(t.hairline).frame(height: 0.5) }
    }

    private func propertyLane(_ layer: BackgroundLayer, _ track: InsetCore.KeyframeTrack, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(track.property.title).font(t.ui(11)).foregroundStyle(t.textSecondary)
                Spacer(minLength: 0)
                Button { editor.toggleKeyframe(track.property, layer: layer.id) } label: {
                    Image(systemName: editor.hasKeyframe(track.property, layer: layer) ? "diamond.fill" : "plus.diamond")
                        .font(.system(size: 9.5)).foregroundStyle(t.accent)
                }
                .buttonStyle(.plain)
                .help("Add or remove a keyframe at the playhead")
                Button {
                    let time = editor.time
                    editor.updateLayer(layer.id) { $0.clearTrack(track.property, keepingValueAt: time) }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(t.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Stop animating \(track.property.title) (keeps the value at the playhead)")
            }
            .padding(.leading, 34).padding(.trailing, 6)
            .frame(width: labelWidth, alignment: .leading)
            Color.clear.frame(width: 8)
            ZStack(alignment: .leading) {
                Rectangle().fill(t.accent.opacity(0.035))
                // The value curve, for a sense of the motion.
                TrackCurve(track: track, duration: editor.duration)
                    .stroke(t.accent.opacity(0.45), lineWidth: 1)
                .allowsHitTesting(false)
                ForEach(track.keyframes) { key in
                    KeyframeDiamond(key: key, layerID: layer.id, width: width, compact: false)
                }
            }
            .frame(width: width, height: 24)
            Spacer(minLength: 8)
        }
        .frame(height: 26)
        .overlay(alignment: .bottom) { Rectangle().fill(t.hairline.opacity(0.6)).frame(height: 0.5) }
    }
}

/// One keyframe. Drag to change its time (snaps to tenths of a second; hold Shift for free movement).
private struct KeyframeDiamond: View {
    @EnvironmentObject var editor: BackgroundEditorModel
    @Environment(\.tokens) private var t
    let key: InsetCore.Keyframe
    let layerID: UUID
    let width: CGFloat
    let compact: Bool
    @State private var startTime: Double?

    var body: some View {
        let selected = editor.selectedKeyframe == key.id
        let px = CGFloat(key.time / max(editor.duration, 0.1)) * width
        Image(systemName: "diamond.fill")
            .font(.system(size: compact ? 8.5 : 10.5))
            .foregroundStyle(selected ? t.accent : (compact ? t.textSecondary : t.accent.opacity(0.75)))
            .overlay(selected ? Image(systemName: "diamond").font(.system(size: compact ? 12 : 14, weight: .bold)).foregroundStyle(t.accent.opacity(0.5)) : nil)
            .frame(width: 16, height: 20)
            .contentShape(Rectangle())
            .offset(x: px - 8)
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { v in
                        if startTime == nil {
                            startTime = key.time
                            editor.selection = layerID
                            editor.selectedKeyframe = key.id
                            editor.beginGesture()
                        }
                        var tm = (startTime ?? 0) + Double(v.translation.width / max(width, 1)) * editor.duration
                        if !NSEvent.modifierFlags.contains(.shift) { tm = (tm * 10).rounded() / 10 }
                        tm = min(max(tm, 0), editor.duration)
                        editor.updateKeyframe(key.id) { $0.time = tm }
                        editor.time = tm
                    }
                    .onEnded { _ in startTime = nil; editor.endGesture() }
            )
            .simultaneousGesture(TapGesture().onEnded {
                editor.selection = layerID
                editor.selectedKeyframe = key.id
                editor.seek(key.time)
            })
            .contextMenu {
                ForEach(KeyframeEasing.allCases) { e in
                    Button { editor.updateKeyframe(key.id) { $0.easing = e } } label: {
                        if key.easing == e { Label(e.title, systemImage: "checkmark") } else { Text(e.title) }
                    }
                }
                Divider()
                Button("Delete Keyframe", role: .destructive) { editor.deleteKeyframe(key.id) }
            }
    }
}

private struct LaneKey: Identifiable {
    let property: AnimatableProperty
    let key: InsetCore.Keyframe
    var id: UUID { key.id }
}

private struct RulerTicks: Shape {
    let duration: Double
    let step: Double
    let labelEvery: Double

    func path(in rect: CGRect) -> Path {
        var p = Path()
        var s = 0.0
        while s <= duration + 1e-6 {
            let x = rect.minX + CGFloat(s / duration) * rect.width
            let major = abs((s / labelEvery).rounded() * labelEvery - s) < 1e-6
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x, y: rect.maxY - (major ? 9 : 5)))
            s += step
        }
        return p
    }
}

/// The value of one property over the timeline, scaled to the lane.
private struct TrackCurve: Shape {
    let track: InsetCore.KeyframeTrack
    let duration: Double

    func path(in rect: CGRect) -> Path {
        let values = track.keyframes.map(\.value)
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let span = max(hi - lo, 1e-6)
        var p = Path()
        let n = 80
        for i in 0...n {
            let tm = Double(i) / Double(n) * duration
            let v = track.value(at: tm) ?? 0
            let pt = CGPoint(x: rect.minX + CGFloat(i) / CGFloat(n) * rect.width,
                             y: rect.maxY - 4 - CGFloat((v - lo) / span) * (rect.height - 8))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}
