import AppKit
import InsetCore
import SwiftUI

/// The new-tab page: the ambient background (drawn behind the whole panel and
/// left uncovered here), a centred search field and optional shortcuts.
/// Nothing else.
struct NewTabPage: View {
    @ObservedObject var tab: BrowserTab
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var model: AppModel
    @ObservedObject private var updates = UpdateChecker.shared
    @Environment(\.tokens) private var t
    @Environment(\.layout) private var layout
    @State private var editing = false
    @State private var addingShortcut = false

    private var nt: NewTabSettings { settings.config.browser.newTab }

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * CGFloat(nt.widthFraction), CGFloat(nt.maxWidth), geo.size.width - 32)
            let fieldHeight = CGFloat(nt.height) * t.scale
            VStack(spacing: 0) {
                Spacer().frame(height: max((geo.size.height - fieldHeight) * CGFloat(nt.verticalPosition), 12))
                if nt.searchField {
                    VStack(spacing: 8) {
                        searchField(height: fieldHeight)
                        if !browser.suggestions.isEmpty && browser.suggestionOwner == .newTab {
                            SuggestionList()
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        } else if nt.showShortcuts && (!nt.shortcuts.isEmpty) {
                            ShortcutsView(shortcuts: nt.shortcuts, layout: nt.shortcutLayout, width: width)
                                .padding(.top, 14)
                                .transition(.opacity)
                        }
                    }
                    .frame(width: max(width, 200))
                    .animation(t.quick, value: browser.suggestions.isEmpty)
                } else if nt.showShortcuts && !nt.shortcuts.isEmpty {
                    ShortcutsView(shortcuts: nt.shortcuts, layout: nt.shortcutLayout, width: width)
                }
                Spacer(minLength: 0)
                if updates.notice != nil {
                    UpdateNotice()
                        .padding(.bottom, 16)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(maxWidth: .infinity)
        }
        .background(newTabBackdrop)
        .contentShape(Rectangle())
        .contextMenu {
            if nt.showShortcuts { Button("Add Shortcut…") { addingShortcut = true } }
            Button("Customize New Tab Page…") { model.openSettings(category: .browser) }
            Button("Appearance…") { model.openSettings(category: .appearance) }
        }
        .sheet(isPresented: $addingShortcut) {
            AddShortcutSheet { title, url in
                settings.config.browser.newTab.shortcuts.append(WebShortcut(title: title, url: url))
            }
            .environment(\.tokens, t)
        }
    }

    /// The new-tab surface can tint the ambient background (it is clear by default).
    private var newTabBackdrop: some View {
        let s = t.surface(.newTab)
        return (s.tint ?? t.profile.material.baseColor).color.opacity(s.fillOpacity)
    }

    private func searchField(height: CGFloat) -> some View {
        let style = t.surface(.searchField)
        let radius = min(CGFloat(style.cornerRadius), height / 2)
        return HStack(spacing: 10) {
            Image(systemName: tab.isPrivate ? "eye.slash" : "magnifyingglass")
                .font(.system(size: 14 * t.scale, weight: .medium))
                .foregroundStyle(t.textTertiary)
            CommandTextField(
                text: $browser.fieldText,
                placeholder: tab.isPrivate ? "Search privately or enter URL" : "Search or enter URL",
                font: t.uiNSFont(15),
                textColor: t.profile.colors.textPrimary.nsColor,
                placeholderColor: t.profile.colors.textSecondary.nsColor.withAlphaComponent(0.8),
                focusRequest: browser.newTabFocusRequest,
                inlineCompletion: { browser.inlineCompletion(for: $0) },
                onMove: { browser.moveHighlight($0) },
                onSubmit: { mods in browser.submit(browser.fieldText, modifiers: mods) },
                onCancel: {
                    if !browser.suggestions.isEmpty { browser.dismissSuggestions(); return true }
                    return false
                },
                onFocusChange: { focused in
                    editing = focused
                    if !focused { browser.dismissSuggestions() }
                },
                onUserEdit: { text in browser.updateSuggestions(for: text, owner: .newTab) }
            )
            .frame(height: 22)
        }
        .padding(.horizontal, 16)
        .frame(height: height)
        .glass(.searchField, cornerRadius: radius, shadow: true)
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(t.accent.opacity(editing ? 0.5 : 0), lineWidth: 1.2)
        )
        .animation(t.quick, value: editing)
    }
}

struct ShortcutsView: View {
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    let shortcuts: [WebShortcut]
    let layout: ShortcutLayout
    let width: CGFloat

    var body: some View {
        let columns = layout == .grid ? max(Int(width / 92), 2) : shortcuts.count
        let rows = stride(from: 0, to: shortcuts.count, by: max(columns, 1)).map {
            Array(shortcuts[$0..<min($0 + max(columns, 1), shortcuts.count)])
        }
        VStack(spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 10) {
                    ForEach(row) { s in ShortcutTile(shortcut: s) }
                }
            }
        }
    }
}

