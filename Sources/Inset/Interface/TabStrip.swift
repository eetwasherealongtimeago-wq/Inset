import AppKit
import InsetCore
import SwiftUI
import UniformTypeIdentifiers

struct TabItemModel: Identifiable, Equatable {
    let id: UUID
    var title: String
    var host: String
    var isLoading = false
    var pinned = false
    var isPrivate = false
    var badge = false
    var monospaced = false
    var symbol: String?
}

/// Horizontal tabs. Tabs share the available width down to a minimum, then the
/// strip scrolls instead of shrinking tabs into unreadable slivers.
struct TabStrip<CM: View>: View {
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout
    let tabs: [TabItemModel]
    let selectedID: UUID?
    var compact = false
    let onSelect: (UUID) -> Void
    let onClose: (UUID) -> Void
    let onNew: () -> Void
    let onMove: (UUID, UUID) -> Void
    @ViewBuilder let contextMenu: (UUID) -> CM

    var body: some View {
        GeometryReader { geo in
            let available = geo.size.width - t.buttonSize - 8
            let pinned = tabs.filter(\.pinned).count
            let flexible = max(tabs.count - pinned, 1)
            let pinnedWidth = CGFloat(pinned) * (t.buttonSize + 4)
            let natural = (available - pinnedWidth) / CGFloat(flexible)
            let minWidth: CGFloat = compact ? t.buttonSize + 4 : (layout.compact ? 96 : 120)
            let width = compact ? minWidth : min(max(natural, minWidth), 220)
            let iconWidth = t.buttonSize + 2
            let content = tabs.reduce(CGFloat(4)) { $0 + ($1.pinned || compact ? iconWidth : width) + 3 }
            HStack(spacing: 4) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            ForEach(tabs) { tab in
                                TabPill(tab: tab, selected: tab.id == selectedID,
                                        width: tab.pinned || compact ? t.buttonSize + 2 : width,
                                        iconOnly: tab.pinned || compact,
                                        onSelect: { onSelect(tab.id) }, onClose: { onClose(tab.id) })
                                    .id(tab.id)
                                    .contextMenu { contextMenu(tab.id) }
                                    .onDrag { NSItemProvider(object: tab.id.uuidString as NSString) }
                                    .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                                        providers.first?.loadObject(ofClass: NSString.self) { obj, _ in
                                            guard let s = obj as? String, let id = UUID(uuidString: s) else { return }
                                            Task { @MainActor in onMove(id, tab.id) }
                                        }
                                        return true
                                    }
                                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                            }
                        }
                        .padding(.horizontal, 2)
                        .animation(t.snappy, value: tabs.map(\.id))
                    }
                    .onChange(of: selectedID) { id in
                        if let id { withAnimation(t.gentle) { proxy.scrollTo(id) } }
                    }
                }
                // The strip is exactly as wide as its tabs (scrolling beyond the space available).
                .frame(width: max(min(content, available), 0))
                IconButton(symbol: "plus", help: "New Tab", size: t.buttonSize - 2, action: onNew)
                WindowDragArea().frame(minWidth: 6)
            }
            .frame(height: geo.size.height)
        }
        .frame(height: t.buttonSize + 2)
    }
}

struct TabPill: View {
    @Environment(\.tokens) private var t
    let tab: TabItemModel
    let selected: Bool
    let width: CGFloat
    var iconOnly = false
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if let symbol = tab.symbol {
                    Image(systemName: symbol).font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(selected ? t.accent : t.textSecondary)
                } else if tab.isPrivate {
                    Image(systemName: "eye.slash").font(.system(size: 10, weight: .medium)).foregroundStyle(t.textSecondary)
                } else if tab.host.isEmpty {
                    Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .medium)).foregroundStyle(t.textTertiary)
                } else {
                    SiteBadge(host: tab.host, size: 14)
                }
                if tab.isLoading {
                    LoadingRing().frame(width: 18, height: 18)
                }
            }
            .frame(width: 16, height: 16)
            if !iconOnly {
                Text(tab.title)
                    .font(tab.monospaced ? .system(size: 11.5 * t.scale, design: .monospaced) : t.ui(12, selected ? .medium : nil))
                    .foregroundStyle(selected ? t.selectionText : t.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                ZStack {
                    if hovering || selected {
                        Button(action: onClose) {
                            Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(t.textSecondary)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(hovering ? t.fillHover : .clear))
                        }
                        .buttonStyle(.plain)
                        .help("Close")
                    } else if tab.badge {
                        Circle().fill(t.accent).frame(width: 5, height: 5)
                    }
                }
                .frame(width: 16)
            }
        }
        .padding(.leading, iconOnly ? 0 : 8)
        .padding(.trailing, iconOnly ? 0 : 4)
        .frame(width: width, height: t.buttonSize - 2, alignment: iconOnly ? .center : .leading)
        .background(
            RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
                .fill(selected ? t.selectionFill() : (hovering ? t.fillSubtle : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
                .strokeBorder(selected ? t.selectionStroke : .clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .animation(t.quick, value: hovering)
        .help(t.tooltips ? tab.title : "")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A thin spinning arc used as the loading indicator around a tab icon.
struct LoadingRing: View {
    @Environment(\.tokens) private var t
    @State private var spin = false
    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(t.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear {
                guard t.motionEnabled else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = true }
            }
    }
}
