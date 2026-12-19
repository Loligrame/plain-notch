import XCTest
@testable import PlainNotch

/// Behaviour the README describes: the logo, the number, the cards, the session click.
@MainActor
final class NotchBehaviourTests: XCTestCase {
    private var approvals: ApprovalCenter!
    private var model: NotchViewModel!
    private var store: SessionStore { model.store }

    override func setUp() async throws {
        approvals = ApprovalCenter()
        model = NotchViewModel(store: SessionStore(), media: NowPlaying(observeSystem: false), approvals: approvals)
        model.hasPhysicalNotch = true
        model.store.onChange = { [weak model] in model?.recompute() }
        model.store.onTransition = { [weak model] in model?.handle($0) }
        model.usage.set(AgentUsage(fiveHour: UsageWindow(usedPercent: 36, resetsAt: Date().addingTimeInterval(3600))), for: .claude)
    }

    private func event(_ name: String, _ id: String = "a", _ extra: [String: Any] = [:]) throws -> HookEvent {
        let json = ["hook_event_name": name, "session_id": id, "cwd": "/tmp/\(id)"].merging(extra) { $1 }
        return try XCTUnwrap(HookEvent(data: JSONSerialization.data(withJSONObject: json)))
    }

    private func ask(_ id: String, _ command: String, description: String? = nil, reply: @escaping (String?) -> Void = { _ in }) throws {
        var input = ["command": command]
        input["description"] = description
        let request = try event("PermissionRequest", id, ["tool_name": "Bash", "tool_input": input])
        store.handle(request)
        approvals.add(request, reply: reply)
    }

    // MARK: Logo

    func testTheLogoFollowsOneSession() throws {
        store.handle(try event("UserPromptSubmit"))
        XCTAssertEqual(model.compactSession?.state, .thinking)
        store.handle(try event("Notification", "a", ["message": "Claude needs your permission"]))
        XCTAssertEqual(model.compactSession?.statusTitle, "Waiting for you")
        store.handle(try event("StopFailure", "a", ["error": "rate_limit"]))
        XCTAssertEqual(model.compactSession?.statusTitle, "Error")
        store.handle(try event("SessionEnd"))
        XCTAssertNil(model.compactSession)
    }

    /// README: "Red: a session stopped on an error". Another session finishing must not turn it green.
    func testAnErrorIsNotHiddenByAnotherSessionThatFinished() throws {
        store.handle(try event("UserPromptSubmit", "a"))
        store.handle(try event("UserPromptSubmit", "b"))
        store.handle(try event("StopFailure", "a", ["error": "rate_limit"]))
        store.handle(try event("Stop", "b"))
        XCTAssertEqual(model.compactSession?.statusTitle, "Error")
    }

    // MARK: Opening and closing

    func testACardThatArrivesWhileTheListIsOpenGivesTheListBack() throws {
        XCTAssertTrue(model.openOnClick())
        store.handle(try event("UserPromptSubmit"))
        store.handle(try event("Stop"))
        XCTAssertEqual(model.presentation, .celebrating)
        model.dismissFlash()
        XCTAssertEqual(model.presentation, .expanded)
        model.isHovering = false
        XCTAssertEqual(model.presentation, .compact)
    }

    func testTheListOpensAgainAfterACard() throws {
        store.handle(try event("UserPromptSubmit"))
        store.handle(try event("Stop"))
        XCTAssertFalse(model.openOnClick())
        model.dismissFlash()
        XCTAssertEqual(model.presentation, .compact)
        XCTAssertTrue(model.openOnClick())
    }

    func testClosingTheChatFoldsTheNotchOnceThePointerLeft() throws {
        store.handle(try event("SessionStart"))
        XCTAssertTrue(model.openOnClick())
        model.openChat(try XCTUnwrap(store.sessions["a"]))
        XCTAssertEqual(model.presentation, .chat)
        model.isHovering = false
        XCTAssertEqual(model.presentation, .chat)
        model.closeChat()
        XCTAssertEqual(model.presentation, .compact)
    }

    // MARK: Allow / deny

