import AppKit
import InsetCore
import SwiftUI

/// The thin section switcher. Two sections only, so it stays narrow.
struct SectionRail: View {
    enum Axis { case vertical, horizontal }
    let axis: Axis
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var terminals: TerminalManager
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t

    var body: some View {
        let s = t.surface(.navigation)
        Group {
            if axis == .vertical {
                VStack(spacing: t.gap) {
                    WindowDragArea().frame(height: 12)
                    sectionButtons
                    WindowDragArea()
                    secondaryButtons
                }
                .padding(.vertical, t.pad)
                .frame(width: t.buttonSize + 12)
            } else {
                HStack(spacing: t.gap) {
                    sectionButtons
                    WindowDragArea()
                    secondaryButtons
                }
                .padding(.horizontal, t.pad)
                .frame(height: t.buttonSize + 8)
            }
        }
        .background((s.tint ?? t.profile.material.baseColor).color.opacity(s.fillOpacity))
    }

    @ViewBuilder private var sectionButtons: some View {
        RailButton(symbol: "globe", title: "Browser", selected: model.section == .browser,
                   badge: browser.downloads.activeCount > 0, shortcut: .showBrowser) {
            withAnimation(t.snappy) { model.section = .browser }
        }
        RailButton(symbol: "terminal", title: "Terminal", selected: model.section == .terminal,
                   badge: terminals.hasUnseenOutput && model.section != .terminal, shortcut: .showTerminal) {
            withAnimation(t.snappy) { model.section = .terminal }
        }
    }

    @ViewBuilder private var secondaryButtons: some View {
        PanelMenuButton()
        IconButton(symbol: "slider.horizontal.3", help: "Settings", shortcut: .openSettings) {
            model.openSettings()
        }
    }
}

struct RailButton: View {
    @Environment(\.tokens) private var t
    let symbol: String
    let title: String
    let selected: Bool
    var badge = false
    var shortcut: ShortcutAction?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: t.iconSize, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? (t.profile.colors.selectionStyle == .filled ? t.onAccent : t.accent)
                                     : (hovering ? t.text : t.textSecondary))
                    .frame(width: t.buttonSize, height: t.buttonSize)
                    .background(
                        RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
                            .fill(selected ? t.selectionFill() : (hovering ? t.fillHover : .clear))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
                            .strokeBorder(selected ? t.selectionStroke : .clear, lineWidth: 1)
                    )
                if badge {
                    Circle().fill(t.accent).frame(width: 6, height: 6).offset(x: -3, y: 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(t.quick, value: hovering)
        .animation(t.snappy, value: selected)
        .help(t.tooltips ? tooltip : "")
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var tooltip: String {
        if let shortcut, let c = SettingsStore.shared.config.shortcuts.combo(for: shortcut) { return "\(title)  \(c.display)" }
        return title
    }
}

/// Secondary panel controls, kept out of the way in one menu.
struct PanelMenuButton: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t

    var body: some View {
        Menu {
            Button("Collapse") { model.perform(.collapsePanel) }
            Button("Hide") { model.perform(.hidePanel) }
            Divider()
            Toggle("Focus Mode", isOn: Binding(get: { model.focusMode }, set: { _ in model.perform(.toggleFocusMode) }))
            Toggle("Always on Top", isOn: $settings.config.panel.alwaysOnTop)
            if settings.config.interface.commandPalette {
                Button("Command Palette") { model.perform(.commandPalette) }
            }
            Divider()
            Menu("Dock Panel") {
                ForEach(DockEdge.allCases) { edge in
                    Button {
                        settings.config.panel.dock = edge
                    } label: {
                        if settings.config.panel.dock == edge { Label(edge.title, systemImage: "checkmark") } else { Text(edge.title) }
                    }
                }
            }
            Menu("Appearance") {
                ForEach(AppearanceMode.allCases) { mode in
                    Button {
                        settings.config.appearance.mode = mode
                    } label: {
                        if settings.config.appearance.mode == mode { Label(mode.title, systemImage: "checkmark") } else { Text(mode.title) }
                    }
                }
            }
            Divider()
            Button("Settings…") { model.openSettings() }
            Divider()
            Button("Quit Inset") { NSApp.terminate(nil) }
            Button("Force Quit Inset") { (NSApp.delegate as? AppDelegate)?.forceQuit() }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: t.iconSize * 0.95, weight: .medium))
                .foregroundStyle(t.textSecondary)
                .frame(width: t.buttonSize, height: t.buttonSize)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(t.tooltips ? "More" : "")
    }
}
