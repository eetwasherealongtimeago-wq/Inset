import XCTest
@testable import InsetCore

final class CustomBackgroundTests: XCTestCase {
    func testLayerEditing() {
        var bg = CustomBackground.starter(from: BuiltInPresets.inset.dark)
        XCTAssertEqual(bg.layers.map(\.kind), [.color, .blobs, .noise])
        let blobs = bg.layers[1].id
        bg.move(blobs, by: 1)
        XCTAssertEqual(bg.layers.map(\.kind), [.color, .noise, .blobs])
        bg.move(blobs, by: 5)   // out of range: no change
        XCTAssertEqual(bg.layers.last?.id, blobs)
        let copy = bg.duplicate(blobs)
        XCTAssertEqual(bg.layers.count, 4)
        XCTAssertNotEqual(copy, blobs)
        bg.move(blobs, before: bg.layers[0].id)
        XCTAssertEqual(bg.layers.first?.id, blobs)
        bg.remove(blobs)
        XCTAssertFalse(bg.layers.contains { $0.id == blobs })
    }

    func testAnimationIsSmoothAndBounded() {
        for motion in LayerMotion.allCases {
            let a = LayerAnimation(motion: motion, speed: 1, amount: 1)
            var prev = LayerTransform.at(a, time: 0)
            for step in 1...300 {
                let t = LayerTransform.at(a, time: Double(step) / 30)
                XCTAssertLessThan(abs(t.dx), 0.2, "\(motion)")
                XCTAssertLessThan(abs(t.dy), 0.2, "\(motion)")
                XCTAssertLessThan(abs(t.scale - 1), 0.4, "\(motion)")
                XCTAssertGreaterThan(t.opacity, 0.5)
                XCTAssertLessThan(abs(t.dx - prev.dx), 0.01)
                XCTAssertLessThan(abs(t.scale - prev.scale), 0.01)
                prev = t
            }
        }
        XCTAssertEqual(LayerTransform.at(LayerAnimation(), time: 99), LayerTransform())
    }

    func testAnimatedFlag() {
        var bg = CustomBackground(layers: [BackgroundLayer(kind: .color)])
        XCTAssertFalse(bg.isAnimated)
        bg.layers[0].animation.motion = .drift
        XCTAssertTrue(bg.isAnimated)
        bg.layers[0].visible = false
        XCTAssertFalse(bg.isAnimated)
    }

    func testBundleRoundTripKeepsImages() throws {
        let layer = BackgroundLayer(kind: .image, image: ImageSpec(assetID: "abc.jpg", offsetX: 0.2, scale: 1.4, rotation: 12))
        let bundle = BackgroundBundle(background: CustomBackground(name: "Mine", layers: [layer]), images: ["abc.jpg": "AAEC"])
        let back = try JSONDecoder().decode(BackgroundBundle.self, from: ConfigCoder.encode(bundle))
        XCTAssertEqual(back.background, bundle.background)
        XCTAssertEqual(back.images["abc.jpg"], "AAEC")
        XCTAssertEqual(back.background.assetIDs, ["abc.jpg"])
    }

    func testLinearGradientPoints() {
        let p = GradientSpec.linearPoints(angle: 0)
        XCTAssertEqual(p.start.0, 0, accuracy: 1e-9)
        XCTAssertEqual(p.end.0, 1, accuracy: 1e-9)
        XCTAssertEqual(p.start.1, 0.5, accuracy: 1e-9)
    }

    func testOldThemesHaveNoCustomBackground() throws {
        var c = InsetConfiguration()
        c.appearance.dark.background = CustomBackground.starter(from: c.appearance.dark)
        let data = try ConfigCoder.encode(c)
        let back = try InsetConfiguration.load(from: data)
        XCTAssertEqual(back.appearance.dark.background, c.appearance.dark.background)
        XCTAssertNil(InsetConfiguration().appearance.light.background)
        c.reset(.background)
        XCTAssertNil(c.appearance.dark.background)
    }

    func testTransparentBlobLayerHasAlpha() {
        var a = BuiltInPresets.inset.dark.ambient
        a.animated = false
        let out = AmbientRasterizer.render(width: 40, height: 40, ambient: a, material: BuiltInPresets.inset.dark.material,
                                           time: 0, isDark: true, transparentBase: true)
        let alphas = stride(from: 3, to: out.pixels.count, by: 4).map { out.pixels[$0] }
        XCTAssertLessThan(alphas.min()!, 40)     // gaps are see-through
        XCTAssertGreaterThan(alphas.max()!, 60)  // blobs are not
    }
}

final class WorkflowTests: XCTestCase {
    func sample() -> [WorkflowStep] {
        [
            WorkflowStep(kind: .showBrowser),
            WorkflowStep(kind: .repeatSteps, number: 2, children: [
                WorkflowStep(kind: .openWebsite, text: "a.com"),
                WorkflowStep(kind: .wait, number: 1),
            ]),
            WorkflowStep(kind: .ifCondition, children: [WorkflowStep(kind: .runCommand, text: "ls")],
                         otherwise: [WorkflowStep(kind: .showMessage, text: "no")]),
        ]
    }

