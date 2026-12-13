import XCTest
@testable import PlainNotch

/// Several sessions in one folder: each one shows its own title.
@MainActor
final class SessionNameTests: XCTestCase {
    private var file: URL!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("plain-notch-\(UUID().uuidString).jsonl")
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: file) }

    private func write(_ lines: [String]) throws { try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file) }

    func testTheLastTitleCounts() throws {
        try write([#"{"type":"ai-title","aiTitle":"First idea"}"#, #"{"type":"ai-title","aiTitle":"Fix the parser"}"#])
        XCTAssertEqual(ChatTranscript.title(at: file.path), "Fix the parser")
    }

    func testANameYouGaveWinsOverClaudesTitle() throws {
        try write([#"{"type":"custom-title","customTitle":"My name"}"#, #"{"type":"ai-title","aiTitle":"Fix the parser"}"#])
        XCTAssertEqual(ChatTranscript.title(at: file.path), "My name")
    }

    func testAMessageAboutTitlesIsNotATitle() throws {
        try write([#"{"type":"user","message":{"role":"user","content":"\"ai-title\""},"aiTitle":"no"}"#,
                   #"{"type":"ai-title","aiTitle":"  "}"#, "not json \"ai-title\""])
        XCTAssertNil(ChatTranscript.title(at: file.path))
        XCTAssertNil(ChatTranscript.title(at: "/no/such/file"))
    }

    func testASessionShowsItsTitleAndTheFolderUntilThen() async throws {
        let store = SessionStore()
        func send(_ name: String) throws {
            let json = ["hook_event_name": name, "session_id": "a", "cwd": "/tmp/My_App", "transcript_path": file.path]
            store.handle(try XCTUnwrap(HookEvent(data: JSONSerialization.data(withJSONObject: json))))
        }
        try send("UserPromptSubmit")
        XCTAssertEqual(store.sessions["a"]?.name, "My_App")
        try write([#"{"type":"ai-title","aiTitle":"Fix the parser"}"#])
        try send("PreToolUse")
        for _ in 0..<100 where store.sessions["a"]?.title == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(store.sessions["a"]?.name, "Fix the parser")
    }
}
