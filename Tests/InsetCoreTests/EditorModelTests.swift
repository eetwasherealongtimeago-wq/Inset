import XCTest
@testable import InsetCore

final class EditorModelTests: XCTestCase {
    func testOlderBackgroundsDecodeWithoutNewFields() throws {
        let json = """
        {"id":"a","name":"Old","layers":[{"id":"\(UUID().uuidString)","name":"Base","kind":"color","visible":true,
        "opacity":1,"blend":"normal","blur":0,"animation":{"motion":"none","speed":1,"amount":0.5},
        "color":"#0A1426FF","gradient":{"kind":"linear","stops":[],"angle":135,"centerX":0.5,"centerY":0.5,"radius":0.8},
        "grain":0.3,"glassTint":"#FFFFFFFF","glassStrength":0.5}]}
        """
        let bg = try JSONDecoder().decode(CustomBackground.self, from: Data(json.utf8))
        XCTAssertNil(bg.timeline)
        XCTAssertEqual(bg.timing.duration, 8)
        XCTAssertNil(bg.layers[0].tracks)
        XCTAssertFalse(bg.layers[0].isLocked)
        XCTAssertFalse(bg.isInteractive)
    }

    func testNewLayerKindsRoundTrip() throws {
        var bg = CustomBackground(layers: [
            BackgroundLayer(kind: .shape),
            BackgroundLayer(kind: .text),
            BackgroundLayer(kind: .video),
        ])
        bg.layers[0].shape = ShapeSpec(shape: .star, sides: 5)
        bg.layers[1].text = TextSpec(text: "Hi\nthere", font: .serif)
        bg.layers[2].video = VideoSpec(assetID: "clip.mov", rate: 0.5)
        bg.layers[1].interaction = LayerInteraction(effect: .parallax, strength: 0.7)
        bg.layers[0].setKeyframe(.rotation, 0, at: 0)
        bg.layers[0].setKeyframe(.rotation, 90, at: 4)
        bg.timeline = BackgroundTimeline(duration: 6, loop: .pingPong)
        let data = try JSONEncoder().encode(bg)
        let back = try JSONDecoder().decode(CustomBackground.self, from: data)
        // Colours are stored as 8-bit hex, so compare after one round trip.
        let again = try JSONDecoder().decode(CustomBackground.self, from: try JSONEncoder().encode(back))
        XCTAssertEqual(again, back)
        XCTAssertEqual(back.layers.map(\.kind), [.shape, .text, .video])
        XCTAssertEqual(back.layers[0].tracks, bg.layers[0].tracks)
        XCTAssertEqual(back.layers[1].text?.text, "Hi\nthere")
        XCTAssertEqual(back.timeline, bg.timeline)
        XCTAssertEqual(back.assetIDs, ["clip.mov"])
        XCTAssertTrue(back.isInteractive)
        XCTAssertTrue(back.hasKeyframes)
        XCTAssertTrue(back.needsClock)
    }

    func testKeyframeInterpolationAndEasing() {
        var track = KeyframeTrack(property: .opacity)
        XCTAssertNil(track.value(at: 1))
        track.set(0, at: 0)
        track.set(1, at: 2)
        track.keyframes[0].easing = .linear
        XCTAssertEqual(track.value(at: -1)!, 0, accuracy: 1e-9)
        XCTAssertEqual(track.value(at: 1)!, 0.5, accuracy: 1e-9)
        XCTAssertEqual(track.value(at: 5)!, 1, accuracy: 1e-9)
        track.keyframes[0].easing = .hold
        XCTAssertEqual(track.value(at: 1.9)!, 0, accuracy: 1e-9)
        track.keyframes[0].easing = .easeInOut
        XCTAssertEqual(track.value(at: 1)!, 0.5, accuracy: 1e-9)
        XCTAssertLessThan(track.value(at: 0.5)!, 0.25)
        // Setting near an existing keyframe updates it instead of adding one.
        track.set(0.3, at: 2.01)
        XCTAssertEqual(track.keyframes.count, 2)
        XCTAssertEqual(track.value(at: 2)!, 0.3, accuracy: 1e-9)
    }

