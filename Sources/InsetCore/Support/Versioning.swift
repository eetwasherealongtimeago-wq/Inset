import Foundation

/// A dotted version number such as "1.3.0" or "v1.10.2-beta". Only the numeric
/// parts are compared; missing parts count as zero.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let parts: [Int]

    public init?(_ string: String) {
        var s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let dash = s.firstIndex(where: { $0 == "-" || $0 == "+" || $0 == " " }) { s = String(s[..<dash]) }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map { piece -> Int? in
            let digits = piece.prefix { $0.isNumber }
            return digits.isEmpty ? nil : Int(digits)
        }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        self.parts = parts.map { $0! }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        let n = max(a.parts.count, b.parts.count)
        for i in 0..<n {
            let x = i < a.parts.count ? a.parts[i] : 0
            let y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

/// The parts of GitHub's "latest release" response that Inset uses.
public struct ReleaseInfo: Decodable, Equatable, Sendable {
    public var tagName: String
    public var htmlURL: String
    public var body: String?
    public var draft: Bool?
    public var prerelease: Bool?
    public var publishedAt: String?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name", htmlURL = "html_url", body, draft, prerelease, publishedAt = "published_at"
    }

    public init(tagName: String, htmlURL: String, body: String? = nil, draft: Bool? = false, prerelease: Bool? = false,
                publishedAt: String? = nil) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.body = body
        self.draft = draft
        self.prerelease = prerelease
        self.publishedAt = publishedAt
    }

    public var version: AppVersion? { AppVersion(tagName) }

    /// Whether this release is newer than `current`.
    public func isNewer(than current: String) -> Bool {
        guard draft != true, prerelease != true, let remote = version, let local = AppVersion(current) else { return false }
        return local < remote
    }

    /// The first few meaningful lines of the release notes, without Markdown clutter.
    public var summary: String {
        let lines = (body ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let useful = lines.filter { !$0.isEmpty && !$0.hasPrefix("```") && !$0.hasPrefix("curl ") && !$0.hasPrefix("#") }
        return useful.prefix(3).map { $0.replacingOccurrences(of: "**", with: "") }.joined(separator: "\n")
    }
}
