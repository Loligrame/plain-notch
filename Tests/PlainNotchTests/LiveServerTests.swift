import XCTest
@testable import PlainNotch

/// The real server on a free port, with requests like the hooks and like a web page.
final class LiveServerTests: XCTestCase {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var names: [String] = []
        func add(_ name: String) { lock.withLock { names.append(name) } }
        var all: [String] { lock.withLock { names } }
    }

    private var server: EventServer!
    private let events = Box()
    private let quits = Box()

    override func setUp() async throws {
        server = EventServer(port: try Self.freePort()) { [events] in events.add($0.name) }
        server.onQuit = { [quits] in quits.add("quit") }
        server.onPermission = { event, reply in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { reply(event.toolName == "Bash" ? "token {}" : nil) }
        }
        try server.start()
        for _ in 0..<50 {
            if (try? await send("GET", "/health"))?.status == 200 { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("server did not start")
    }

    override func tearDown() { server.stop() }

    private static func freePort() throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, length) == 0 && getsockname(fd, $0, &length) == 0 }
        }
        try XCTSkipUnless(bound, "no free port")
        return UInt16(bigEndian: address.sin_port)
    }

    private func send(_ method: String, _ path: String, _ body: String = "", headers: [String: String] = [:]) async throws -> (status: Int, body: String) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)\(path)")!, timeoutInterval: 5)
        request.httpMethod = method
        if method == "POST" { request.httpBody = Data(body.utf8) }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
    }

    func testEventsArriveAndGarbageIsRefused() async throws {
        let good = try await send("POST", "/event?src=plainnotch", #"{"hook_event_name":"Stop","session_id":"a"}"#)
        XCTAssertEqual(good.status, 200)
        let bad = try await send("POST", "/event", "{ oops")
        XCTAssertEqual(bad.status, 400)
        let unknown = try await send("GET", "/nope")
        XCTAssertEqual(unknown.status, 404)
        XCTAssertEqual(events.all, ["Stop"])
    }

    func testALargeEventArrivesWhole() async throws {
        let big = String(repeating: "é", count: 1_000_000)
        let reply = try await send("POST", "/event", #"{"hook_event_name":"PostToolUse","x":"\#(big)"}"#)
        XCTAssertEqual(reply.status, 200)
        XCTAssertEqual(events.all, ["PostToolUse"])
    }

    func testAWebPageCanNeitherQuitNorSendEvents() async throws {
        for path in ["/quit", "/event", "/permission", "/usage", "/settings"] {
            let reply = try await send("POST", path, #"{"hook_event_name":"Stop"}"#, headers: ["Origin": "https://evil.example"])
            XCTAssertEqual(reply.status, 403, path)
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(events.all, [])
        XCTAssertEqual(quits.all, [])
    }

    func testThePermissionHookWaitsForTheAnswer() async throws {
        let allowed = try await send("POST", "/permission", #"{"hook_event_name":"PermissionRequest","tool_name":"Bash"}"#)
        XCTAssertEqual(allowed.body, "token {}")
        let undecided = try await send("POST", "/permission", #"{"hook_event_name":"PermissionRequest","tool_name":"Edit"}"#)
        XCTAssertEqual(undecided.status, 200)
        XCTAssertEqual(undecided.body, "")
    }
}