    func testEasingsAreBounded() {
        for e in KeyframeEasing.allCases {
            XCTAssertEqual(e.apply(0), 0, accuracy: 1e-9)
            XCTAssertEqual(e.apply(1), 1, accuracy: 1e-9)
            for i in 0...20 {
                let v = e.apply(Double(i) / 20)
                XCTAssertGreaterThanOrEqual(v, -1e-9)
                XCTAssertLessThanOrEqual(v, 1 + 1e-9)
            }
        }
    }

    func testTimelineLoopModes() {
        XCTAssertEqual(BackgroundTimeline(duration: 4, loop: .loop).localTime(9), 1, accuracy: 1e-9)
        XCTAssertEqual(BackgroundTimeline(duration: 4, loop: .once).localTime(9), 4, accuracy: 1e-9)
        XCTAssertEqual(BackgroundTimeline(duration: 4, loop: .pingPong).localTime(5), 3, accuracy: 1e-9)
        XCTAssertEqual(BackgroundTimeline(duration: 4, loop: .pingPong).localTime(9), 1, accuracy: 1e-9)
    }

    func testSetValueKeysOnlyWhenTrackExists() {
        var l = BackgroundLayer(kind: .shape)
        l.setValue(.positionX, 0.3, at: 2)
        XCTAssertNil(l.tracks)
        XCTAssertEqual(l.frame.x, 0.3, accuracy: 1e-9)
        l.setKeyframe(.positionX, 0, at: 0)
        l.setValue(.positionX, 0.5, at: 2)
        XCTAssertEqual(l.track(.positionX)?.keyframes.count, 2)
        XCTAssertEqual(l.value(.positionX, at: 2), 0.5, accuracy: 1e-9)
        // Values are clamped to the property's range.
        l.setValue(.opacity, 4, at: 0)
        XCTAssertEqual(l.opacity, 1)
        l.clearTrack(.positionX, keepingValueAt: 2)
        XCTAssertNil(l.tracks)
        XCTAssertEqual(l.frame.x, 0.5, accuracy: 1e-9)
    }

    func testRemoveKeyframeDropsEmptyTracks() {
        var l = BackgroundLayer(kind: .text)
        let id = l.setKeyframe(.scale, 2, at: 1)
        XCTAssertTrue(l.hasKeyframes)
        l.removeKeyframe(id)
        XCTAssertNil(l.tracks)
        XCTAssertFalse(l.hasKeyframes)
    }

    func testFrameMapsOntoEachKind() {
        var img = BackgroundLayer(kind: .image, image: ImageSpec(assetID: "a.png"))
        img.frame = LayerPlacement(x: 0.2, y: -0.1, scale: 2, rotation: 30)
        XCTAssertEqual(img.image?.offsetX, 0.2)
        XCTAssertEqual(img.image?.scale, 2)
        var grad = BackgroundLayer(kind: .gradient)
        grad.frame = LayerPlacement(x: 0.1, y: 0.2, scale: 1.5, rotation: 45)
        XCTAssertEqual(grad.gradient.centerX, 0.6, accuracy: 1e-9)
        XCTAssertEqual(grad.gradient.radius, 1.2, accuracy: 1e-9)
        XCTAssertEqual(grad.frame.scale, 1.5, accuracy: 1e-9)
        var shape = BackgroundLayer(kind: .shape)
        XCTAssertNil(shape.placement)
        shape.frame.x = 0.25
        XCTAssertEqual(shape.placement?.x, 0.25)
    }

