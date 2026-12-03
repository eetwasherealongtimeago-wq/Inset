import XCTest
@testable import InsetCore

final class VersioningTests: XCTestCase {
    func testParsingAndComparison() {
        XCTAssertEqual(AppVersion("v1.3.0")?.parts, [1, 3, 0])
        XCTAssertEqual(AppVersion("1.10")?.description, "1.10")
        XCTAssertNil(AppVersion("latest"))
        XCTAssertNil(AppVersion(""))
        XCTAssertLessThan(AppVersion("1.2.0")!, AppVersion("1.10.0")!)
        XCTAssertLessThan(AppVersion("1.2")!, AppVersion("1.2.1")!)
        XCTAssertEqual(AppVersion("1.2")!, AppVersion("1.2.0")!)
        XCTAssertEqual(AppVersion("v2.0.0-beta")?.parts, [2, 0, 0])
    }

    func testReleaseDecodingAndNewer() throws {
        let notes = "### Install\n\n```\ncurl -fsSL x | bash\n```\n\nNew **editor**."
        let object: [String: Any] = ["tag_name": "v1.3.0", "html_url": "https://example.com/r", "body": notes,
                                     "draft": false, "prerelease": false]
        let json = String(data: try JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
        let r = try JSONDecoder().decode(ReleaseInfo.self, from: Data(json.utf8))
        XCTAssertTrue(r.isNewer(than: "1.2.0"))
        XCTAssertFalse(r.isNewer(than: "1.3.0"))
        XCTAssertFalse(r.isNewer(than: "1.4"))
        XCTAssertFalse(r.isNewer(than: "dev"))
        XCTAssertEqual(r.summary, "New editor.")
        var pre = r
        pre.prerelease = true
        XCTAssertFalse(pre.isNewer(than: "1.0.0"))
    }
}
