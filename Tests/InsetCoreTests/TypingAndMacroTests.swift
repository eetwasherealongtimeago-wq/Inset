import XCTest
@testable import InsetCore

final class HumanTypingTests: XCTestCase {
    func testEveryLayoutPlacesAllLetters() {
        for layout in TypingLayout.allCases {
            for c in "abcdefghijklmnopqrstuvwxyz" {
                XCTAssertNotNil(layout.placement(of: c), "\(layout) \(c)")
                XCTAssertEqual(layout.placement(of: Character(c.uppercased()))?.shifted, true, "\(layout) \(c)")
            }
            XCTAssertEqual(layout.placement(of: " ")?.finger, .thumb)
        }
    }

    func testHomeRowsAreWhereTheyShouldBe() {
        XCTAssertEqual(TypingLayout.qwerty.placement(of: "f")?.finger, .leftIndex)
        XCTAssertEqual(TypingLayout.qwerty.placement(of: "j")?.finger, .rightIndex)
        XCTAssertEqual(TypingLayout.dvorak.placement(of: "u")?.finger, .leftIndex)
        XCTAssertEqual(TypingLayout.colemak.placement(of: "t")?.finger, .leftIndex)
        XCTAssertEqual(TypingLayout.qwerty.placement(of: "!")?.shifted, true)
    }

    func testTimingFollowsKeyboardGeometry() {
        let l = TypingLayout.qwerty
        let alternating = HumanTyping.keyFactor("f", "j", layout: l)     // two hands
        let sameHand = HumanTyping.keyFactor("f", "s", layout: l)        // one hand, different fingers
        let sameFinger = HumanTyping.keyFactor("f", "r", layout: l)      // same finger, reach up
        XCTAssertLessThan(alternating, sameHand)
        XCTAssertLessThan(sameHand, sameFinger)
        XCTAssertLessThan(HumanTyping.keyFactor("t", "h", layout: l), HumanTyping.keyFactor("t", "b", layout: l))
        XCTAssertGreaterThan(HumanTyping.keyFactor("a", "A", layout: l), HumanTyping.keyFactor("a", "s", layout: l))
        // The same letters are timed differently on another layout.
        XCTAssertLessThan(HumanTyping.keyFactor("a", "s", layout: .dvorak), HumanTyping.keyFactor("a", "s", layout: l))
    }

    func testAverageSpeedMatchesWPM() {
        var s = TypingSettings()
        s.rhythm = .steady
        s.punctuationPause = 0
        s.variation = 0.3
        let text = String(repeating: "the quick brown fox jumps over the lazy dog ", count: 20)
        for wpm in [30.0, 60.0, 120.0] {
            s.wordsPerMinute = wpm
            var g = SplitMix(seed: 7)
            let keys = HumanTyping.schedule(text, settings: s, using: &g)
            let seconds = keys.reduce(0) { $0 + $1.delay }
            let measured = Double(text.count) / 5 / (seconds / 60)
            XCTAssertEqual(measured, wpm, accuracy: wpm * 0.12, "target \(wpm)")
        }
    }

    func testPausesAfterSentencesAndParagraphs() {
        var s = TypingSettings()
        s.variation = 0
        s.rhythm = .steady
        var g = SplitMix(seed: 1)
        let keys = HumanTyping.schedule("ab. cd\nef", settings: s, using: &g)
        XCTAssertEqual(keys.map(\.character), Array("ab. cd\nef"))
        let afterStop = keys[3].delay       // the space after "."
        let normal = keys[1].delay
        XCTAssertGreaterThan(afterStop, normal * 2)
        XCTAssertGreaterThan(keys[7].delay, 0.5)   // first letter of the new paragraph
    }

    func testDeterministicWithSeed() {
        var a = SplitMix(seed: 9), b = SplitMix(seed: 9)
        let s = TypingSettings()
        XCTAssertEqual(HumanTyping.schedule("Hello, world!", settings: s, using: &a),
                       HumanTyping.schedule("Hello, world!", settings: s, using: &b))
        XCTAssertGreaterThan(HumanTyping.estimatedDuration("hello", settings: s), 0)
        XCTAssertEqual(HumanTyping.schedule("", settings: s).count, 0)
    }
}

final class MacroTests: XCTestCase {
    func sample() -> Macro {
        var m = Macro(name: "M", events: [
            MacroEvent(kind: .keyDown, keyCode: KeyCode.h, characters: "h", delay: 0),
            MacroEvent(kind: .keyUp, keyCode: KeyCode.h, delay: 0.1),
            MacroEvent(kind: .keyDown, keyCode: KeyCode.i, characters: "i", delay: 0.2),
            MacroEvent(kind: .keyUp, keyCode: KeyCode.i, delay: 0.1),
            MacroEvent(kind: .keyDown, keyCode: KeyCode.c, flags: MacroEvent.commandMask, characters: "c", delay: 0.4),
            MacroEvent(kind: .keyUp, keyCode: KeyCode.c, flags: MacroEvent.commandMask, delay: 0.1),
            MacroEvent(kind: .keyDown, keyCode: KeyCode.return, characters: "\r", delay: 0.2),
        ])
        m.recorded = Date(timeIntervalSince1970: 1_800_000_000)   // whole seconds survive saving
        return m
    }

    func testReadable() {
        XCTAssertEqual(sample().readable, "hi ⌘C ⏎")
        XCTAssertEqual(sample().keyPressCount, 4)
    }

    func testPlaybackTiming() {
        var m = sample()
        XCTAssertEqual(m.duration, 1.1, accuracy: 1e-9)
        m.speed = 2
        XCTAssertEqual(m.duration, 0.55, accuracy: 1e-9)
        m.repeatCount = 3
        XCTAssertEqual(m.duration, 1.65, accuracy: 1e-9)
        m.speed = 1
        m.repeatCount = 1
        m.timing = .even
        m.evenDelay = 0.05
        XCTAssertEqual(m.playbackDelays.first, 0)
        XCTAssertEqual(m.playbackDelays[2], 0.05, accuracy: 1e-9)
    }

    func testStopShortcutIsTrimmed() {
        let stop = KeyCombo(KeyCode.period, [.command, .option])
        var events = sample().events
        events += [
            MacroEvent(kind: .flagsChanged, keyCode: 58, flags: MacroEvent.optionMask),
            MacroEvent(kind: .flagsChanged, keyCode: 55, flags: MacroEvent.optionMask | MacroEvent.commandMask),
            MacroEvent(kind: .keyDown, keyCode: KeyCode.period, flags: MacroEvent.optionMask | MacroEvent.commandMask),
            MacroEvent(kind: .keyUp, keyCode: KeyCode.period, flags: MacroEvent.optionMask | MacroEvent.commandMask),
            MacroEvent(kind: .flagsChanged, keyCode: 55, flags: 0),
        ]
        XCTAssertEqual(Macro.trimmingStop(events, stop: stop), sample().events)
    }

    func testConfigRoundTrip() throws {
        var c = InsetConfiguration()
        c.macros.macros = [sample()]
        c.macros.typerText = "Hello"
        c.macros.typing.layout = .dvorak
        let back = try InsetConfiguration.load(from: ConfigCoder.encode(c))
        XCTAssertEqual(back.macros, c.macros)
        let old = try InsetConfiguration.load(from: Data(#"{"general":{}}"#.utf8))
        XCTAssertEqual(old.macros.stopShortcut, KeyCombo(KeyCode.period, [.command, .option]))
    }
}
