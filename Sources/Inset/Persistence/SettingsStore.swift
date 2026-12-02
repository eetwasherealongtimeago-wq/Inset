import AppKit
import Combine
import InsetCore
import SwiftUI

/// The single source of truth for user settings. Every change is saved
/// (debounced, off the main thread) to ~/Library/Application Support/Inset/settings.json.
@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var config: InsetConfiguration {
        didSet {
            guard config != oldValue else { return }
            var c = config
            let notes = c.enforceReachability()
            if !notes.isEmpty {
                config = c
                lastNotice = notes.joined(separator: " ")
                return
            }
            scheduleSave()
        }
    }
    /// A message explaining an automatic correction (shown in Settings).
    @Published var lastNotice: String?

    let fileURL: URL
    private var saveWork: DispatchWorkItem?
    private let saveQueue = DispatchQueue(label: "inset.settings.save", qos: .utility)

    private init() {
        fileURL = JSONFileStore<InsetConfiguration>.applicationSupportURL(fileName: "settings.json")
        if let data = try? Data(contentsOf: fileURL), let c = try? InsetConfiguration.load(from: data) {
            config = c
        } else {
            config = InsetConfiguration()
        }
        if let override = ProcessInfo.processInfo.environment["INSET_APPEARANCE"],
           let mode = AppearanceMode(rawValue: override) {
            config.appearance.mode = mode
        }
    }

    func update(_ body: (inout InsetConfiguration) -> Void) {
        var c = config
        body(&c)
        config = c
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let snapshot = config
        let url = fileURL
        let work = DispatchWorkItem {
            guard let data = try? ConfigCoder.encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        saveWork = work
        saveQueue.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        if let data = try? ConfigCoder.encode(config) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Export / import

    func exportConfiguration() -> Data? { try? ConfigCoder.encode(config) }

    func importConfiguration(_ data: Data) throws {
        config = try InsetConfiguration.load(from: data)
    }

    func reset(_ category: InsetConfiguration.Category) {
        update { $0.reset(category) }
    }

    func resetAll() {
        let keepSetup = config.general.hasCompletedSetup
        var c = InsetConfiguration()
        c.general.hasCompletedSetup = keepSetup
        config = c
    }
}

/// Small persisted interface state (not user settings): last section, tabs, sessions.
@MainActor
final class SessionStore {
    static let shared = SessionStore()
    private let store = JSONFileStore<SessionState>(url: JSONFileStore<SessionState>.applicationSupportURL(fileName: "session.json"))
    private(set) var state: SessionState

    private init() {
        state = store.load() ?? SessionState()
    }

    func update(_ body: (inout SessionState) -> Void) {
        body(&state)
        store.save(state, delay: 1.0)
    }

    func flush() { store.saveNow(state) }
}
