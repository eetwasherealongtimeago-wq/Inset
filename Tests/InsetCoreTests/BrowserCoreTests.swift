import XCTest
@testable import InsetCore

final class AddressResolverTests: XCTestCase {
    let ddg = SearchEngineSpec.builtIns[0]

    private func r(_ s: String) -> String? {
        AddressResolver.resolve(s, engine: ddg, homeDirectory: "/Users/me")?.absoluteString
    }

    func testURLsWithScheme() {
        XCTAssertEqual(r("https://example.com/a?b=c"), "https://example.com/a?b=c")
        XCTAssertEqual(r("about:blank"), "about:blank")
        XCTAssertEqual(r("file:///tmp/x.html"), "file:///tmp/x.html")
    }

    func testBareHosts() {
        XCTAssertEqual(r("example.com"), "https://example.com")
        XCTAssertEqual(r("sub.example.co.uk/path?q=1"), "https://sub.example.co.uk/path?q=1")
        XCTAssertEqual(r("localhost:3000"), "http://localhost:3000")
        XCTAssertEqual(r("192.168.1.10/admin"), "http://192.168.1.10/admin")
        XCTAssertEqual(r("printer.local"), "http://printer.local")
    }

    func testSearches() {
        XCTAssertEqual(r("swift concurrency"), "https://duckduckgo.com/?q=swift%20concurrency")
        XCTAssertEqual(r("hello"), "https://duckduckgo.com/?q=hello")
        XCTAssertEqual(r("c++ & rust"), "https://duckduckgo.com/?q=c%2B%2B%20%26%20rust")
        XCTAssertEqual(r("1.5"), "https://duckduckgo.com/?q=1.5")
        XCTAssertNil(r("   "))
    }

    func testLocalPaths() {
        XCTAssertEqual(r("~/Sites/index.html"), "file:///Users/me/Sites/index.html")
        XCTAssertEqual(r("/tmp/page.html"), "file:///tmp/page.html")
    }

    func testDisplayText() {
        XCTAssertEqual(AddressResolver.displayText(for: URL(string: "https://www.apple.com/")), "apple.com")
        XCTAssertEqual(AddressResolver.displayText(for: URL(string: "http://localhost:8080/docs")), "localhost:8080/docs")
    }

    func testNormalizedKey() {
        let a = URL(string: "https://Example.com/x/#top")!
        let b = URL(string: "https://example.com/x")!
        XCTAssertEqual(AddressResolver.normalizedKey(for: a), AddressResolver.normalizedKey(for: b))
    }
}

final class LibraryTests: XCTestCase {
    func testBookmarksToggleAndDedupe() {
        var list = BookmarkList()
        let url = URL(string: "https://example.com/")!
        XCTAssertTrue(list.toggle(title: "Example", url: url))
        list.add(title: "Dup", url: URL(string: "https://example.com")!)
        XCTAssertEqual(list.items.count, 1)
        XCTAssertFalse(list.toggle(title: "Example", url: url))
        XCTAssertTrue(list.items.isEmpty)
    }

    func testHistoryMovesRevisitsToFront() {
        var h = BrowsingHistory()
        h.record(url: URL(string: "https://a.com")!, title: "A")
        h.record(url: URL(string: "https://b.com")!, title: "B")
        h.record(url: URL(string: "https://a.com/")!, title: "A again")
        XCTAssertEqual(h.entries.count, 2)
        XCTAssertEqual(h.entries[0].title, "A again")
        XCTAssertEqual(h.entries[0].visitCount, 2)
        h.record(url: URL(string: "about:blank")!, title: "")
        XCTAssertEqual(h.entries.count, 2)
    }

    func testRecentSearches() {
        var r = RecentSearches()
        r.record("swift")
        r.record("rust")
        r.record("Swift")
        XCTAssertEqual(r.queries, ["Swift", "rust"])
    }

    func testClosedTabStack() {
        var s = ClosedTabStack()
        s.push(TabSnapshot(title: "x", url: nil), index: 0)
        XCTAssertTrue(s.isEmpty)
        s.push(TabSnapshot(title: "a", url: URL(string: "https://a.com")), index: 2)
        s.push(TabSnapshot(title: "b", url: URL(string: "https://b.com")), index: 0)
        XCTAssertEqual(s.pop()?.snapshot.title, "b")
        XCTAssertEqual(s.pop()?.index, 2)
        XCTAssertNil(s.pop())
    }
}

final class SearchAssistantTests: XCTestCase {
    func context(_ lib: LibraryData, tabs: [OpenTabInfo] = [], settings: SearchAssistSettings = SearchAssistSettings(),
                 remote: [String] = []) -> SearchAssistant.Context {
        SearchAssistant.Context(library: lib, openTabs: tabs, engines: SearchEngineSpec.builtIns,
                                defaultEngine: SearchEngineSpec.builtIns[0], settings: settings, remote: remote)
    }

