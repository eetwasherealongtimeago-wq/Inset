import Foundation
import InsetCore

/// Bookmarks, history and recent searches, stored locally as JSON in
/// ~/Library/Application Support/Inset. Never sent anywhere.
@MainActor
final class LibraryModel: ObservableObject {
    @Published private(set) var data: LibraryData
    private let store = JSONFileStore<LibraryData>(url: JSONFileStore<LibraryData>.applicationSupportURL(fileName: "library.json"))

    init() {
        data = store.load() ?? LibraryData()
    }

    var bookmarks: BookmarkList { data.bookmarks }
    var history: BrowsingHistory { data.history }
    var searches: RecentSearches { data.searches }

    private func save(delay: TimeInterval = 0.5) { store.save(data, delay: delay) }

    // MARK: Bookmarks

    func toggleBookmark(title: String, url: URL) {
        data.bookmarks.toggle(title: title, url: url)
        save()
    }

    func removeBookmark(_ id: UUID) {
        data.bookmarks.remove(id: id)
        save()
    }

    func renameBookmark(_ id: UUID, to title: String) {
        data.bookmarks.rename(id: id, to: title)
        save()
    }

    func moveBookmarks(from source: IndexSet, to destination: Int) {
        data.bookmarks.move(fromOffsets: source, toOffset: destination)
        save()
    }

    // MARK: History

    func recordVisit(url: URL, title: String, limit: Int) {
        data.history.limit = limit
        data.history.record(url: url, title: title)
        save(delay: 2)
    }

    func updateTitle(_ title: String, for url: URL) {
        data.history.updateTitle(title, for: url)
        save(delay: 2)
    }

    func removeHistoryEntry(_ id: UUID) {
        data.history.remove(id: id)
        save()
    }

    func clearHistory(since date: Date? = nil) {
        data.history.clear(since: date)
        save(delay: 0)
    }

    // MARK: Searches

    func recordSearch(_ query: String) {
        data.searches.record(query)
        save(delay: 2)
    }

    func clearSearches() {
        data.searches.clear()
        save(delay: 0)
    }

    func flush() { store.saveNow(data) }
}
