import AppKit
import InsetCore
import SwiftUI

/// Visual editor for a blob's radial opacity profile.
///
/// The horizontal axis runs from the blob's centre (left) to its edge (right);
/// the vertical axis is opacity. Drag points to move them, double-click the
/// curve to add one, and use the list below for exact values.
struct GradientEditor: View {
    @Binding var profile: BlobProfile
    var color: RGBA
    @Environment(\.tokens) private var t
    @State private var selected: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                graph.frame(height: 150)
                BlobPreview(profile: profile, color: color)
                    .frame(width: 150, height: 150)
            }
            HStack(spacing: 8) {
                Button("Add Point") { addPoint() }.disabled(profile.stops.count >= BlobProfile.maxStops)
                Button("Remove Point") {
                    if let id = selected, profile.stops.count > 2 { profile.stops.removeAll { $0.id == id }; selected = nil }
                }
                .disabled(selected == nil || profile.stops.count <= 2)
                Button("Reverse") { profile = profile.reversed() }
                Spacer()
                Menu("Profile") {
                    Button("Hollow Center") { profile = .hollow }
                    Button("Soft Glow") { profile = .glow }
                    Button("Ring") { profile = .ring }
                    Button("Even") { profile = .even }
                }
                .fixedSize()
            }
            .controlSize(.small)
            stopTable
        }
    }

    private var graph: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let stops = profile.normalizedStops
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.isDark ? Color.black.opacity(0.25) : Color.white.opacity(0.6))
                // Fade zone.
                Rectangle().fill(t.accent.opacity(0.07))
                    .frame(width: max(CGFloat(profile.fadeEnd - profile.fadeStart) * w, 0), height: h)
                    .offset(x: CGFloat(profile.fadeStart) * w)
                // Grid.
                Path { p in
                    for i in 1..<4 {
                        let y = h * CGFloat(i) / 4
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y))
                        let x = w * CGFloat(i) / 4
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                    }
                }
                .stroke(t.hairline, lineWidth: 0.5)
                // Filled curve.
                curvePath(w: w, h: h, closed: true)
                    .fill(LinearGradient(colors: [color.color.opacity(0.35), color.color.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                curvePath(w: w, h: h, closed: false).stroke(color.color, lineWidth: 1.8)
                // Handles.
                ForEach(stops) { stop in
                    let x = CGFloat(stop.position) * w
                    let y = (1 - CGFloat(stop.opacity)) * h
                    Circle()
                        .fill(selected == stop.id ? t.accent : Color.white)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
                        .frame(width: 12, height: 12)
                        .position(x: x, y: y)
                        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                            selected = stop.id
                            update(stop.id, position: Double(v.location.x / w), opacity: Double(1 - v.location.y / h))
                        })
                }
                Text("centre").font(t.caption).foregroundStyle(t.textTertiary).padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                Text("edge").font(t.caption).foregroundStyle(t.textTertiary).padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { addPoint() }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
    }

    private func curvePath(w: CGFloat, h: CGFloat, closed: Bool) -> Path {
        Path { p in
            let n = 80
            for i in 0...n {
                let rho = Double(i) / Double(n)
                let pt = CGPoint(x: CGFloat(rho) * w, y: (1 - CGFloat(profile.opacity(at: min(rho, 0.9999)))) * h)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            if closed {
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }
        }
    }

    private func update(_ id: UUID, position: Double, opacity: Double) {
        guard let i = profile.stops.firstIndex(where: { $0.id == id }) else { return }
        profile.stops[i].position = min(max(position, 0), 1)
        profile.stops[i].opacity = min(max(opacity, 0), 1)
    }

    private func addPoint() {
        guard profile.stops.count < BlobProfile.maxStops else { return }
        // Insert in the widest gap.
        let s = profile.normalizedStops
        var best = (gap: 0.0, at: 0.5)
        for i in 1..<max(s.count, 1) where s.count > 1 {
            let gap = s[i].position - s[i - 1].position
            if gap > best.gap { best = (gap, (s[i].position + s[i - 1].position) / 2) }
        }
        let stop = OpacityStop(position: best.at, opacity: profile.opacity(at: best.at))
        profile.stops.append(stop)
        selected = stop.id
    }

    private var stopTable: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Position").frame(width: 120, alignment: .leading)
                Text("Opacity").frame(width: 120, alignment: .leading)
                Spacer()
            }
            .font(t.caption).foregroundStyle(t.textTertiary)
            ForEach($profile.stops) { $stop in
                HStack(spacing: 8) {
                    numberField($stop.position).frame(width: 120, alignment: .leading)
                    numberField($stop.opacity).frame(width: 120, alignment: .leading)
                    Spacer()
                    if selected == stop.id { Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(t.accent) }
                }
                .contentShape(Rectangle())
                .onTapGesture { selected = stop.id }
            }
        }
        .controlSize(.small)
    }

    private func numberField(_ value: Binding<Double>) -> some View {
        HStack(spacing: 4) {
            TextField("", value: Binding(get: { (value.wrappedValue * 100).rounded() / 100 },
                                         set: { value.wrappedValue = min(max($0, 0), 1) }),
                      format: .number.precision(.fractionLength(2)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)
            Stepper("", value: value, in: 0...1, step: 0.05).labelsHidden()
        }
    }
}

/// A single blob rendered with the CPU reference renderer, to show the profile's effect.
struct BlobPreview: View {
    let profile: BlobProfile
    let color: RGBA
    @Environment(\.tokens) private var t

    var body: some View {
        var ambient = AmbientSettings(blobs: [Blob(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
                                                  color: color, size: 0.42, x: 0.5, y: 0.5, seed: 3)],
                                      irregularity: 0.0, profile: profile)
        ambient.animated = false
        ambient.overallOpacity = 1
        ambient.gradientLighting = 0
        var material = t.profile.material
        material.matte = 0; material.frost = 0; material.glassOpacity = 0; material.grain = 0; material.reflection = 0
        material.backgroundTransparency = 0
        let profileForThumb = ThemeProfile(material: material, ambient: ambient, colors: t.profile.colors)
        return AmbientThumbnail(profile: profileForThumb, time: 0, pixelWidth: 90, pixelHeight: 90)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
    }
}