struct ShortcutTile: View {
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.tokens) private var t
    let shortcut: WebShortcut
    @State private var hovering = false

    var body: some View {
        Button {
            browser.open(shortcut.url, inNewTab: NSEvent.modifierFlags.contains(.command))
        } label: {
            VStack(spacing: 6) {
                SiteBadge(host: shortcut.url.host ?? shortcut.title, size: 30)
                Text(shortcut.title).font(t.ui(11)).foregroundStyle(t.textSecondary).lineLimit(1)
            }
            .frame(width: 76, height: 70)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? t.fillHover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help(t.tooltips ? shortcut.url.absoluteString : "")
        .contextMenu {
            Button("Open in New Tab") { browser.open(shortcut.url, inNewTab: true) }
            Button("Remove") { settings.config.browser.newTab.shortcuts.removeAll { $0.id == shortcut.id } }
        }
    }
}

struct AddShortcutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tokens) private var t
    @State private var title = ""
    @State private var address = ""
    let onAdd: (String, URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add Shortcut").font(t.ui(14, .semibold))
            TextField("Name", text: $title).textFieldStyle(.roundedBorder)
            TextField("Address", text: $address).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    if let url = AddressResolver.resolve(address, engine: SettingsStore.shared.config.browser.defaultEngine) {
                        onAdd(title.isEmpty ? (url.host ?? address) : title, url)
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 320)
    }
}

/// The compact dropdown of search suggestions, shared by both search fields.
struct SuggestionList: View {
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t

    var body: some View {
        VStack(spacing: 1) {
            ForEach(Array(browser.suggestions.enumerated()), id: \.element.id) { i, s in
                SuggestionRow(suggestion: s, highlighted: i == browser.highlighted)
                    .onTapGesture { browser.choose(s, newTab: NSEvent.modifierFlags.contains(.command)) }
                    .onHover { if $0 { browser.highlighted = i } }
            }
        }
        .padding(5)
        .elevated(radius: 12)
    }
}

struct SuggestionRow: View {
    @Environment(\.tokens) private var t
    let suggestion: Suggestion
    let highlighted: Bool

    private var symbol: String {
        switch suggestion.kind {
        case .address: return "arrow.up.right"
        case .search, .remote: return "magnifyingglass"
        case .openTab: return "square.on.square"
        case .bookmark: return "bookmark"
        case .history: return "clock"
        case .recentSearch: return "clock.arrow.circlepath"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(highlighted ? t.accent : t.textTertiary)
                .frame(width: 16)
            Text(suggestion.title).font(t.ui(12.5)).foregroundStyle(t.text).lineLimit(1)
            if !suggestion.detail.isEmpty && suggestion.detail != suggestion.title {
                Text(suggestion.kind == .search || suggestion.kind == .remote || suggestion.kind == .recentSearch
                     ? "— \(suggestion.detail)" : suggestion.detail)
                    .font(t.ui(11.5)).foregroundStyle(t.textTertiary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if suggestion.kind == .openTab || suggestion.kind == .bookmark {
                Text(suggestion.kind.label)
                    .font(t.ui(10, .medium))
                    .foregroundStyle(t.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(t.fillSubtle))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(highlighted ? t.selectionFill() : .clear))
        .contentShape(Rectangle())
    }
}

struct FindBar: View {
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t
    @State private var focus = 1

    var body: some View {
        HStack(spacing: 4) {
            CommandTextField(text: $browser.findQuery, placeholder: "Find in page",
                             font: t.uiNSFont(12.5), textColor: t.profile.colors.textPrimary.nsColor,
                             placeholderColor: t.profile.colors.textSecondary.nsColor,
                             focusRequest: focus,
                             onSubmit: { mods in browser.find(browser.findQuery, backwards: mods.contains(.shift)) },
                             onCancel: { browser.closeFind(); return true })
                .frame(width: 150, height: 18)
                .onChange(of: browser.findQuery) { q in browser.find(q) }
            if browser.findNoMatch && !browser.findQuery.isEmpty {
                Text("No matches").font(t.caption).foregroundStyle(t.danger)
            }
            IconButton(symbol: "chevron.up", help: "Previous", size: 22) { browser.find(browser.findQuery, backwards: true) }
            IconButton(symbol: "chevron.down", help: "Next", size: 22) { browser.find(browser.findQuery) }
            IconButton(symbol: "xmark", help: "Done", size: 22) { browser.closeFind() }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 32)
        .elevated(radius: 10)
        .onAppear { focus += 1 }
    }
}

/// A quiet note at the bottom of the new tab page when a newer Inset is out.
struct UpdateNotice: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var updates = UpdateChecker.shared
    @Environment(\.tokens) private var t

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 14)).foregroundStyle(t.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Inset \(updates.availableVersion) is available").font(t.ui(12.5, .medium)).foregroundStyle(t.text)
                Text("You have \(Lifecycle.version)").font(t.caption).foregroundStyle(t.textTertiary)
            }
            Spacer(minLength: 6)
            Button("Later") { withAnimation(t.quick) { updates.snooze() } }
                .buttonStyle(.plain).font(t.ui(12)).foregroundStyle(t.textSecondary)
            Button {
                updates.runUpdate(model: model)
            } label: {
                Text("Update").font(t.ui(12, .semibold)).foregroundStyle(t.onAccent)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Capsule().fill(t.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(t.elevated.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(t.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(t.isDark ? 0.3 : 0.08), radius: 12, y: 4)
        .padding(.horizontal, 16)
    }
}
