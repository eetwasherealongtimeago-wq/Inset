import XCTest
@testable import InsetCore

final class AmbientTests: XCTestCase {
    func testHollowProfileIsTransparentInside() {
        let p = BlobProfile.hollow
        let center = p.opacity(at: 0)
        let middle = p.opacity(at: 0.45)
        let outer = p.opacity(at: 0.72)
        XCTAssertLessThan(center, middle)
        XCTAssertLessThan(middle, outer)
        XCTAssertLessThan(p.opacity(at: 0.95), outer)
        XCTAssertEqual(p.opacity(at: 1.0), 0, accuracy: 1e-9)
        XCTAssertEqual(p.opacity(at: 1.5), 0)
    }

    func testReversedProfile() {
        let r = BlobProfile.hollow.reversed()
        XCTAssertGreaterThan(r.opacity(at: 0.1), r.opacity(at: 0.6))
    }

    func testFadeIsSmoothAndMonotonicNearEdge() {
        let p = BlobProfile.even
        var last = p.opacity(at: 0.55)
        var r = 0.56
        while r < 1 {
            let v = p.opacity(at: r)
            XCTAssertLessThanOrEqual(v, last + 1e-9)
            last = v
            r += 0.01
        }
    }

    func testUnsortedStopsAreNormalized() {
        let p = BlobProfile(stops: [OpacityStop(position: 0.9, opacity: 1), OpacityStop(position: 0.1, opacity: 0)],
                            fadeStart: 0.95, fadeEnd: 1, curve: .linear)
        XCTAssertEqual(p.opacity(at: 0.5), 0.5, accuracy: 1e-6)
    }

    func testMotionIsContinuousAndBounded() {
        let preset = BuiltInPresets.inset.dark.ambient
        for (i, blob) in preset.blobs.enumerated() {
            var prev = AmbientMotion.frame(for: blob, index: i, settings: preset, time: 0)
            for step in 1...600 {
                let f = AmbientMotion.frame(for: blob, index: i, settings: preset, time: Double(step) / 30)
                XCTAssertLessThan(abs(f.x - prev.x), 0.01)
                XCTAssertLessThan(abs(f.y - prev.y), 0.01)
                XCTAssertLessThan(abs(f.x - blob.x), preset.movementRange + 0.001)
                prev = f
            }
        }
    }

    func testStaticModeDoesNotMove() {
        var a = BuiltInPresets.inset.light.ambient
        a.animated = false
        let blob = a.blobs[0]
        XCTAssertEqual(AmbientMotion.frame(for: blob, index: 0, settings: a, time: 0),
                       AmbientMotion.frame(for: blob, index: 0, settings: a, time: 500))
    }

    func testShapeIsIrregularButBounded() {
        var values: [Double] = []
        for k in 0..<64 {
            let th = Double(k) / 64 * 2 * .pi
            values.append(AmbientMotion.shapeFactor(theta: th, time: 3, seed: 1.3, irregularity: 0.8,
                                                    deformationSpeed: 1, shape: .organic, intensity: 1))
        }
        XCTAssertGreaterThan(values.max()! - values.min()!, 0.1)
        XCTAssertGreaterThan(values.min()!, 0.2)
        let round = AmbientMotion.shapeFactor(theta: 1, time: 3, seed: 1.3, irregularity: 0.8,
                                              deformationSpeed: 1, shape: .round, intensity: 1)
        XCTAssertEqual(round, 1, accuracy: 0.06)
    }

    func testRasterizerProducesBackgroundAndBlobs() {
        let preset = BuiltInPresets.inset
        let out = AmbientRasterizer.render(width: 48, height: 32, ambient: preset.dark.ambient,
                                           material: preset.dark.material, time: 0, isDark: true)
        XCTAssertEqual(out.pixels.count, 48 * 32 * 4)
        XCTAssertEqual(out.pixels[3], 255)
        // The image must not be flat: blobs add variation.
        var minL = 255, maxL = 0
        for i in stride(from: 0, to: out.pixels.count, by: 4) {
            let l = Int(out.pixels[i]) + Int(out.pixels[i + 1]) + Int(out.pixels[i + 2])
            minL = min(minL, l); maxL = max(maxL, l)
        }
        XCTAssertGreaterThan(maxL - minL, 20)
    }

    func testTransparencyProducesAlpha() {
        let preset = BuiltInPresets.clear
        let out = AmbientRasterizer.render(width: 8, height: 8, ambient: preset.dark.ambient,
                                           material: preset.dark.material, time: 0, isDark: true)
        XCTAssertLessThan(out.pixels[3], 200)
    }

