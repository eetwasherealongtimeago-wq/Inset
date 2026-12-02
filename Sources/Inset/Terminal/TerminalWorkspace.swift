import AppKit
import InsetCore
import SwiftUI

/// The terminal section: a compact session strip and the terminal itself.
/// No extra toolbars and no startup text.
struct TerminalWorkspace: View {
    @EnvironmentObject var terminals: TerminalManager
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout

    var body: some View {
        let margin: CGFloat = layout.focus ? 0 : CGFloat(settings.config.browser.contentMargin)
        VStack(spacing: 0) {
            if !layout.focus {
                TabStrip(
                    tabs: terminals.tabs.map { tab in
                        TabItemModel(id: tab.id, title: tab.title, host: "", isLoading: false,
                                     badge: tab.hasUnseenOutput && settings.config.terminal.statusIndicators,
                                     monospaced: true,
                                     symbol: !tab.isRunning ? "xmark.octagon" : (tab.panes.count > 1 ? "rectangle.split.2x1" : "terminal"))
                    },
                    selectedID: terminals.selected?.id,
                    onSelect: { id in
                        if let tab = terminals.tabs.first(where: { $0.id == id }) { terminals.select(tab); model.focusActiveSection() }
                    },
                    onClose: { id in if let tab = terminals.tabs.first(where: { $0.id == id }) { terminals.requestClose(tab) } },
                    onNew: { terminals.newSession(); model.focusActiveSection() },
                    onMove: { terminals.moveTab($0, before: $1) },
                    contextMenu: { id in TerminalTabMenu(id: id) }
                )
                .padding(.horizontal, t.pad)
                .padding(.vertical, t.pad * 0.75)
            }
            ZStack(alignment: .topTrailing) {
                if let tab = terminals.selected {
                    PaneLayout(tab: tab)
                } else {
                    Color.clear
                }
                if terminals.searchVisible {
                    TerminalSearchBar()
                        .padding(10)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let id = terminals.renamingTabID, let tab = terminals.tabs.first(where: { $0.id == id }) {
                    RenameBar(tab: tab).padding(10)
                }
            }
            .animation(t.quick, value: terminals.searchVisible)
            .padding(.horizontal, margin)
            .padding(.bottom, margin)
            .padding(.top, layout.focus ? 0 : 0)
        }
        .onAppear { if model.section == .terminal { terminals.ensureSession() } }
    }
}

struct TerminalTabMenu: View {
    @EnvironmentObject var terminals: TerminalManager
    let id: UUID
    var body: some View {
        if let tab = terminals.tabs.first(where: { $0.id == id }) {
            Button("Rename…") { terminals.renamingTabID = tab.id }
            Button("Duplicate") { terminals.duplicate(tab) }
            Button("Split Right") { terminals.select(tab); terminals.split(.horizontal) }
            Button("Split Down") { terminals.select(tab); terminals.split(.vertical) }
            Divider()
            Button("Clear Scrollback") { tab.focused.clear() }
            Button("Close") { terminals.requestClose(tab) }
        }
    }
}

/// One or more panes of a terminal tab, side by side or stacked.
struct PaneLayout: View {
    @ObservedObject var tab: TerminalTab
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout

    var body: some View {
        let style = t.surface(.terminal)
        let radius = layout.focus ? 0 : CGFloat(style.cornerRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if tab.axis == .horizontal {
                HStack(spacing: 1) { panes }
            } else {
                VStack(spacing: 1) { panes }
            }
        }
        .background(t.hairline)
        .clipShape(shape)
        .overlay(shape.strokeBorder((t.isDark ? Color.white : Color.black).opacity(style.borderOpacity), lineWidth: layout.focus ? 0 : 0.75))
    }

    private var panes: some View {
        ForEach(tab.panes) { session in
            HostedView(view: session.view, visible: model.section == .terminal)
                .overlay(
                    Rectangle().strokeBorder(t.accent.opacity(tab.panes.count > 1 && session.id == tab.focusedPaneID ? 0.45 : 0), lineWidth: 1)
                        .allowsHitTesting(false)
                )
        }
    }
}

struct TerminalSearchBar: View {
    @EnvironmentObject var terminals: TerminalManager
    @Environment(\.tokens) private var t
    @State private var focus = 1

    var body: some View {
        HStack(spacing: 4) {
            CommandTextField(text: $terminals.searchQuery, placeholder: "Find in terminal",
                             font: t.uiNSFont(12.5), textColor: t.profile.colors.textPrimary.nsColor,
                             placeholderColor: t.profile.colors.textSecondary.nsColor,
                             focusRequest: focus,
                             onSubmit: { mods in terminals.nextMatch(mods.contains(.shift) ? 1 : -1) },
                             onCancel: { terminals.closeSearch(); return true })
                .frame(width: 150, height: 18)
                .onChange(of: terminals.searchQuery) { _ in terminals.runSearch() }
            if !terminals.searchQuery.isEmpty {
                let (pos, count) = terminals.searchPosition
                Text(count == 0 ? "No matches" : "\(pos) of \(count)")
                    .font(t.caption).foregroundStyle(count == 0 ? t.danger : t.textTertiary)
                    .monospacedDigit()
            }
            IconButton(symbol: "chevron.up", help: "Previous", size: 22) { terminals.nextMatch(-1) }
            IconButton(symbol: "chevron.down", help: "Next", size: 22) { terminals.nextMatch(1) }
            IconButton(symbol: "xmark", help: "Done", size: 22) { terminals.closeSearch() }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 32)
        .elevated(radius: 10)
        .onAppear { focus += 1 }
    }
}

private struct RenameBar: View {
    @ObservedObject var tab: TerminalTab
    @EnvironmentObject var terminals: TerminalManager
    @Environment(\.tokens) private var t
    @State private var name = ""
    @State private var focus = 1

    var body: some View {
        HStack(spacing: 6) {
            Text("Name").font(t.small).foregroundStyle(t.textSecondary)
            CommandTextField(text: $name, placeholder: tab.title, font: t.uiNSFont(12.5),
                             textColor: t.profile.colors.textPrimary.nsColor,
                             placeholderColor: t.profile.colors.textSecondary.nsColor,
                             focusRequest: focus,
                             onSubmit: { _ in finish() },
                             onCancel: { terminals.renamingTabID = nil; return true })
                .frame(width: 160, height: 18)
            TextButton(title: "Rename", prominent: true) { finish() }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .elevated(radius: 10)
        .onAppear { name = tab.focused.customName ?? ""; focus += 1 }
    }

    private func finish() {
        terminals.rename(tab, to: name)
        terminals.renamingTabID = nil
        AppModel.shared?.focusActiveSection()
    }
}
