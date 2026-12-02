import Foundation

public struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public var created: Date

    public init(id: UUID = UUID(), title: String, url: URL, created: Date = Date()) {
        self.id = id
        self.title = title
        self.url = url
        self.created = created
    }
}

public struct HistoryEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public var lastVisited: Date
    public var visitCount: Int

    public init(id: UUID = UUID(), title: String, url: URL, lastVisited: Date = Date(), visitCount: Int = 1) {
        self.id = id
        self.title = title
        self.url = url
        self.lastVisited = lastVisited
        self.visitCount = visitCount
    }
}

public struct BookmarkList: Codable, Equatable, Sendable {
    public private(set) var items: [Bookmark] = []

    public init(items: [Bookmark] = []) { self.items = items }

    public func contains(_ url: URL) -> Bool {
        let key = AddressResolver.normalizedKey(for: url)
        return items.contains { AddressResolver.normalizedKey(for: $0.url) == key }
    }

    public mutating func add(title: String, url: URL) {
        guard !contains(url) else { return }
        items.insert(Bookmark(title: title.isEmpty ? (url.host ?? url.absoluteString) : title, url: url), at: 0)
    }

    public mutating func remove(_ url: URL) {
        let key = AddressResolver.normalizedKey(for: url)
        items.removeAll { AddressResolver.normalizedKey(for: $0.url) == key }
    }

    public mutating func remove(id: UUID) {
        items.removeAll { $0.id == id }
    }

    public mutating func rename(id: UUID, to title: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].title = title
    }

    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().map { items[$0] }
        var remaining = items
        for i in source.sorted(by: >) { remaining.remove(at: i) }
        let insertAt = destination - source.filter { $0 < destination }.count
        remaining.insert(contentsOf: moving, at: max(0, min(insertAt, remaining.count)))
        items = remaining
    }

    /// Adds the bookmark if absent, removes it otherwise. Returns the new state.
    @discardableResult
    public mutating func toggle(title: String, url: URL) -> Bool {
        if contains(url) { remove(url); return false }
        add(title: title, url: url)
        return true
    }
}

public struct BrowsingHistory: Codable, Equatable, Sendable {
    public private(set) var entries: [HistoryEntry] = []   // most recent first
    public var limit: Int

    public init(entries: [HistoryEntry] = [], limit: Int = 5_000) {
        self.entries = entries
        self.limit = limit
    }

    public mutating func record(url: URL, title: String, at date: Date = Date()) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else { return }
        let key = AddressResolver.normalizedKey(for: url)
        if let i = entries.firstIndex(where: { AddressResolver.normalizedKey(for: $0.url) == key }) {
            var e = entries.remove(at: i)
            e.lastVisited = date
            e.visitCount += 1
            if !title.isEmpty { e.title = title }
            e.url = url
            entries.insert(e, at: 0)
        } else {
            entries.insert(HistoryEntry(title: title, url: url, lastVisited: date), at: 0)
            if entries.count > limit { entries.removeLast(entries.count - limit) }
        }
    }

    public mutating func updateTitle(_ title: String, for url: URL) {
        guard !title.isEmpty else { return }
        let key = AddressResolver.normalizedKey(for: url)
        if let i = entries.firstIndex(where: { AddressResolver.normalizedKey(for: $0.url) == key }) {
            entries[i].title = title
        }
    }

    public mutating func remove(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    public mutating func clear(since date: Date? = nil) {
        if let date { entries.removeAll { $0.lastVisited >= date } } else { entries.removeAll() }
    }

    public func search(_ query: String) -> [HistoryEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter {
            $0.title.lowercased().contains(q) || $0.url.absoluteString.lowercased().contains(q)
        }
    }
}

public struct RecentSearches: Codable, Equatable, Sendable {
    public private(set) var queries: [String] = []   // most recent first
    public var limit = 50

    public init(queries: [String] = []) { self.queries = queries }

    public mutating func record(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        queries.removeAll { $0.caseInsensitiveCompare(q) == .orderedSame }
        queries.insert(q, at: 0)
        if queries.count > limit { queries.removeLast(queries.count - limit) }
    }

    public mutating func clear() { queries.removeAll() }
}

/// Everything the browser library persists in one file.
public struct LibraryData: Codable, Equatable, Sendable {
    public var bookmarks = BookmarkList()
    public var history = BrowsingHistory()
    public var searches = RecentSearches()
    public init() {}
}

/// A tab as stored for session restoration (private tabs are never stored).
public struct TabSnapshot: Codable, Equatable, Sendable {
    public var title: String
    public var url: URL?
    public var pinned: Bool
    public var zoom: Double
    public init(title: String, url: URL?, pinned: Bool = false, zoom: Double = 1) {
        self.title = title
        self.url = url
        self.pinned = pinned
        self.zoom = zoom
    }
}

public struct TerminalSessionSnapshot: Codable, Equatable, Sendable {
    public var name: String?
    public var directory: String?
    public init(name: String?, directory: String?) {
        self.name = name
        self.directory = directory
    }
}

/// Interface state restored at the next launch (separate from settings).
public struct SessionState: Codable, Equatable, Sendable {
    public var section: AppSection = .browser
    public var tabs: [TabSnapshot] = []
    public var selectedTab = 0
    public var terminals: [TerminalSessionSnapshot] = []
    public var selectedTerminal = 0
    public var focusMode = false
    public init() {}
}

/// Bounded stack of recently closed tabs.
public struct ClosedTabStack: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public var snapshot: TabSnapshot
        public var index: Int
    }
    public private(set) var entries: [Entry] = []
    public var limit = 25
    public init() {}

    public mutating func push(_ snapshot: TabSnapshot, index: Int) {
        guard snapshot.url != nil else { return }
        entries.append(Entry(snapshot: snapshot, index: index))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
    }

    public mutating func pop() -> Entry? { entries.popLast() }
    public var isEmpty: Bool { entries.isEmpty }
    public var recent: [Entry] { entries.reversed() }
}
