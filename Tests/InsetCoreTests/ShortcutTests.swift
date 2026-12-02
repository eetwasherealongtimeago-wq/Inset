import XCTest
@testable import InsetCore

final class ShortcutTests: XCTestCase {
    func testDefaultsHaveNoConflicts() {
        let s = ShortcutSettings()
        XCTAssertEqual(s.conflicts().map { "\($0.first) / \($0.second)" }, [])
    }

    func testDefaultShowHideIsCommandShiftSpace() {
        XCTAssertEqual(ShortcutSettings().combo(for: .toggleInset), KeyCombo(KeyCode.space, [.command, .shift]))
    }

    func testContextSensitiveResolution() {
        let s = ShortcutSettings()
        let cmdT = KeyCombo(KeyCode.t, .command)
        XCTAssertEqual(s.action(for: cmdT, activeScopes: [.browser, .general]), .newTab)
        XCTAssertEqual(s.action(for: cmdT, activeScopes: [.terminal, .general]), .newSession)
        XCTAssertEqual(s.action(for: KeyCombo(KeyCode.comma, .command), activeScopes: [.terminal, .general]), .openSettings)
        XCTAssertNil(s.action(for: KeyCombo(KeyCode.k, .command), activeScopes: [.browser, .general]))
    }

    func testReassignDisableAndReset() {
        var s = ShortcutSettings()
        let combo = KeyCombo(KeyCode.j, [.command, .option])
        s.set(combo, for: .commandPalette)
        XCTAssertEqual(s.combo(for: .commandPalette), combo)
        XCTAssertTrue(s.isCustomized(.commandPalette))
        s.set(nil, for: .reload)
        XCTAssertNil(s.combo(for: .reload))
        s.reset(.reload)
        XCTAssertEqual(s.combo(for: .reload), ShortcutAction.reload.defaultCombo)
        s.resetAll()
        XCTAssertTrue(s.overrides.isEmpty)
    }

    func testConflictDetection() {
        var s = ShortcutSettings()
        let cmdL = KeyCombo(KeyCode.l, .command)
        XCTAssertEqual(s.conflicts(assigning: cmdL, to: .openSettings), [.focusAddressBar])
        // Browser and terminal scopes never overlap.
        XCTAssertEqual(s.conflicts(assigning: KeyCombo(KeyCode.k, .command), to: .reload), [])
        s.set(cmdL, for: .openSettings)
        XCTAssertEqual(s.conflicts().count, 1)
    }

    func testWarnings() {
        XCTAssertNotNil(ShortcutSettings.warning(for: KeyCombo(KeyCode.space, .command), scope: .global))
        XCTAssertNotNil(ShortcutSettings.warning(for: KeyCombo(KeyCode.a), scope: .global))
        XCTAssertNotNil(ShortcutSettings.warning(for: KeyCombo(KeyCode.c, .control), scope: .terminal))
        XCTAssertNil(ShortcutSettings.warning(for: KeyCombo(KeyCode.space, [.command, .shift]), scope: .global))
    }

    func testBundleRoundTrip() throws {
        var s = ShortcutSettings()
        s.set(nil, for: .zoomIn)
        s.set(KeyCombo(KeyCode.f5), for: .reload)
        let data = try ConfigCoder.encode(ShortcutBundle(shortcuts: s))
        let back = try JSONDecoder().decode(ShortcutBundle.self, from: data)
        XCTAssertEqual(back.shortcuts, s)
        XCTAssertNil(back.shortcuts.combo(for: .zoomIn))
    }
}
