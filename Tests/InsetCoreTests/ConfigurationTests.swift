import XCTest
@testable import InsetCore

final class ConfigurationTests: XCTestCase {
    func testRoundTrip() throws {
        var c = InsetConfiguration()
        c.panel.width = 777
        c.browser.tabLayout = .vertical
        c.appearance.dark.material.matte = 0.9
        c.shortcuts.set(KeyCombo(KeyCode.j, [.command, .option]), for: .toggleInset)
        let data = try ConfigCoder.encode(c)
        let back = try InsetConfiguration.load(from: data)
        XCTAssertEqual(back, c)
    }

    func testMissingKeysKeepDefaults() throws {
        let json = #"{"panel": {"width": 600}, "browser": {"hideSingleTab": false}}"#
        let c = try InsetConfiguration.load(from: Data(json.utf8))
        XCTAssertEqual(c.panel.width, 600)
        XCTAssertEqual(c.panel.heightFraction, PanelSettings().heightFraction)
        XCTAssertFalse(c.browser.hideSingleTab)
        XCTAssertEqual(c.browser.engines.count, SearchEngineSpec.builtIns.count)
        XCTAssertEqual(c.appearance.light, BuiltInPresets.inset.light)
    }

    func testUnknownKeysAndBadValuesAreTolerated() throws {
        let json = #"{"futureFeature": {"x": 1}, "panel": {"dock": "diagonal", "width": 640}, "terminal": {"fontSize": 15}}"#
        let c = try InsetConfiguration.load(from: Data(json.utf8))
        XCTAssertEqual(c.terminal.fontSize, 15)
        XCTAssertEqual(c.panel.dock, .right)
    }

    func testReachabilityGuard() {
        var c = InsetConfiguration()
        c.general.showMenuBarIcon = false
        c.general.showDockIcon = false
        c.shortcuts.set(nil, for: .toggleInset)
        let notes = c.enforceReachability()
        XCTAssertTrue(c.general.showMenuBarIcon)
        XCTAssertEqual(notes.count, 1)

        var ok = InsetConfiguration()
        ok.general.showMenuBarIcon = false
        XCTAssertTrue(ok.enforceReachability().isEmpty)
        XCTAssertFalse(ok.general.showMenuBarIcon)
    }

    func testCategoryReset() {
        var c = InsetConfiguration()
        c.terminal.fontSize = 20
        c.panel.width = 900
        c.reset(.terminal)
        XCTAssertEqual(c.terminal.fontSize, TerminalSettings().fontSize)
        XCTAssertEqual(c.panel.width, 900)
    }

    func testPerformanceModes() {
        var p = PerformanceSettings()
        p.mode = .batterySaver
        XCTAssertEqual(p.framesPerSecond(onBattery: false, lowPower: false, thermalPressure: false), 15)
        p.mode = .balanced
        XCTAssertEqual(p.framesPerSecond(onBattery: false, lowPower: false, thermalPressure: false), 30)
        XCTAssertEqual(p.framesPerSecond(onBattery: true, lowPower: false, thermalPressure: false), 15)
        XCTAssertEqual(p.framesPerSecond(onBattery: true, lowPower: true, thermalPressure: false), 0)
        p.mode = .custom
        p.frameRate = .off
        XCTAssertEqual(p.framesPerSecond(onBattery: false, lowPower: false, thermalPressure: false), 0)
    }

    func testColourHex() {
        XCTAssertEqual(RGBA(hexString: "#FF8000")?.hexString, "#FF8000FF")
        XCTAssertEqual(RGBA(hexString: "11223344")?.hexString, "#11223344")
        XCTAssertNil(RGBA(hexString: "#12"))
        XCTAssertTrue(RGBA(hex: 0x0A1426).isDark)
        XCTAssertFalse(RGBA(hex: 0xF2F3F5).isDark)
    }

    func testDefaultThemesAreReadable() {
        for preset in BuiltInPresets.all {
            for profile in [preset.light, preset.dark] {
                let ratio = RGBA.contrastRatio(profile.colors.textPrimary, profile.material.baseColor)
                XCTAssertGreaterThan(ratio, 7, "\(preset.name) primary text contrast \(ratio)")
                let secondary = RGBA.contrastRatio(profile.colors.textSecondary, profile.material.baseColor)
                XCTAssertGreaterThan(secondary, 3.5, "\(preset.name) secondary text contrast \(secondary)")
            }
            XCTAssertFalse(preset.light.isDark, preset.name)
            XCTAssertTrue(preset.dark.isDark, preset.name)
        }
    }

    func testPresetBundleRoundTrip() throws {
        var p = BuiltInPresets.aurora
        p.id = "custom-1"
        p.name = "Mine"
        p.builtIn = false
        let data = try ConfigCoder.encode(PresetBundle(presets: [p]))
        let back = try JSONDecoder().decode(PresetBundle.self, from: data)
        XCTAssertEqual(back.presets, [p])
    }
}
