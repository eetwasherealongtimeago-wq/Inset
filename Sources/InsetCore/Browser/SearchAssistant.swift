import Foundation

public struct Suggestion: Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        /// Navigate to what was typed (it looks like an address).
        case address
        /// Search the default (or keyword) engine for what was typed.
        case search
        case openTab
        case bookmark
        case history
        case recentSearch
        /// Returned by the search engine's suggestion service.
        case remote

        public var label: String {
            switch self {
            case .address: return "Go"
            case .search: return "Search"
            case .openTab: return "Tab"
            case .bookmark: return "Bookmark"
            case .history: return "History"
            case .recentSearch: return "Recent"
            case .remote: return "Suggestion"
            }
        }
    }

    public var kind: Kind
    public var title: String
    /// Secondary text (usually the address).
    public var detail: String
    public var url: URL?
    /// For `.openTab`, the tab to switch to.
    public var tabID: UUID?
    /// For searches: the text the query will use.
    public var query: String?
    public var score: Double

    public var id: String {
        switch kind {
        case .search, .recentSearch, .remote: return "\(kind.rawValue):\(query ?? title)"
        case .openTab: return "tab:\(tabID?.uuidString ?? "")"
        default: return "\(kind.rawValue):\(url.map { AddressResolver.normalizedKey(for: $0) } ?? title)"
        }
    }

    public init(kind: Kind, title: String, detail: String = "", url: URL? = nil, tabID: UUID? = nil,
                query: String? = nil, score: Double = 0) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.url = url
        self.tabID = tabID
        self.query = query
        self.score = score
    }
}

public struct OpenTabInfo: Sendable {
    public var id: UUID
    public var title: String
    public var url: URL
    public init(id: UUID, title: String, url: URL) {
        self.id = id
        self.title = title
        self.url = url
    }
}

public struct SearchAssistResult: Sendable {
    public var suggestions: [Suggestion]
    /// Text to show selected after the caret ("git" → "hub.com").
    public var inlineCompletion: String?
    /// The full address the inline completion would navigate to.
    public var inlineTarget: URL?
}

/// Local search assistance: ranks open tabs, bookmarks, history and recent
/// searches against what is being typed. Runs entirely on the device.
public enum SearchAssistant {
    public struct Context {
        public var library: LibraryData
        public var openTabs: [OpenTabInfo]
        public var engines: [SearchEngineSpec]
        public var defaultEngine: SearchEngineSpec
        public var settings: SearchAssistSettings
        public var remote: [String]
        public var now: Date

        public init(library: LibraryData, openTabs: [OpenTabInfo], engines: [SearchEngineSpec],
                    defaultEngine: SearchEngineSpec, settings: SearchAssistSettings, remote: [String] = [], now: Date = Date()) {
            self.library = library
            self.openTabs = openTabs
            self.engines = engines
            self.defaultEngine = defaultEngine
            self.settings = settings
            self.remote = remote
            self.now = now
        }
    }

    /// Splits "g swift actors" into (Google, "swift actors") when keyword shortcuts are on.
    public static func keywordEngine(for input: String, engines: [SearchEngineSpec]) -> (SearchEngineSpec, String)? {
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(of: " ") else { return nil }
        let keyword = trimmed[..<space].lowercased()
        let rest = trimmed[space...].trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty, let engine = engines.first(where: { !$0.keyword.isEmpty && $0.keyword.lowercased() == keyword }) else {
            return nil
        }
        return (engine, rest)
    }

    public static func looksLikeAddress(_ input: String) -> Bool {
        let s = input.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, !s.contains(" ") else { return false }
        if s.contains("://") || s.hasPrefix("/") || s.hasPrefix("~/") || s.hasPrefix("about:") { return true }
        return AddressResolver.hostCandidate(s) != nil
    }

