import XCTest
@testable import PlainNotch

final class EditorTabTests: XCTestCase {
    private let id = "0f8a3c52-7d1e-4b96-a2c4-6e5d9b1f7a30"

    private func session(id: String? = nil, agent: Agent = .claude, cwd: String = "/Users/me/Projects/My_App",
                         bundle: String? = "com.microsoft.VSCode", term: String? = nil) -> Session {
        var s = Session(id: id ?? self.id, agent: agent)
        s.cwd = cwd
        s.hostBundleID = bundle
        s.termProgram = term
        s.transcriptPath = "/Users/me/.claude/projects/-Users-me-Projects-My-App/\(self.id).jsonl"
        return s
    }

    func testOpensTheSessionsTab() {
        let tab = EditorTab(session())
        XCTAssertEqual(tab?.folder.path, "/Users/me/Projects/My_App")
        XCTAssertEqual(tab?.link.absoluteString, "vscode://anthropic.claude-code/open?session=\(id)")
    }

    func testFindsTheProjectWhenTheAgentMovedToASubfolder() {
        XCTAssertEqual(EditorTab(session(cwd: "/Users/me/Projects/My_App/src/ui"))?.folder.path, "/Users/me/Projects/My_App")
    }

    func testNoTabWhenTheAgentLeftTheProject() {
        XCTAssertNil(EditorTab(session(cwd: "/tmp")))
    }

    func testClaudeInATerminalKeepsItsTerminal() {
        XCTAssertNil(EditorTab(session(term: "vscode")))
        XCTAssertNil(EditorTab(session(bundle: "com.apple.Terminal", term: "Apple_Terminal")))
    }

    func testOnlyClaudeSessionsWithARealID() {
        XCTAssertNil(EditorTab(session(agent: .codex)))
        XCTAssertNil(EditorTab(session(id: "demo-1")))
    }
}
