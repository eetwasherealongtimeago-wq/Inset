import AppKit
import ImageIO
import InsetCore
import UniformTypeIdentifiers

/// Photos used by custom backgrounds, kept in ~/Library/Application Support/Inset/Backgrounds.
@MainActor
final class BackgroundImageStore: ObservableObject {
    static let shared = BackgroundImageStore()

    let folder: URL
    private let cache = NSCache<NSString, NSImage>()
    /// Bumped whenever an image is added so views refresh.
    @Published private(set) var revision = 0

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        folder = base.appendingPathComponent("Inset/Backgrounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        cache.countLimit = 24
    }

    func url(for assetID: String) -> URL { folder.appendingPathComponent(assetID) }

    func image(for assetID: String) -> NSImage? {
        if let img = cache.object(forKey: assetID as NSString) { return img }
        guard let img = NSImage(contentsOf: url(for: assetID)) else { return nil }
        cache.setObject(img, forKey: assetID as NSString)
        return img
    }

    func data(for assetID: String) -> Data? { try? Data(contentsOf: url(for: assetID)) }

    /// Copies a picture into the store. Very large pictures are scaled down to
    /// 4096 pixels on the long side, which is plenty for any display and keeps memory low.
    func importImage(from source: URL) throws -> String {
        let data = try Data(contentsOf: source)
        return try add(data: data, preferredExtension: source.pathExtension)
    }

    func add(data: Data, preferredExtension: String) throws -> String {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            throw StoreError.notAnImage
        }
        let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let ext = preferredExtension.isEmpty ? "png" : preferredExtension.lowercased()
        let id = UUID().uuidString + "." + (max(w, h) > 4096 ? "jpg" : ext)
        if max(w, h) > 4096 {
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 4096,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
                  let dest = CGImageDestinationCreateWithURL(url(for: id) as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw StoreError.notAnImage
            }
            CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { throw StoreError.notAnImage }
        } else {
            try data.write(to: url(for: id), options: .atomic)
        }
        revision += 1
        return id
    }

    /// Writes an image under a specific id (theme/background import).
    func restore(assetID: String, base64: String) {
        let safe = (assetID as NSString).lastPathComponent
        guard !safe.isEmpty, let data = Data(base64Encoded: base64) else { return }
        let target = url(for: safe)
        if !FileManager.default.fileExists(atPath: target.path) {
            try? data.write(to: target, options: .atomic)
            revision += 1
        }
    }

    func embedded(_ assetIDs: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for id in Set(assetIDs) { if let d = data(for: id) { out[id] = d.base64EncodedString() } }
        return out
    }

    // MARK: Bundles

    func exportBundle(_ background: CustomBackground) -> Data? {
        try? ConfigCoder.encode(BackgroundBundle(background: background, images: embedded(background.assetIDs)))
    }

    /// Imports a background file, giving its pictures fresh names so nothing is overwritten.
    func importBundle(_ data: Data) throws -> CustomBackground {
        let bundle = try JSONDecoder().decode(BackgroundBundle.self, from: data)
        guard bundle.format == "inset.background" else { throw StoreError.wrongFormat }
        var map: [String: String] = [:]
        for (old, b64) in bundle.images {
            guard let d = Data(base64Encoded: b64) else { continue }
            map[old] = try add(data: d, preferredExtension: (old as NSString).pathExtension)
        }
        var bg = bundle.background.remappingAssets(map)
        bg.id = UUID().uuidString
        return bg
    }

    enum StoreError: LocalizedError {
        case notAnImage, wrongFormat
        var errorDescription: String? {
            switch self {
            case .notAnImage: return "That file isn't a picture Inset can read."
            case .wrongFormat: return "That file isn't an Inset background."
            }
        }
    }
}
