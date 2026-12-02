import AppKit
import InsetCore
import SwiftUI

/// Bookmarks, history and downloads in one slide-out panel.
struct LibraryPanel: View {
    let pane: LibraryPane
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(LibraryPane.allCases) { p in
                    Button {
                        browser.libraryPane = p
                        query = ""
                    } label: {
                        Text(p.title)
                            .font(t.ui(12, p == pane ? .semibold : .regular))
                            .foregroundStyle(p == pane ? t.text : t.textSecondary)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p == pane ? t.fillHover : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                IconButton(symbol: "xmark", help: "Close", size: 24) { browser.libraryPane = nil }
            }
            .padding(8)
            if pane != .downloads {
                SearchBox(placeholder: "Search \(pane.title.lowercased())", text: $query)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
            }
            Rectangle().fill(t.hairline).frame(height: 0.5)
            switch pane {
            case .bookmarks: BookmarksList(query: query)
            case .history: HistoryList(query: query)
            case .downloads: DownloadsList()
            }
        }
        .elevated(radius: 14)
    }
}

private struct LibraryRow: View {
    @Environment(\.tokens) private var t
    let title: String
    let detail: String
    let host: String
    var trailing: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                SiteBadge(host: host, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(t.ui(12.5)).foregroundStyle(t.text).lineLimit(1)
                    Text(detail).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if !trailing.isEmpty {
                    Text(trailing).font(t.caption).foregroundStyle(t.textTertiary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? t.fillHover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct EmptyNote: View {
    @Environment(\.tokens) private var t
    let text: String
    var body: some View {
        Text(text).font(t.small).foregroundStyle(t.textTertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(30)
    }
}

struct BookmarksList: View {
    @EnvironmentObject var browser: BrowserModel
    let query: String
    @State private var renaming: UUID?
    @State private var newName = ""

    var body: some View {
        let q = query.lowercased()
        let items = browser.library.bookmarks.items.filter {
            q.isEmpty || $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q)
        }
        if items.isEmpty {
            EmptyNote(text: q.isEmpty ? "No bookmarks" : "No matches")
        } else {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(items) { b in
                        LibraryRow(title: b.title, detail: AddressResolver.displayText(for: b.url), host: b.url.host ?? "") {
                            browser.open(b.url, inNewTab: NSEvent.modifierFlags.contains(.command))
                        }
                        .contextMenu {
                            Button("Open in New Tab") { browser.open(b.url, inNewTab: true) }
                            Button("Rename…") { renaming = b.id; newName = b.title }
                            Button("Copy Address") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(b.url.absoluteString, forType: .string)
                            }
                            Divider()
                            Button("Delete") { browser.library.removeBookmark(b.id) }
                        }
                    }
                }
                .padding(6)
            }
            .sheet(isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Rename Bookmark").font(.headline)
                    TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 260)
                    HStack {
                        Spacer()
                        Button("Cancel") { renaming = nil }.keyboardShortcut(.cancelAction)
                        Button("Rename") {
                            if let id = renaming { browser.library.renameBookmark(id, to: newName) }
                            renaming = nil
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(18)
            }
        }
    }
}

struct HistoryList: View {
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t
    let query: String

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.doesRelativeDateFormatting = true
        return f
    }()

    var body: some View {
        let entries = Array(browser.library.history.search(query).prefix(400))
        if entries.isEmpty {
            EmptyNote(text: query.isEmpty ? "No history" : "No matches")
        } else {
            let groups = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.lastVisited) }
            let days = groups.keys.sorted(by: >)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1, pinnedViews: [.sectionHeaders]) {
                    ForEach(days, id: \.self) { d in
                        Section {
                            ForEach(groups[d] ?? []) { e in
                                LibraryRow(title: e.title.isEmpty ? (e.url.host ?? e.url.absoluteString) : e.title,
                                           detail: AddressResolver.displayText(for: e.url), host: e.url.host ?? "",
                                           trailing: Self.time.string(from: e.lastVisited)) {
                                    browser.open(e.url, inNewTab: NSEvent.modifierFlags.contains(.command))
                                }
                                .contextMenu {
                                    Button("Open in New Tab") { browser.open(e.url, inNewTab: true) }
                                    Button("Remove from History") { browser.library.removeHistoryEntry(e.id) }
                                }
                            }
                        } header: {
                            Text(Self.day.string(from: d))
                                .font(t.ui(11, .semibold)).foregroundStyle(t.textSecondary)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(t.elevated)
                        }
                    }
                }
                .padding(6)
            }
            HStack {
                Menu("Clear History") {
                    Button("Last Hour") { browser.library.clearHistory(since: Date().addingTimeInterval(-3600)) }
                    Button("Today") { browser.library.clearHistory(since: Calendar.current.startOfDay(for: Date())) }
                    Button("All History") { browser.library.clearHistory() }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .font(t.small)
                Spacer()
            }
            .padding(8)
        }
    }
}