    static func stripped(_ url: URL) -> String {
        var s = url.absoluteString.lowercased()
        for p in ["https://", "http://"] where s.hasPrefix(p) { s.removeFirst(p.count) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        if s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static func matchScore(query q: String, title: String, url: URL) -> Double? {
        let u = stripped(url)
        let t = title.lowercased()
        if u.hasPrefix(q) { return 100 }
        if t.hasPrefix(q) { return 72 }
        // Word-start matches ("conc" in "swift concurrency").
        if t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { return 58 }
        if u.contains(q) { return 40 }
        if t.contains(q) { return 32 }
        // All words present somewhere.
        let words = q.split(separator: " ")
        if words.count > 1 && words.allSatisfy({ t.contains($0) || u.contains($0) }) { return 26 }
        return nil
    }

    public static func suggest(_ rawInput: String, context c: Context) -> SearchAssistResult {
        let input = rawInput.trimmingCharacters(in: .whitespaces)
        let q = input.lowercased()
        guard !q.isEmpty else { return SearchAssistResult(suggestions: [], inlineCompletion: nil, inlineTarget: nil) }
        let s = c.settings

        var primary: [Suggestion] = []
        var engine = c.defaultEngine
        var query = input
        if s.keywordShortcuts, let (e, rest) = keywordEngine(for: input, engines: c.engines) {
            engine = e
            query = rest
        }
        let isAddress = looksLikeAddress(input)
        if isAddress, let url = AddressResolver.resolve(input, engine: engine) {
            primary.append(Suggestion(kind: .address, title: AddressResolver.displayText(for: url), detail: url.absoluteString,
                                      url: url, score: 1_000))
        }
        if let url = engine.searchURL(for: query) {
            primary.append(Suggestion(kind: .search, title: query, detail: engine.name, url: url, query: query,
                                      score: isAddress ? 500 : 1_000))
        }

        guard s.enabled else {
            return SearchAssistResult(suggestions: primary, inlineCompletion: nil, inlineTarget: nil)
        }

        var ranked: [String: Suggestion] = [:]
        func offer(_ sug: Suggestion) {
            let key = sug.url.map { AddressResolver.normalizedKey(for: $0) } ?? sug.id
            if var existing = ranked[key] {
                // Merge duplicates: keep the more useful kind, add some of the score.
                if priority(sug.kind) > priority(existing.kind) {
                    var replaced = sug
                    replaced.score += existing.score * 0.4
                    ranked[key] = replaced
                } else {
                    existing.score += sug.score * 0.4
                    ranked[key] = existing
                }
            } else {
                ranked[key] = sug
            }
        }

        if s.openTabs {
            for tab in c.openTabs {
                guard let m = matchScore(query: q, title: tab.title, url: tab.url) else { continue }
                offer(Suggestion(kind: .openTab, title: tab.title.isEmpty ? AddressResolver.displayText(for: tab.url) : tab.title,
                                 detail: AddressResolver.displayText(for: tab.url), url: tab.url, tabID: tab.id, score: m + 30))
            }
        }
        if s.bookmarks {
            for b in c.library.bookmarks.items {
                guard let m = matchScore(query: q, title: b.title, url: b.url) else { continue }
                offer(Suggestion(kind: .bookmark, title: b.title, detail: AddressResolver.displayText(for: b.url), url: b.url, score: m + 25))
            }
        }
        if s.history {
            for e in c.library.history.entries.prefix(3_000) {
                guard let m = matchScore(query: q, title: e.title, url: e.url) else { continue }
                let days = c.now.timeIntervalSince(e.lastVisited) / 86_400
                let score = m + min(Double(e.visitCount), 40) * 0.9 + max(0, 18 - days)
                offer(Suggestion(kind: .history, title: e.title.isEmpty ? AddressResolver.displayText(for: e.url) : e.title,
                                 detail: AddressResolver.displayText(for: e.url), url: e.url, score: score))
            }
        }
        if s.recentSearches {
            for (i, r) in c.library.searches.queries.enumerated() where r.lowercased().hasPrefix(q) && r.lowercased() != q {
                offer(Suggestion(kind: .recentSearch, title: r, detail: engine.name, url: engine.searchURL(for: r),
                                 query: r, score: 60 - Double(i)))
            }
        }
        if s.remote {
            for (i, r) in c.remote.enumerated() where r.lowercased() != q {
                if ranked.values.contains(where: { $0.query?.lowercased() == r.lowercased() }) { continue }
                offer(Suggestion(kind: .remote, title: r, detail: engine.name, url: engine.searchURL(for: r),
                                 query: r, score: 35 - Double(i)))
            }
        }

        let primaryKeys = Set(primary.compactMap { $0.url.map(AddressResolver.normalizedKey(for:)) })
        let others = ranked.filter { !primaryKeys.contains($0.key) }.values.sorted {
            $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title
        }

        // Inline completion: the best host (or URL prefix) that starts with what was typed.
        var inline: String?
        var inlineTarget: URL?
        if s.inlineAutocomplete && s.domainCompletion && !q.contains(" ") {
            let candidates = (s.bookmarks ? c.library.bookmarks.items.map { ($0.url, 30) } : [])
                + (s.history ? c.library.history.entries.prefix(2_000).map { ($0.url, $0.visitCount) } : [])
            var best: (String, URL, Int)?
            for (url, weight) in candidates {
                guard let host = url.host?.lowercased() else { continue }
                let h = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                if h.hasPrefix(q) && h != q {
                    if best == nil || weight > best!.2 || (weight == best!.2 && h.count < best!.0.count) {
                        best = (h, URL(string: "\(url.scheme ?? "https")://\(host)")!, weight)
                    }
                }
            }
            if let best {
                inline = String(best.0.dropFirst(q.count))
                inlineTarget = best.1
            }
        }

        var result = primary
        if let inlineTarget, let first = result.first, first.kind == .search {
            // When completing a domain, going there becomes the first suggestion.
            result.insert(Suggestion(kind: .address, title: AddressResolver.displayText(for: inlineTarget),
                                     detail: inlineTarget.absoluteString, url: inlineTarget, score: 1_100), at: 0)
        }
        let room = max(s.maxCount - result.count, 0)
        result += others.prefix(room)
        // Final de-duplication by id.
        var seen = Set<String>()
        result = result.filter { seen.insert($0.id).inserted }
        return SearchAssistResult(suggestions: result, inlineCompletion: inline, inlineTarget: inlineTarget)
    }

    static func priority(_ k: Suggestion.Kind) -> Int {
        switch k {
        case .openTab: return 5
        case .bookmark: return 4
        case .history: return 3
        case .recentSearch: return 2
        case .remote: return 1
        case .address, .search: return 6
        }
    }

    /// Parses an OpenSearch suggestion response (["query", ["a", "b", …], …]).
    public static func parseRemoteSuggestions(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let arr = json as? [Any], arr.count >= 2, let list = arr[1] as? [String] { return Array(list.prefix(8)) }
        if let arr = json as? [[String: Any]] { return arr.compactMap { $0["phrase"] as? String }.prefix(8).map { $0 } }
        return []
    }
}