    func testPointerEffects() {
        var l = BackgroundLayer(kind: .shape)
        let centred = l.state(clock: 0, timelineTime: 0, pointer: (x: 1, y: 1))
        XCTAssertEqual(centred.x, 0)
        l.interaction = LayerInteraction(effect: .follow, strength: 1)
        let f = l.state(clock: 0, timelineTime: 0, pointer: (x: 1, y: 0.5))
        XCTAssertEqual(f.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(f.y, 0, accuracy: 1e-9)
        l.interaction = LayerInteraction(effect: .parallax, strength: 1)
        let p = l.state(clock: 0, timelineTime: 0, pointer: (x: 1, y: 0.5))
        XCTAssertLessThan(p.x, 0)
        XCTAssertEqual(l.state(clock: 0, timelineTime: 0, pointer: nil).x, 0, accuracy: 1e-9)
        l.interaction = LayerInteraction(effect: .tilt, strength: 1)
        XCTAssertGreaterThan(l.state(clock: 0, timelineTime: 0, pointer: (x: 1, y: 0.5)).tiltY, 0)
        l.interaction = LayerInteraction(effect: .spotlight, radius: 0.2)
        XCTAssertEqual(l.state(clock: 0, timelineTime: 0, pointer: (x: 0.3, y: 0.4)).spotlight?.x, 0.3)
    }

    func testStateCombinesKeyframesAndMotion() {
        var l = BackgroundLayer(kind: .shape)
        l.setKeyframe(.opacity, 0, at: 0)
        l.setKeyframe(.opacity, 1, at: 2)
        l.tracks![0].keyframes.indices.forEach { l.tracks![0].keyframes[$0].easing = .linear }
        XCTAssertEqual(l.state(clock: 0, timelineTime: 1, pointer: nil).opacity, 0.5, accuracy: 1e-9)
        l.animation = LayerAnimation(motion: .rotate, speed: 1, amount: 0.5)
        XCTAssertGreaterThan(l.state(clock: 10, timelineTime: 1, pointer: nil).rotation, 0)
    }

    func testPolygonAndStarPoints() {
        XCTAssertEqual(ShapeGeometry.points(.polygon, sides: 6, innerRadius: 0.5).count, 6)
        XCTAssertEqual(ShapeGeometry.points(.star, sides: 5, innerRadius: 0.5).count, 10)
        XCTAssertEqual(ShapeGeometry.points(.polygon, sides: 1, innerRadius: 0.5).count, 3)
        for p in ShapeGeometry.points(.star, sides: 7, innerRadius: 0.4) {
            XCTAssertLessThanOrEqual(hypot(p.0, p.1), 0.5 + 1e-9)
        }
        let top = ShapeGeometry.points(.polygon, sides: 4, innerRadius: 0.5)[0]
        XCTAssertEqual(top.0, 0, accuracy: 1e-9)
        XCTAssertEqual(top.1, -0.5, accuracy: 1e-9)
    }

    func testCanvasHitTesting() {
        var a = BackgroundLayer(kind: .shape)
        a.shape = ShapeSpec(width: 0.2, height: 0.2)
        var b = BackgroundLayer(kind: .shape)
        b.shape = ShapeSpec(width: 0.2, height: 0.2)
        b.placement = LayerPlacement(x: 0.3, y: 0)
        let bg = CustomBackground(layers: [BackgroundLayer(kind: .color), a, b])
        XCTAssertEqual(bg.objectLayer(at: (x: 0.5, y: 0.5), aspect: 1, time: 0), a.id)
        XCTAssertEqual(bg.objectLayer(at: (x: 0.8, y: 0.5), aspect: 1, time: 0), b.id)
        XCTAssertNil(bg.objectLayer(at: (x: 0.05, y: 0.05), aspect: 1, time: 0))
        var locked = bg
        locked.layers[1].locked = true
        XCTAssertNil(locked.objectLayer(at: (x: 0.5, y: 0.5), aspect: 1, time: 0))
    }

    func testDuplicateGivesKeyframesFreshIDs() {
        var l = BackgroundLayer(kind: .shape)
        l.setKeyframe(.scale, 2, at: 1)
        var bg = CustomBackground(layers: [l])
        let newID = bg.duplicate(l.id)!
        let copy = bg.layers.first { $0.id == newID }!
        XCTAssertNotEqual(copy.tracks![0].keyframes[0].id, l.tracks![0].keyframes[0].id)
        XCTAssertEqual(copy.tracks![0].keyframes[0].value, 2)
    }

    func testRemappingIncludesVideos() {
        var l = BackgroundLayer(kind: .video)
        l.video = VideoSpec(assetID: "old.mp4")
        let bg = CustomBackground(layers: [l]).remappingAssets(["old.mp4": "new.mp4"])
        XCTAssertEqual(bg.layers[0].video?.assetID, "new.mp4")
    }
}
