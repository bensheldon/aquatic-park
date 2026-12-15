import XCTest
@testable import AquaticPark

/// Conditional requests (ios/BEHAVIOR.md, "Data"). A stub server stands in for the network.
final class ResponseCacheTests: XCTestCase {
    let url = "https://example.com/v1/latest.json"
    let lastModified = "Mon, 14 Dec 2026 20:00:00 GMT"
    var session: URLSession!

    override func setUp() {
        ResponseCache.dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: ResponseCache.dir, withIntermediateDirectories: true)
        StubServer.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        session = URLSession(configuration: config)
    }

    var request: URLRequest { URLRequest(url: URL(string: url)!) }
    func text(_ d: Data?) -> String? { d.map { String(decoding: $0, as: UTF8.self) } }

    func testFirstRequestIsPlainAndKeepsBothValidators() async {
        StubServer.respond(200, body: "v1", headers: ["ETag": "\"a\"", "Last-Modified": lastModified])
        let r = await ResponseCache.conditionalGet(request, session: session)
        XCTAssertEqual(text(r?.data), "v1")
        XCTAssertNil(StubServer.lastRequest?.value(forHTTPHeaderField: "If-None-Match"))
        XCTAssertNil(StubServer.lastRequest?.value(forHTTPHeaderField: "If-Modified-Since"))
        ResponseCache.store(url, r!.data, validators: r!.validators)
        XCTAssertEqual(ResponseCache.validators(url), .init(etag: "\"a\"", lastModified: lastModified))
    }

    func testSendsBothValidatorsAndReusesTheSavedCopyOn304() async {
        ResponseCache.store(url, Data("saved".utf8), validators: .init(etag: "\"a\"", lastModified: lastModified))
        StubServer.respond(304)
        let r = await ResponseCache.conditionalGet(request, session: session)
        XCTAssertEqual(StubServer.lastRequest?.value(forHTTPHeaderField: "If-None-Match"), "\"a\"")
        XCTAssertEqual(StubServer.lastRequest?.value(forHTTPHeaderField: "If-Modified-Since"), lastModified)
        XCTAssertEqual(r?.notModified, true)
        XCTAssertEqual(text(r?.data), "saved")
        XCTAssertEqual(r?.validators, .init(etag: "\"a\"", lastModified: lastModified))
    }

    func testANewVersionReplacesBothValidators() async {
        ResponseCache.store(url, Data("old".utf8), validators: .init(etag: "\"a\"", lastModified: lastModified))
        StubServer.respond(200, body: "new", headers: ["ETag": "\"b\"", "Last-Modified": "Mon, 14 Dec 2026 21:00:00 GMT"])
        let r = await ResponseCache.conditionalGet(request, session: session)
        XCTAssertEqual(r?.notModified, false)
        XCTAssertEqual(text(r?.data), "new")
        XCTAssertEqual(r?.validators, .init(etag: "\"b\"", lastModified: "Mon, 14 Dec 2026 21:00:00 GMT"))
    }

    func testAnErrorReturnsNilAndKeepsTheSavedCopy() async {
        ResponseCache.store(url, Data("saved".utf8), validators: .init(etag: "\"a\""))
        StubServer.respond(503)
        let r = await ResponseCache.conditionalGet(request, session: session)
        XCTAssertNil(r)
        XCTAssertEqual(text(ResponseCache.lastGood(url)), "saved")
    }

    func testAFreshCopyIsUsedWithoutARequest() async throws {
        ResponseCache.store(url, Data("saved".utf8))
        let d = try await ResponseCache.data(request, maxAge: 60, session: session)
        XCTAssertEqual(text(d), "saved")
        XCTAssertNil(StubServer.lastRequest)
    }
}

/// Answers every request with one canned response, and remembers the last request.
final class StubServer: URLProtocol {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var headers: [String: String] = [:]
    nonisolated(unsafe) static var lastRequest: URLRequest?

    static func reset() { status = 200; body = Data(); headers = [:]; lastRequest = nil }
    static func respond(_ status: Int, body: String = "", headers: [String: String] = [:]) {
        self.status = status; self.body = Data(body.utf8); self.headers = headers
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let resp = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: "HTTP/1.1", headerFields: Self.headers)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
