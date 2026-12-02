import Foundation

/// Encodes and decodes configuration values tolerantly.
///
/// Decoding starts from the default value's JSON and overlays whatever the file
/// contains, key by key. Files written by older or newer versions therefore load
/// without losing the user's settings: missing keys keep their defaults and
/// unknown keys are ignored.
public enum ConfigCoder {
    public static func encode<T: Encodable>(_ value: T, pretty: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return try encoder.encode(value)
    }

    public static func decode<T: Codable>(_ type: T.Type, from data: Data, defaults: T) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let base = try JSONSerialization.jsonObject(with: try encode(defaults, pretty: false), options: [.fragmentsAllowed])
        let overlay = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        let merged = merge(base, overlay)
        let mergedData = try JSONSerialization.data(withJSONObject: merged, options: [.fragmentsAllowed])
        do {
            return try decoder.decode(T.self, from: mergedData)
        } catch {
            // A single malformed value shouldn't discard everything else: retry
            // dropping overlay keys one level at a time until it decodes.
            if let baseDict = base as? [String: Any], let overlayDict = overlay as? [String: Any] {
                var accepted = baseDict
                for (key, value) in overlayDict where baseDict[key] != nil {
                    var trial = accepted
                    trial[key] = merge(baseDict[key]!, value)
                    if let d = try? JSONSerialization.data(withJSONObject: trial),
                       (try? decoder.decode(T.self, from: d)) != nil {
                        accepted = trial
                    }
                }
                let d = try JSONSerialization.data(withJSONObject: accepted)
                return try decoder.decode(T.self, from: d)
            }
            throw error
        }
    }

    /// Recursively overlays `overlay` onto `base`. Dictionaries merge; everything
    /// else (arrays, scalars) is replaced wholesale. Type mismatches keep `base`.
    static func merge(_ base: Any, _ overlay: Any) -> Any {
        if let b = base as? [String: Any] {
            guard let o = overlay as? [String: Any] else { return base }
            var out = b
            for (k, v) in o {
                if let existing = b[k] {
                    out[k] = merge(existing, v)
                } else {
                    out[k] = v
                }
            }
            return out
        }
        if base is [Any] { return overlay is [Any] ? overlay : base }
        if overlay is NSNull { return base }
        if base is [String: Any] == false, overlay is [String: Any] { return base }
        return overlay
    }
}