struct DownloadsList: View {
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t

    var body: some View {
        let items = browser.downloads.items
        if items.isEmpty {
            EmptyNote(text: "No downloads")
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(items) { item in DownloadRow(item: item) }
                }
                .padding(6)
            }
            HStack {
                Text(browser.downloads.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1).truncationMode(.middle)
                Spacer()
                TextButton(title: "Clear") { browser.downloads.clearFinished() }
            }
            .padding(8)
        }
    }
}

struct DownloadRow: View {
    @ObservedObject var item: DownloadItem
    @EnvironmentObject var browser: BrowserModel
    @Environment(\.tokens) private var t

    private var status: String {
        switch item.state {
        case .preparing: return "Starting…"
        case .downloading:
            let f = ByteCountFormatter()
            let got = f.string(fromByteCount: item.receivedBytes)
            return item.expectedBytes > 0 ? "\(got) of \(f.string(fromByteCount: item.expectedBytes))" : got
        case .finished: return item.destination?.deletingLastPathComponent().lastPathComponent ?? "Done"
        case .failed(let m): return m
        case .cancelled: return "Cancelled"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.state == .finished ? "doc" : "arrow.down.circle")
                .font(.system(size: 15)).foregroundStyle(item.isActive ? t.accent : t.textSecondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName).font(t.ui(12.5)).foregroundStyle(t.text).lineLimit(1).truncationMode(.middle)
                if item.isActive {
                    ProgressView(value: max(min(item.progress, 1), 0)).progressViewStyle(.linear).tint(t.accent)
                }
                Text(status).font(t.caption).foregroundStyle(t.textTertiary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.isActive {
                IconButton(symbol: "xmark.circle", help: "Cancel", size: 24) { browser.downloads.cancel(item) }
            } else if item.state == .finished {
                IconButton(symbol: "magnifyingglass", help: "Show in Finder", size: 24) { browser.downloads.reveal(item) }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(t.fillSubtle))
        .contextMenu {
            if item.state == .finished {
                Button("Open") { browser.downloads.open(item) }
                Button("Show in Finder") { browser.downloads.reveal(item) }
            }
            if item.isActive { Button("Cancel") { browser.downloads.cancel(item) } }
            Button("Remove from List") { browser.downloads.remove(item) }
        }
    }
}

/// Vertical tab sidebar with search.
struct VerticalTabList: View {
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @State private var query = ""

    var body: some View {
        VStack(spacing: 6) {
            WindowDragArea().frame(height: 8)
            if browser.tabs.count > 6 {
                SearchBox(placeholder: "Search tabs", text: $query).padding(.horizontal, 6)
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(browser.tabs.filter { query.isEmpty || $0.displayTitle.lowercased().contains(query.lowercased()) || $0.host.contains(query.lowercased()) }) { tab in
                        VerticalTabRow(tab: tab, selected: tab.id == browser.selected?.id)
                            .contextMenu { BrowserTabMenu(id: tab.id) }
                    }
                }
                .padding(.horizontal, 6)
            }
            Button {
                browser.newTab(focusAddress: true)
            } label: {
                Label("New Tab", systemImage: "plus").font(t.ui(12)).foregroundStyle(t.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 6)
        }
        .glass(.tabBar, cornerRadius: 0)
        .overlay(alignment: .trailing) { Rectangle().fill(t.hairline).frame(width: 0.5) }
    }
}

private struct VerticalTabRow: View {
    @ObservedObject var tab: BrowserTab
    let selected: Bool
    @EnvironmentObject var browser: BrowserModel
    @EnvironmentObject var model: AppModel
    @Environment(\.tokens) private var t
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                if tab.isPrivate { Image(systemName: "eye.slash").font(.system(size: 10)) }
                else if tab.showsNewTabPage { Image(systemName: "magnifyingglass").font(.system(size: 10)) }
                else { SiteBadge(host: tab.host, size: 15) }
                if tab.isLoading { LoadingRing().frame(width: 19, height: 19) }
            }
            .foregroundStyle(t.textTertiary)
            .frame(width: 18)
            Text(tab.displayTitle).font(t.ui(12, selected ? .medium : nil))
                .foregroundStyle(selected ? t.selectionText : t.textSecondary).lineLimit(1)
            Spacer(minLength: 2)
            if hovering {
                Button { browser.close(tab) } label: {
                    Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(t.textSecondary)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
            } else if tab.pinned {
                Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(t.textTertiary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: t.controlRadius, style: .continuous)
            .fill(selected ? t.selectionFill() : (hovering ? t.fillSubtle : .clear)))
        .contentShape(Rectangle())
        .onTapGesture { browser.select(tab); model.focusActiveSection() }
        .onHover { hovering = $0 }
    }
}