    func testAllowAnswersTheHookThatAsked() throws {
        var answer: String?
        try ask("a", "swift test") { answer = $0 }
        XCTAssertEqual(model.presentation, .attention)
        model.decide(try XCTUnwrap(model.attentionApproval), .allow)
        XCTAssertTrue(try XCTUnwrap(answer).contains(#""behavior":"allow""#))
        XCTAssertNotEqual(model.presentation, .attention)
    }

    // MARK: Questions (AskUserQuestion)

    private let questions: [[String: Any]] = [
        ["question": "Which colour?", "header": "Colour", "multiSelect": false,
         "options": [["label": "Amber", "description": "warm"], ["label": "Blue", "description": "cold"]]],
        ["question": "Which sizes?", "header": "Sizes", "multiSelect": true,
         "options": [["label": "S", "description": ""], ["label": "M", "description": ""], ["label": "L", "description": ""]]],
    ]

    private func askQuestions(reply: @escaping (String?) -> Void = { _ in }) throws {
        let request = try event("PermissionRequest", "a", ["tool_name": "AskUserQuestion", "tool_input": ["questions": questions]])
        store.handle(request)
        approvals.add(request, reply: reply)
    }

    func testAQuestionShowsTheQuestionAndItsChoices() throws {
        try askQuestions()
        let approval = try XCTUnwrap(model.attentionApproval)
        XCTAssertEqual(approval.questions.map(\.text), ["Which colour?", "Which sizes?"])
        XCTAssertEqual(approval.questions.map(\.options), [["Amber", "Blue"], ["S", "M", "L"]])
        XCTAssertEqual(approval.questions.map(\.multiSelect), [false, true])
        XCTAssertEqual(store.sessions["a"]?.statusDetail, "Which colour?")
    }

    /// Answers go back as the tool's input: question text → chosen label(s), joined with ", " (Agent SDK docs).
    func testAnswersInTheNotchGoBackToClaude() throws {
        var answer: String?
        try askQuestions { answer = $0 }
        model.decide(try XCTUnwrap(model.attentionApproval), .answer(["Which colour?": "Blue", "Which sizes?": "S, L"]))
        let raw = try XCTUnwrap(answer)
        let json = try XCTUnwrap(raw.split(separator: " ", maxSplits: 1).last)
        let output = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let decision = try XCTUnwrap((output["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any])
        XCTAssertEqual(decision["behavior"] as? String, "allow")
        let input = try XCTUnwrap(decision["updatedInput"] as? [String: Any])
        XCTAssertEqual(input["answers"] as? [String: String], ["Which colour?": "Blue", "Which sizes?": "S, L"])
        XCTAssertEqual((input["questions"] as? [[String: Any]])?.count, 2)
        XCTAssertNotEqual(model.presentation, .attention)
    }

    func testTheOtherWaitingRequestComesBackAfterAnAnswer() throws {
        try ask("a", "swift test")
        try ask("b", "swift build")
        model.decide(try XCTUnwrap(model.attentionApproval), .allow)
        XCTAssertEqual(approvals.pending.map(\.sessionID), ["a"])
        XCTAssertEqual(model.presentation, .attention, "session a still waits, but has no card with Allow / Deny")
        XCTAssertEqual(model.attentionApproval?.sessionID, "a")
    }

    /// The description is written by the agent; the command is what runs.
    func testThePermissionCardShowsTheCommandItself() throws {
        try ask("a", "rm -rf build", description: "List the files")
        XCTAssertTrue(try XCTUnwrap(store.sessions["a"]?.statusDetail).contains("rm -rf build"), store.sessions["a"]?.statusDetail ?? "")
    }

    func testASecondRequestOfTheSameSessionShowsItsOwnCommand() throws {
        try ask("a", "rm -rf build")
        try ask("a", "swift build")
        model.decide(try XCTUnwrap(model.attentionApproval), .allow)
        XCTAssertEqual(model.presentation, .attention)
        XCTAssertEqual(model.attentionApproval?.question, "May I use Bash: rm -rf build?")
        XCTAssertEqual(store.sessions["a"]?.statusDetail, "May I use Bash: rm -rf build?")
        model.dismissFlash()
        XCTAssertNotEqual(model.presentation, .attention)
        XCTAssertTrue(approvals.pending.isEmpty)
    }

    func testEveryLineOfTheCommandIsShown() throws {
        try ask("a", "echo hi\nrm -rf build")
        XCTAssertEqual(store.sessions["a"]?.statusDetail, "May I use Bash: echo hi ⏎ rm -rf build?")
    }

    // MARK: Usage

    private func ingest(_ json: String) { model.usage.ingestClaudeStatusLine(Data(json.utf8)) }

    /// An old terminal redraws its status line with the limits of its last answer, whose window is over.
    func testAnExpiredWindowDoesNotReplaceTheCurrentOne() {
        let now = Date().timeIntervalSince1970
        ingest(#"{"rate_limits":{"five_hour":{"used_percentage":60,"resets_at":\#(now + 3600)}}}"#)
        ingest(#"{"rate_limits":{"five_hour":{"used_percentage":90,"resets_at":\#(now - 600)}}}"#)
        XCTAssertEqual(model.closedUsage?.fiveHour?.current.usedPercent, 60)
    }

    func testTheSettingHidesTheUsage() {
        UserDefaults.standard.set(false, forKey: Preferences.Key.usageEnabled)
        defer { UserDefaults.standard.removeObject(forKey: Preferences.Key.usageEnabled) }
        XCTAssertNil(model.closedUsage)
    }

    // MARK: Session click

    /// Claude replaces every UTF-16 unit that isn't a letter or digit, so an emoji gives two dashes.
    func testAProjectFolderWithAnEmojiOpensItsTab() {
        var session = Session(id: UUID().uuidString)
        session.cwd = "/Users/me/🚀app"
        session.hostBundleID = "com.microsoft.VSCode"
        session.transcriptPath = "/Users/me/.claude/projects/-Users-me---app/x.jsonl"
        XCTAssertEqual(EditorTab(session)?.folder.path, "/Users/me/🚀app")
    }

    func testAnAccentInTheFolderNameIsFine() {
        var session = Session(id: UUID().uuidString)
        session.cwd = "/Users/me/Été 2026"
        session.hostBundleID = "com.microsoft.VSCode"
        session.transcriptPath = "/Users/me/.claude/projects/-Users-me--t--2026/x.jsonl"
        XCTAssertEqual(EditorTab(session)?.folder.path, "/Users/me/Été 2026")
    }
}
