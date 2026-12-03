import AppKit
import InsetCore

/// Checks GitHub for a newer release (about once a day, never more than the
/// settings allow) and runs the update in Inset's own terminal when asked.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    enum Status: Equatable {
        case idle, checking, upToDate, failed(String)
    }

    @Published private(set) var available: ReleaseInfo?
    @Published private(set) var status: Status = .idle
    @Published private(set) var lastChecked: Date?
    /// "Later" hides the notice until the next launch.
    @Published private(set) var snoozed = false

    static let repository = "eetwasherealongtimeago-wq/inset"
    private let defaults = UserDefaults.standard
    private var loop: Task<Void, Never>?

    private init() {
        lastChecked = defaults.object(forKey: "updates.lastChecked") as? Date
        if let demo = ProcessInfo.processInfo.environment["INSET_DEMO_UPDATE"] {
            available = ReleaseInfo(tagName: "v\(demo)", htmlURL: "https://github.com/\(Self.repository)/releases/latest",
                                    body: "A full background editor with video, shapes, text, keyframes and pointer effects.",
                                    draft: false, prerelease: false, publishedAt: nil)
        }
    }

    var skippedVersion: String? {
        get { defaults.string(forKey: "updates.skipped") }
        set { defaults.set(newValue, forKey: "updates.skipped"); objectWillChange.send() }
    }

    /// The update to tell the person about (nil when none, skipped or snoozed).
    var notice: ReleaseInfo? {
        guard let a = available, !snoozed, a.tagName != skippedVersion else { return nil }
        return a
    }

    var availableVersion: String { available?.version?.description ?? available?.tagName ?? "" }

    /// Starts the background schedule: a check shortly after launch when the last one is
    /// more than a day old, then a look every few hours whether another is due.
    func start() {
        loop?.cancel()
        guard ProcessInfo.processInfo.environment["INSET_DEMO"] == nil else { return }
        loop = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            while !Task.isCancelled {
                guard let self else { return }
                if SettingsStore.shared.config.advanced.checkForUpdates,
                   Date().timeIntervalSince(self.lastChecked ?? .distantPast) > 20 * 3600 {
                    await self.check()
                }
                try? await Task.sleep(nanoseconds: 3 * 3600 * 1_000_000_000)
            }
        }
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Inset/\(Lifecycle.version)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                status = .failed("GitHub didn't answer (\((response as? HTTPURLResponse)?.statusCode ?? 0)).")
                return
            }
            let release = try JSONDecoder().decode(ReleaseInfo.self, from: data)
            lastChecked = Date()
            defaults.set(lastChecked, forKey: "updates.lastChecked")
            if release.isNewer(than: Lifecycle.version) {
                available = release
                status = .idle
                Log.info("Update available: \(release.tagName)")
            } else {
                available = nil
                status = .upToDate
            }
        } catch {
            status = .failed("Couldn't reach GitHub. Check your connection.")
        }
    }

    func snooze() { snoozed = true }

    func skipThisVersion() {
        skippedVersion = available?.tagName
    }

    // MARK: Updating

    /// Opens a new terminal tab in the panel that explains the update and asks
    /// for confirmation. Answering "y" runs the installer, which closes Inset,
    /// replaces it and opens the new version (tabs and settings are kept).
    func runUpdate(model: AppModel) {
        let script: URL
        do {
            script = try writeUpdateScript()
        } catch {
            model.showToast("Couldn't prepare the update: \(error.localizedDescription)")
            return
        }
        model.section = .terminal
        if model.panelState != .expanded { model.panel?.show() }
        model.terminals.newSession()
        guard let session = model.terminals.activeSession else { return }
        let command = "/bin/bash \(WorkflowTemplate.shellQuoted(script.path))\r"
        Task { @MainActor in
            // Give the new shell a moment to print its prompt.
            try? await Task.sleep(nanoseconds: 700_000_000)
            session.view.send?(Array(command.utf8))
            model.focusActiveSection()
        }
    }

    /// The installer is started detached (nohup, output to a log), so it keeps
    /// going when it closes Inset — and the terminal it was typed into.
    private func writeUpdateScript() throws -> URL {
        let target = updateTarget
        let current = Lifecycle.version
        let newer = available.map { $0.version?.description ?? $0.tagName } ?? "the latest version"
        let installer = "https://github.com/\(Self.repository)/releases/latest/download/install.sh"
        let log = "$HOME/Library/Logs/Inset-update.log"
        let dirArgs = target.map { " --dir \(WorkflowTemplate.shellQuoted($0))" } ?? ""
        let text = """
        #!/bin/bash
        # Written by Inset when you pressed Update. Safe to delete.
        clear
        printf '\\n  \\033[1mUpdate Inset\\033[0m\\n\\n'
        printf '  Installed:  %s\\n' \(WorkflowTemplate.shellQuoted(current))
        printf '  Available:  %s\\n\\n' \(WorkflowTemplate.shellQuoted(newer))
        printf '  This runs:  curl -fsSL \(installer) | bash\\n\\n'
        printf '  Inset will close, update and open again. Tabs, sessions and settings are kept.\\n\\n'
        read -r -p '  Update now? [y/N] ' answer
        case "$answer" in
            [yY]*)
                mkdir -p "$HOME/Library/Logs"
                printf '\\n  Updating… (log: ~/Library/Logs/Inset-update.log)\\n\\n'
                nohup /bin/bash -c 'curl -fsSL \(installer) | bash -s --\(dirArgs.replacingOccurrences(of: "'", with: "'\\''"))' </dev/null >"\(log)" 2>&1 &
                sleep 1
                tail -n +1 -f "\(log)"
                ;;
            *)
                printf '\\n  Not updated. You can update any time from Settings → Advanced.\\n\\n'
                ;;
        esac
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inset-update.sh")
        try text.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    /// The folder Inset is installed in, so the update replaces this copy.
    private var updateTarget: String? {
        let path = Bundle.main.bundlePath
        guard path.hasSuffix(".app") else { return nil }
        let dir = (path as NSString).deletingLastPathComponent
        return dir == "/Applications" ? nil : dir
    }
}
