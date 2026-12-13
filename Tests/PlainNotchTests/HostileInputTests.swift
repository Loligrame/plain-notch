import XCTest
@testable import PlainNotch

/// The server takes JSON from any process on this Mac: nothing in it may crash or hang the app.
@MainActor
final class HostileInputTests: XCTestCase {
    private func event(_ json: [String: Any], query: [String: String] = [:]) throws -> HookEvent {
        let all = ["session_id": "s1", "cwd": "/tmp/project"].merging(json) { $1 }
        return try XCTUnwrap(HookEvent(data: JSONSerialization.data(withJSONObject: all), query: query))
    }

    func testWrongTypesAreIgnored() throws {
        let store = SessionStore()
        let junk: [Any] = [NSNull(), 1, -1.5, "x", [1, 2], ["a": ["b": 1]], true]
        for name in ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Notification",
                     "PreCompact", "Stop", "StopFailure", "AgentResponse", "Interrupt", "Nonsense"] {
            for value in junk {
                var json: [String: Any] = ["hook_event_name": name]
                for key in ["cwd", "tool_name", "tool_input", "message", "prompt", "error", "error_details", "status",
                            "transcript_path", "permission_suggestions", "last_assistant_message", "notification_type"] { json[key] = value }
                store.handle(try event(json))
                json["cursor_version"] = value
                json["workspace_roots"] = value
                json["model_params"] = value
                json["input_tokens"] = value
                store.handle(try event(json, query: ["agent": "cursor"]))
            }
        }
        XCTAssertEqual(store.sessions.count, 1)
    }

    func testBodiesThatAreNotAnEventAreRejected() {
        for body in ["", "null", "[]", "1", "{}", #"{"hook_event_name":5}"#, "{\"hook_event_name\":\"Stop\"", "\u{0}"] {
            XCTAssertNil(HookEvent(data: Data(body.utf8)), body)
        }
    }

    /// Runs in a process of its own, because the bug stops the whole test run.
    func testAHugeTaskNumberDoesNotCrash() throws {
        try assertChildSurvives("childHugeTaskNumber")
    }

    func testChild_childHugeTaskNumber() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PLAIN_NOTCH_CHILD"] == "childHugeTaskNumber")
        let store = SessionStore()
        store.handle(try event(["hook_event_name": "PreToolUse", "tool_name": "TaskUpdate",
                                "tool_input": ["taskId": "9223372036854775807", "status": "pending"]]))
        store.handle(try event(["hook_event_name": "PreToolUse", "tool_name": "TaskCreate", "tool_input": [:] as [String: Any]]))
    }

    private func assertChildSurvives(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["-XCTest", "PlainNotchTests.HostileInputTests/testChild_\(name)", Bundle(for: Self.self).bundlePath]
        child.environment = ProcessInfo.processInfo.environment.merging(["PLAIN_NOTCH_CHILD": name]) { $1 }
        let output = Pipe()
        child.standardError = output
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        XCTAssertTrue(text.contains("Executed 1 test") || child.terminationReason == .uncaughtSignal, "the child did not run: \(text)", file: file, line: line)
        XCTAssertNotEqual(child.terminationReason, .uncaughtSignal, "crashed with signal \(child.terminationStatus)", file: file, line: line)
    }

    func testOddFoldersDoNotHangAClick() {
        for cwd in ["", ".", "..", "/", "//", "/..", "../../..", "~", "a", "/tmp/\u{0}x", String(repeating: "/a", count: 5000)] {
            var session = Session(id: UUID().uuidString)
            session.cwd = cwd
            session.hostBundleID = "com.microsoft.VSCode"
            session.transcriptPath = "/x/no-such-project/a.jsonl"
            XCTAssertNil(EditorTab(session), String(cwd.prefix(20)))
        }
    }

    func testImpossibleResetTimesCanBeShown() {
        let store = UsageStore(load: false)
        for value in ["1e300", "-1e300", "0", "\"nan\"", "\"inf\"", "\"2099-01-01T00:00:00Z\"", "[]", "null"] {
            store.ingestClaudeStatusLine(Data(#"{"rate_limits":{"five_hour":{"used_percentage":5,"resets_at":\#(value)}}}"#.utf8))
            XCTAssertNotNil(store.claude?.fiveHour, value)
            if let date = store.claude?.fiveHour?.resetsAt { XCTAssertFalse(UsageMeter.time(date).isEmpty, value) }
            store.checkResets()
        }
    }

    func testHostileRequestsAreParsedSafely() {
        for text in ["\r\n\r\n", "POST\r\n\r\n", "POST /event HTTP/1.1\r\nContent-Length: 9223372036854775807\r\n\r\n{}"] {
            XCTAssertNil(HTTPRequest(parsing: Data(text.utf8)), text)
        }
        for text in ["POST ? HTTP/1.1\r\n\r\n", "POST /event?%zz&&=&a HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\nContent-Length: -5\r\n\r\n",
                     "GET / HTTP/1.1\r\nContent-Length: 99999999999999999999\r\n:\r\n\r\n"] {
            XCTAssertNotNil(HTTPRequest(parsing: Data(text.utf8)), text)
        }
    }
}
