import CryptoKit
import Foundation

/// A small on-disk cache for third-party responses, so relaunching the app (or rebuilding it
/// while prototyping) doesn't refetch everything. NOAA blocks clients that hit it too often.
enum ResponseCache {
    private static let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("responses")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func file(_ url: String) -> URL {
        let key = SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(key)
    }

    /// A cached body younger than `maxAge`, if any.
    static func fresh(_ url: String, maxAge: TimeInterval) -> Data? {
        let f = file(url)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
              let modified = attrs[.modificationDate] as? Date, Date().timeIntervalSince(modified) < maxAge else { return nil }
        return try? Data(contentsOf: f)
    }

    /// The last body stored for `url`, however old: the fallback when the API is unreachable.
    static func lastGood(_ url: String) -> Data? { try? Data(contentsOf: file(url)) }

    static func store(_ url: String, _ data: Data) {
        try? data.write(to: file(url), options: .atomic)
    }

    /// Cached if fresh; otherwise fetched (and cached on success) with `load`.
    static func data(_ url: String, maxAge: TimeInterval, load: () async throws -> Data) async throws -> Data {
        if let d = fresh(url, maxAge: maxAge) { return d }
        let d = try await load()
        store(url, d)
        return d
    }
}