    func testFlattenAndFind() {
        let s = sample()
        XCTAssertEqual(WorkflowTree.flatten(s).count, 7)
        let cmd = s[2].children[0]
        XCTAssertEqual(WorkflowTree.find(cmd.id, in: s)?.text, "ls")
        XCTAssertEqual(WorkflowTree.parentID(of: cmd.id, in: s), s[2].id)
        XCTAssertEqual(WorkflowTree.depth(of: cmd.id, in: s), 1)
        XCTAssertEqual(WorkflowTree.depth(of: s[0].id, in: s), 0)
    }

    func testNestedUpdateMoveRemove() {
        var s = sample()
        let site = s[1].children[0].id
        WorkflowTree.update(site, in: &s) { $0.text = "b.com" }
        XCTAssertEqual(s[1].children[0].text, "b.com")
        WorkflowTree.move(site, by: 1, in: &s)
        XCTAssertEqual(s[1].children[1].id, site)
        WorkflowTree.move(site, by: 1, in: &s)   // already last in its block
        XCTAssertEqual(s[1].children[1].id, site)
        WorkflowTree.remove(site, in: &s)
        XCTAssertEqual(s[1].children.count, 1)
    }

    func testMoveOutAndInto() {
        var s = sample()
        let msg = s[2].otherwise[0].id
        WorkflowTree.moveOut(msg, in: &s)
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s[3].id, msg)
        XCTAssertTrue(s[2].otherwise.isEmpty)
        WorkflowTree.moveIntoPrevious(msg, in: &s)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s[2].children.last?.id, msg)
    }

    func testDuplicateGivesFreshIDsDeeply() {
        var s = sample()
        let block = s[1].id
        let copy = WorkflowTree.duplicate(block, in: &s)!
        XCTAssertEqual(s.count, 4)
        let ids = WorkflowTree.flatten(s).map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(WorkflowTree.find(copy, in: s)?.children.count, 2)
    }

    func testTemplates() {
        let now = ISO8601DateFormatter().date(from: "2026-12-03T14:05:00Z")!
        let out = WorkflowTemplate.expand("q={input} c={clipboard} none={nothing}", values: ["input": "swift", "clipboard": "x y"], now: now)
        XCTAssertEqual(out, "q=swift c=x y none={nothing}")
        XCTAssertTrue(WorkflowTemplate.expand("{date}", values: [:], now: now).hasPrefix("2026-12-0"))
        XCTAssertEqual(WorkflowTemplate.shellQuoted("it's"), "'it'\\''s'")
    }

    func testRoundTripAndReviewSummary() throws {
        var w = Workflow(name: "T", shortcut: KeyCombo(KeyCode.k, [.command, .option]), steps: sample())
        w.needsReview = true
        let back = try JSONDecoder().decode(WorkflowBundle.self, from: ConfigCoder.encode(WorkflowBundle(workflows: [w])))
        XCTAssertEqual(back.workflows, [w])
        XCTAssertEqual(w.sensitiveSummary, ["Open a.com in a new tab", "Run: ls"])
    }

    func testShortcutConflicts() {
        var settings = WorkflowSettings()
        let a = Workflow(name: "A", shortcut: KeyCombo(KeyCode.t, .command))
        let b = Workflow(name: "B", shortcut: KeyCombo(KeyCode.j, [.command, .option]))
        let c = Workflow(name: "C", shortcut: KeyCombo(KeyCode.j, [.command, .option]))
        settings.workflows = [a, b, c]
        // In-app actions overlap the browser and terminal shortcuts, so ⌘T is reported.
        XCTAssertEqual(settings.conflicts(for: a, shortcuts: ShortcutSettings()), ["New Tab", "New Session"])
        var global = a
        global.shortcut = KeyCombo(KeyCode.space, [.command, .shift])
        global.global = true
        XCTAssertEqual(settings.conflicts(for: global, shortcuts: ShortcutSettings()), ["Show or Hide Inset"])
        XCTAssertEqual(settings.conflicts(for: b, shortcuts: ShortcutSettings()), ["C"])
    }

    func testOlderConfigsGetEmptyActions() throws {
        let c = try InsetConfiguration.load(from: Data(#"{"panel":{"width":500}}"#.utf8))
        XCTAssertTrue(c.actions.workflows.isEmpty)
        XCTAssertEqual(c.panel.showAnimation, .slide)
    }

    func testEveryKindHasACategoryAndTemplateKindsAreValid() {
        for k in StepKind.allCases {
            XCTAssertTrue(StepKind.kinds(in: k.category).contains(k))
            XCTAssertFalse(k.title.isEmpty)
        }
        XCTAssertEqual(Workflow.templates.first?.0, "Blank")
    }
}