    func testRandomizeKeepsColours() {
        let a = BuiltInPresets.inset.light.ambient
        var g = SeededGenerator(seed: 7)
        let r = a.randomizedArrangement(using: &g)
        XCTAssertEqual(r.blobs.map(\.color), a.blobs.map(\.color))
        XCTAssertNotEqual(r.blobs.map(\.x), a.blobs.map(\.x))
    }
}

final class LiquidMergeTests: XCTestCase {
    func testLoneBlobKeepsItsShape() {
        for r in [0.0, 0.3, 0.9, 1.4] {
            let (rho, w) = AmbientRasterizer.smoothUnion([r], k: 0.2)
            XCTAssertEqual(rho, r, accuracy: 1e-9)
            XCTAssertEqual(w, [1])
        }
        // Far-apart blobs don't affect each other.
        XCTAssertEqual(AmbientRasterizer.smoothUnion([0.4, 6.0], k: 0.2).rho, 0.4, accuracy: 1e-6)
        // Touching blobs bridge: the union dips below either edge.
        XCTAssertEqual(AmbientRasterizer.smoothUnion([1, 1], k: 0.2).rho, 1 - 0.2 * log(2), accuracy: 1e-9)
    }

    /// Two blobs whose edges just touch: separately the gap between them is empty,
    /// merged like liquid a bridge of colour forms there.
    func testNearbyBlobsFormABridge() {
        func render(liquid: Bool) -> Int {
            var a = AmbientSettings(blobs: [
                Blob(color: RGBA(1, 1, 1), size: 0.16, x: 0.34, y: 0.5, irregularity: 0, seed: 1),
                Blob(color: RGBA(1, 1, 1), size: 0.16, x: 0.66, y: 0.5, irregularity: 0, seed: 2),
            ], shape: .round, irregularity: 0, profile: .even, blobBlur: 0, softness: 0.4, gradientLighting: 0)
            a.animated = false
            a.movementRange = 0          // keep blobs exactly at their home positions
            a.animationIntensity = 0     // and at their exact size
            a.overallOpacity = 1
            a.mergesLikeLiquid = liquid
            a.mergeReach = 0.8
            let m = MaterialSettings(baseColor: RGBA(0, 0, 0), glassTint: RGBA(0, 0, 0), glassOpacity: 0, matte: 0,
                                     blurRadius: 0, frost: 0, vibrancy: 0, grain: 0, reflection: 0)
            let out = AmbientRasterizer.render(width: 100, height: 100, ambient: a, material: m, time: 0, isDark: true)
            let o = (50 * 100 + 50) * 4
            return Int(out.pixels[o])
        }
        XCTAssertLessThan(render(liquid: false), 8)
        XCTAssertGreaterThan(render(liquid: true), 40)
    }

    func testMergedColourBlends() {
        var a = AmbientSettings(blobs: [
            Blob(color: RGBA(1, 0, 0), size: 0.2, x: 0.4, y: 0.5, irregularity: 0, seed: 1),
            Blob(color: RGBA(0, 0, 1), size: 0.2, x: 0.6, y: 0.5, irregularity: 0, seed: 2),
        ], shape: .round, irregularity: 0, profile: .even, blobBlur: 0, gradientLighting: 0)
        a.animated = false
        a.movementRange = 0
        a.animationIntensity = 0
        let m = MaterialSettings(baseColor: RGBA(0, 0, 0), glassTint: RGBA(0, 0, 0), glassOpacity: 0, matte: 0,
                                 blurRadius: 0, frost: 0, vibrancy: 0, grain: 0, reflection: 0)
        let out = AmbientRasterizer.render(width: 100, height: 100, ambient: a, material: m, time: 0, isDark: true)
        let o = (50 * 100 + 50) * 4
        XCTAssertGreaterThan(out.pixels[o], 20)      // red present
        XCTAssertGreaterThan(out.pixels[o + 2], 20)  // and blue: the colours mix
    }

    func testOlderConfigurationsDefaultToLiquid() throws {
        let json = #"{"enabled":true,"animated":true,"blobs":[],"shape":"organic","irregularity":0.5,"deformationSpeed":1,"movementSpeed":1,"movementRange":0.1,"direction":"drift","overallOpacity":1,"profile":{"stops":[],"fadeStart":0.7,"fadeEnd":1,"curve":"smooth"},"blobBlur":0.5,"softness":0.5,"blend":"normal","animationIntensity":0.7,"gradientLighting":0.3}"#
        let a = try JSONDecoder().decode(AmbientSettings.self, from: Data(json.utf8))
        XCTAssertTrue(a.mergesLikeLiquid)
        XCTAssertEqual(a.mergeReach, 0.5)
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
