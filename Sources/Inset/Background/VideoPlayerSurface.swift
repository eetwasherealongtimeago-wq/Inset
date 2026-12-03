import AppKit
import AVFoundation
import CoreImage
import InsetCore
import SwiftUI

/// A muted, looping video drawn by AVFoundation's own layer (hardware decoded,
/// so it's far cheaper than pulling frames). Pauses whenever the background
/// isn't on screen.
struct VideoPlayerSurface: NSViewRepresentable {
    let url: URL
    let fit: ImageFit
    let rate: Double
    let playing: Bool
    let rotation: Double
    let saturation: Double
    let brightness: Double
    let contrast: Double

    func makeNSView(context: Context) -> VideoPlayerNSView { VideoPlayerNSView() }

    func updateNSView(_ view: VideoPlayerNSView, context: Context) {
        view.configure(url: url, fit: fit, rate: rate, playing: playing, rotation: rotation,
                       saturation: saturation, brightness: brightness, contrast: contrast)
    }

    static func dismantleNSView(_ view: VideoPlayerNSView, coordinator: ()) {
        view.teardown()
    }
}

final class VideoPlayerNSView: NSView {
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var url: URL?
    private var rotation = 0.0
    private var adjustments: (Double, Double, Double) = (1, 0, 1)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.addSublayer(playerLayer)
        playerLayer.videoGravity = .resizeAspectFill
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(url: URL, fit: ImageFit, rate: Double, playing: Bool, rotation: Double,
                   saturation: Double, brightness: Double, contrast: Double) {
        if url != self.url {
            teardown()
            self.url = url
            let p = AVQueuePlayer()
            p.isMuted = true
            p.allowsExternalPlayback = false
            p.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: url))
            player = p
            playerLayer.player = p
        }
        let gravity: AVLayerVideoGravity
        switch fit {
        case .fit: gravity = .resizeAspect
        case .stretch: gravity = .resize
        default: gravity = .resizeAspectFill
        }
        if playerLayer.videoGravity != gravity { playerLayer.videoGravity = gravity }

        let r = Float(min(max(rate, 0.25), 2))
        if let p = player {
            if playing {
                if p.rate != r { p.playImmediately(atRate: r) }
            } else if p.rate != 0 {
                p.pause()
            }
        }

        if self.rotation != rotation {
            self.rotation = rotation
            needsLayout = true
        }
        if adjustments != (saturation, brightness, contrast) {
            adjustments = (saturation, brightness, contrast)
            if saturation == 1 && brightness == 0 && contrast == 1 {
                playerLayer.filters = nil
            } else if let f = CIFilter(name: "CIColorControls") {
                f.setValue(saturation, forKey: kCIInputSaturationKey)
                f.setValue(brightness, forKey: kCIInputBrightnessKey)
                f.setValue(contrast, forKey: kCIInputContrastKey)
                playerLayer.filters = [f]
            }
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.setAffineTransform(.identity)
        playerLayer.bounds = CGRect(origin: .zero, size: bounds.size)
        playerLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        // SwiftUI rotates clockwise for positive angles; AppKit layers turn the other way.
        playerLayer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(-rotation * .pi / 180)))
        CATransaction.commit()
    }

    func teardown() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        playerLayer.player = nil
        url = nil
    }
}
