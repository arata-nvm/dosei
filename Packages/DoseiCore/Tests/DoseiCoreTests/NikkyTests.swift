import XCTest

@testable import DoseiCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 決まった応答を返し、送られたリクエストを覚えておく
private final class FakeServer: @unchecked Sendable {
    var responses: [String: (status: Int, body: String)] = [:]
    private(set) var requests: [URLRequest] = []

    var sent: [String] { requests.map { "\($0.httpMethod!) \($0.url!.path)" } }

    var api: NikkyAPI {
        NikkyAPI(cookie: "session=a") { request in
            self.requests.append(request)
            let key = "\(request.httpMethod!) \(request.url!.path)"
            let r = self.responses[key] ?? (404, #"{"error":"NOT_FOUND"}"#)
            let response = HTTPURLResponse(
                url: request.url!, statusCode: r.status, httpVersion: nil, headerFields: nil)!
            return (Data(r.body.utf8), response)
        }
    }
}

final class NikkyTests: XCTestCase {
    private let day = DiaryDay(year: 2026, month: 11, day: 3)
    private let post = #"{"diaryDate":"2026-11-03","hash":"abc"}"#

    private func publish(
        _ content: String, previous: NikkyPublisher.Record?, server: FakeServer
    ) async throws -> NikkyPublisher.Outcome {
        try await NikkyPublisher.publish(content: content, date: day, previous: previous, api: server.api)
    }

    private func record(_ content: String) -> NikkyPublisher.Record {
        .init(date: "2026-11-03", slug: "2026-11-03-abc", content: content)
    }

    func testDocument() {
        XCTAssertEqual(
            NikkyDocument.json(from: "本文。\n\nhttps://open.spotify.com/track/3dPQuX8Gs42Y7b454ybpMR"),
            #"{"content":[{"content":[{"text":"本文。","type":"text"}],"type":"paragraph"},"#
                + #"{"attrs":{"originalUrl":"https://open.spotify.com/track/3dPQuX8Gs42Y7b454ybpMR","#
                + #""src":"https://open.spotify.com/embed/track/3dPQuX8Gs42Y7b454ybpMR"},"type":"embed"}],"#
                + #""type":"doc"}"#)
    }

    /// Nikky の日付は日本時間の正午で切り替わる
    func testDateChangesAtNoonInJapan() {
        let noon = ISO8601DateFormatter().date(from: "2026-11-03T12:00:00+09:00")!
        XCTAssertEqual(NikkyDate.day(for: noon).key, "2026-11-03")
        XCTAssertEqual(NikkyDate.day(for: noon.addingTimeInterval(-1)).key, "2026-11-02")
    }

    func testCreatesPublicPost() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":null}}"#),
            "POST /api/me/posts": (201, #"{"data":\#(post)}"#),
        ]
        let content = NikkyDocument.json(from: "起床。")
        let outcome = try await publish(content, previous: nil, server: server)
        XCTAssertEqual(outcome, .created(record(content)))
        let body = try JSONSerialization.jsonObject(with: server.requests[1].httpBody!) as! [String: Any]
        XCTAssertEqual(body["visibility"] as? String, "public")
        XCTAssertEqual(server.requests[1].value(forHTTPHeaderField: "Cookie"), "session=a")
    }

    func testUpdatesOwnPostKeepingVisibility() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#),
            "GET /api/me": (200, #"{"data":{"username":"arata"}}"#),
            "GET /api/users/arata/posts/2026-11-03-abc": (
                200, #"{"data":{"visibility":"private","canEdit":true,"images":[],"audio":null}}"#
            ),
            "PATCH /api/me/posts/2026-11-03-abc": (200, #"{"data":\#(post)}"#),
        ]
        let content = NikkyDocument.json(from: "新しい。")
        let outcome = try await publish(content, previous: record("古い"), server: server)
        XCTAssertEqual(outcome, .updated(record(content)))
        let body = try JSONSerialization.jsonObject(with: server.requests.last!.httpBody!) as! [String: Any]
        XCTAssertEqual(body["visibility"] as? String, "private")
    }

    func testSameContentSendsNothing() async throws {
        let server = FakeServer()
        let outcome = try await publish("x", previous: record("x"), server: server)
        XCTAssertEqual(outcome, .unchanged)
        XCTAssertEqual(server.sent, [])
    }

    func testDoesNotOverwritePostWrittenByHand() async throws {
        let server = FakeServer()
        server.responses = ["GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#)]
        let outcome = try await publish("x", previous: nil, server: server)
        XCTAssertEqual(outcome, .writtenByHand)
        XCTAssertEqual(server.sent, ["GET /api/me/posts/today"])
    }

    func testDoesNotRecreateDeletedPost() async throws {
        let server = FakeServer()
        server.responses = ["GET /api/me/posts/today": (200, #"{"data":{"item":null}}"#)]
        let outcome = try await publish("y", previous: record("x"), server: server)
        XCTAssertEqual(outcome, .deleted)
        XCTAssertEqual(server.sent, ["GET /api/me/posts/today"])
    }

    func testDoesNotRemovePhotos() async throws {
        let server = FakeServer()
        server.responses = [
            "GET /api/me/posts/today": (200, #"{"data":{"item":\#(post)}}"#),
            "GET /api/me": (200, #"{"data":{"username":"arata"}}"#),
            "GET /api/users/arata/posts/2026-11-03-abc": (
                200, #"{"data":{"visibility":"public","canEdit":true,"images":[{"url":"u"}],"audio":null}}"#
            ),
        ]
        let outcome = try await publish("y", previous: record("x"), server: server)
        XCTAssertEqual(outcome, .locked)
    }

    func testLoggedOut() async throws {
        let server = FakeServer()
        server.responses = ["GET /api/me/posts/today": (401, #"{"error":"UNAUTHORIZED"}"#)]
        do {
            _ = try await publish("x", previous: nil, server: server)
            XCTFail("エラーになるはず")
        } catch let error as NikkyAPI.APIError {
            XCTAssertTrue(error.isLoggedOut)
        }
    }

    func testMergeSetCookie() {
        let url = NikkyAPI.baseURL
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["Set-Cookie": "session=b; Path=/; Max-Age=3600; Secure; HttpOnly"])!
        XCTAssertEqual(NikkyAPI.merge("session=a; other=1", with: response, url: url), "other=1; session=b")
    }
}
