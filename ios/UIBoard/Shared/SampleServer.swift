import SwiftUI
import os

/// Answers every request the app makes with the sample, so nothing reaches the network.
enum SampleServer {
    nonisolated(unsafe) static var sample = Sample()
    /// Stands in for the webcam's still.
    nonisolated(unsafe) static var still: Data?
    /// The files the app asked for since `show`, such as "2026-06-22.json", in order.
    private static let log = OSAllocatedUnfairLock(initialState: [String]())
    static var answered: [String] { log.withLock { $0 } }
    static let base = "https://ui-board.invalid"

    /// Starts over with a sample: what the server answers, and the copy the app has saved.
    static func show(_ s: Sample) {
        sample = s
        log.withLock { $0 = [] }
        ResponseCache.dir = FileManager.default.temporaryDirectory.appendingPathComponent("responses")
        try? FileManager.default.removeItem(at: ResponseCache.dir)
        try! FileManager.default.createDirectory(at: ResponseCache.dir, withIntermediateDirectories: true)
        guard s.data != .none, let url = API.latestURL?.absoluteString else { return }
        ResponseCache.store(url, s.json())
        // The app reads the time it was saved from the file.
        for f in try! FileManager.default.contentsOfDirectory(atPath: ResponseCache.dir.path) {
            try! FileManager.default.setAttributes([.modificationDate: s.data == .offline ? Sample.savedAt : FixedClock.now],
                                                   ofItemAtPath: ResponseCache.dir.appendingPathComponent(f).path)
        }
        ResponseCache.store(base + "/v1/bay.json", s.bay)
    }

    static func record(_ url: URL) { log.withLock { $0.append(url.lastPathComponent) } }

    static func answer(_ url: URL) -> Data? {
        if url.host == "i.ytimg.com" { return still }
        guard url.absoluteString.hasPrefix(base), sample.data == .online else { return nil }
        switch url.lastPathComponent {
        case "latest.json": return sample.json()
        case "bay.json": return sample.bay
        default:
            let day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.timeZone = sfTimeZone; day.dateFormat = "yyyy-MM-dd'.json'"
            guard let t = day.date(from: url.lastPathComponent) else { return nil }
            let h = (t.timeIntervalSince(FixedClock.now) / 3600)
            return sample.json(from: h - 12, to: h + 36)
        }
    }
}

extension URLSession {
    /// Stands in for Apple's, which the app makes every request with.
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url, let data = SampleServer.answer(url) else { throw URLError(.notConnectedToInternet) }
        SampleServer.record(url)
        return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
