import XCTest
@testable import PlainNotch

final class ServerTests: XCTestCase {
    private func parse(_ text: String) -> HTTPRequest? { HTTPRequest(parsing: Data(text.utf8)) }

    func testParsesACurlRequest() throws {
        let request = try XCTUnwrap(parse("POST /event?src=plainnotch&agent=codex HTTP/1.1\r\nHost: x\r\nContent-Length: 2\r\n\r\n{}"))
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/event")
        XCTAssertEqual(request.query["agent"], "codex")
        XCTAssertEqual(request.body, Data("{}".utf8))
        XCTAssertFalse(request.isFromBrowser)
    }

    func testWaitsForTheWholeBody() {
        XCTAssertNil(parse("POST /event HTTP/1.1\r\nContent-Length: 10\r\n\r\n{}"))
        XCTAssertNil(parse("POST /event HTTP/1.1\r\n"))
    }

    func testWebPagesAreRecognised() {
        XCTAssertEqual(parse("POST /quit HTTP/1.1\r\nOrigin: https://evil.example\r\n\r\n")?.isFromBrowser, true)
        XCTAssertEqual(parse("POST /quit HTTP/1.1\r\nSec-Fetch-Site: cross-site\r\n\r\n")?.isFromBrowser, true)
    }

    func testDoesNotShareItsIdentityWithNosyNotch() {
        XCTAssertNotEqual(EventServer.defaultPort, 7823)
        XCTAssertFalse(HookInstaller.marker.contains("nosynotch"))
    }
}
