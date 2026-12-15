import CryptoKit
import Foundation

/// Responses saved on disk, so that the app doesn't download the same data again.
///
/// Every request goes through here:
/// - A copy saved less than `maxAge` ago is used without asking the server.
/// - Otherwise the app sends a conditional request. It includes the ETag and Last-Modified that
///   the server sent with the saved copy. If the data hasn't changed, the server answers
///   304 Not Modified with no body, and the app uses the saved copy.
/// - The saved copy is also the fallback when the server can't be reached.
///
/// NOAA blocks clients that request too often, and GitHub Pages supports conditional requests,
/// so this keeps both the app's data use and its load on the sources low.
enum ResponseCache {
    /// What the server sent to identify a version of a response.
    struct Validators: Codable, Equatable {
        var etag: String?
        var lastModified: String?
        var isEmpty: Bool { etag == nil && lastModified == nil }
    }

    struct Response {
        let data: Data
        let validators: Validators
        /// The server answered 304 Not Modified, so `data` is the saved copy.
        let notModified: Bool
    }

    /// Where responses are saved. Tests point it at a temporary directory.
    nonisolated(unsafe) static var dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("responses")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static func file(_ url: String) -> URL {
        let key = SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(key)
    }

    private static func validatorsFile(_ url: String) -> URL { file(url).appendingPathExtension("validators") }

    /// The saved copy, if it was saved (or confirmed unchanged) less than `maxAge` ago.
    static func fresh(_ url: String, maxAge: TimeInterval) -> Data? {
        let f = file(url)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
              let modified = attrs[.modificationDate] as? Date, Date().timeIntervalSince(modified) < maxAge else { return nil }
        return try? Data(contentsOf: f)
    }

    /// The saved copy, however old.
    static func lastGood(_ url: String) -> Data? { try? Data(contentsOf: file(url)) }

    static func validators(_ url: String) -> Validators {
        (try? Data(contentsOf: validatorsFile(url))).flatMap { try? JSONDecoder().decode(Validators.self, from: $0) } ?? Validators()
    }

    /// Saves a response with its validators, and marks it fresh. Call this only with data that
    /// parsed, so that a 304 never brings back a bad copy.
    static func store(_ url: String, _ data: Data, validators: Validators = Validators()) {
        try? data.write(to: file(url), options: .atomic)
        if validators.isEmpty {
            try? FileManager.default.removeItem(at: validatorsFile(url))
        } else if let json = try? JSONEncoder().encode(validators) {
            try? json.write(to: validatorsFile(url), options: .atomic)
        }
    }

    /// Sends `request` as a conditional request, using the validators of the saved copy.
    /// Returns nil on a network error or a status other than 200 or 304.
    /// It doesn't save anything: the caller calls `store` once the data parses.
    static func conditionalGet(_ request: URLRequest, session: URLSession) async -> Response? {
        guard let url = request.url?.absoluteString else { return nil }
        var r = request
        // Our own cache decides what to reuse, so URLSession's cache stays out of the way.
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let saved = lastGood(url)
        let old = saved == nil ? Validators() : validators(url)
        if let etag = old.etag { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified = old.lastModified { r.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }

        guard let (body, resp) = try? await session.data(for: r), let http = resp as? HTTPURLResponse else { return nil }
        if http.statusCode == 304, let saved {
            return Response(data: saved, validators: old, notModified: true)
        }
        guard http.statusCode == 200 else { return nil }
        let new = Validators(etag: http.value(forHTTPHeaderField: "ETag"), lastModified: http.value(forHTTPHeaderField: "Last-Modified"))
        return Response(data: body, validators: new, notModified: false)
    }

    /// For responses that are saved as they arrive (the direct feeds): the saved copy if it's
    /// fresh, otherwise a conditional request, saved on success.
    static func data(_ request: URLRequest, maxAge: TimeInterval, session: URLSession) async throws -> Data {
        guard let url = request.url?.absoluteString else { throw URLError(.badURL) }
        if let d = fresh(url, maxAge: maxAge) { return d }
        guard let r = await conditionalGet(request, session: session) else { throw URLError(.badServerResponse) }
        store(url, r.data, validators: r.validators)
        return r.data
    }
}