    func sampleLibrary() -> LibraryData {
        var lib = LibraryData()
        lib.history.record(url: URL(string: "https://github.com/apple/swift")!, title: "apple/swift")
        lib.history.record(url: URL(string: "https://github.com/")!, title: "GitHub")
        lib.history.record(url: URL(string: "https://github.com/")!, title: "GitHub")
        lib.history.record(url: URL(string: "https://news.ycombinator.com/")!, title: "Hacker News")
        lib.bookmarks.add(title: "Swift Forums", url: URL(string: "https://forums.swift.org")!)
        lib.searches.record("swift concurrency")
        return lib
    }

    func testSearchIsFirstForPlainWords() {
        let r = SearchAssistant.suggest("hacker", context: context(sampleLibrary()))
        XCTAssertEqual(r.suggestions.first?.kind, .search)
        XCTAssertTrue(r.suggestions.contains { $0.kind == .history && $0.title == "Hacker News" })
    }

    func testAddressFirstForHosts() {
        let r = SearchAssistant.suggest("example.org", context: context(LibraryData()))
        XCTAssertEqual(r.suggestions.first?.kind, .address)
        XCTAssertEqual(r.suggestions.first?.url?.absoluteString, "https://example.org")
    }

    func testInlineCompletionPrefersFrequentHosts() {
        let r = SearchAssistant.suggest("git", context: context(sampleLibrary()))
        XCTAssertEqual(r.inlineCompletion, "hub.com")
        XCTAssertEqual(r.inlineTarget?.host, "github.com")
        XCTAssertEqual(r.suggestions.first?.kind, .address)
    }

    func testInlineCompletionCanBeDisabled() {
        var s = SearchAssistSettings()
        s.inlineAutocomplete = false
        let r = SearchAssistant.suggest("git", context: context(sampleLibrary(), settings: s))
        XCTAssertNil(r.inlineCompletion)
    }

    func testOpenTabsWinOverHistoryDuplicates() {
        let tab = OpenTabInfo(id: UUID(), title: "GitHub", url: URL(string: "https://github.com/")!)
        let r = SearchAssistant.suggest("github", context: context(sampleLibrary(), tabs: [tab]))
        let matches = r.suggestions.filter { $0.url.map(AddressResolver.normalizedKey(for:)) == "https://github.com" }
        XCTAssertEqual(matches.filter { $0.kind != .address }.count, 1)
        XCTAssertTrue(r.suggestions.contains { $0.kind == .openTab })
    }

    func testCategoriesCanBeDisabled() {
        var s = SearchAssistSettings()
        s.history = false
        s.bookmarks = false
        s.recentSearches = false
        let r = SearchAssistant.suggest("swift", context: context(sampleLibrary(), settings: s))
        XCTAssertFalse(r.suggestions.contains { [.history, .bookmark, .recentSearch].contains($0.kind) })
    }

    func testAssistanceOffLeavesOnlyPrimaryRows() {
        var s = SearchAssistSettings()
        s.enabled = false
        let r = SearchAssistant.suggest("swift", context: context(sampleLibrary(), settings: s))
        XCTAssertEqual(r.suggestions.map(\.kind), [.search])
    }

    func testKeywordShortcut() {
        let r = SearchAssistant.suggest("g swift actors", context: context(LibraryData()))
        XCTAssertEqual(r.suggestions.first?.url?.host, "www.google.com")
        XCTAssertEqual(r.suggestions.first?.query, "swift actors")
    }

    func testRecentSearchesAndRemote() {
        var s = SearchAssistSettings()
        s.remote = true
        let r = SearchAssistant.suggest("swift", context: context(sampleLibrary(), settings: s, remote: ["swift ui", "swift concurrency"]))
        XCTAssertTrue(r.suggestions.contains { $0.kind == .recentSearch && $0.title == "swift concurrency" })
        XCTAssertTrue(r.suggestions.contains { $0.kind == .remote && $0.title == "swift ui" })
        XCTAssertEqual(r.suggestions.filter { $0.title == "swift concurrency" }.count, 1)
    }

    func testMaxCount() {
        var s = SearchAssistSettings()
        s.maxCount = 3
        let r = SearchAssistant.suggest("s", context: context(sampleLibrary(), settings: s))
        XCTAssertLessThanOrEqual(r.suggestions.count, 3)
    }

    func testParseRemote() {
        let data = Data(#"["sw",["swift","swiss"]]"#.utf8)
        XCTAssertEqual(SearchAssistant.parseRemoteSuggestions(data), ["swift", "swiss"])
        let ddg = Data(#"[{"phrase":"swift"},{"phrase":"swim"}]"#.utf8)
        XCTAssertEqual(SearchAssistant.parseRemoteSuggestions(ddg), ["swift", "swim"])
    }
}
