import XCTest
@testable import PlainNotch

/// Installs and removes the hooks in a throw-away home folder. Never touches the real one: every test stops in
/// `setUp` unless all paths point into the temporary folder.
final class HookInstallerTests: XCTestCase {
    private var home: URL!
    private var settings: URL { home.appendingPathComponent(".claude/settings.json") }
    private var codex: URL { home.appendingPathComponent(".codex/hooks.json") }
    private var cursor: URL { home.appendingPathComponent(".cursor/hooks.json") }
    private static let variables = ["CFFIXED_USER_HOME", "CLAUDE_CONFIG_DIR", "CODEX_HOME"]
    private var before: [String: String?] = [:]

    private struct UnsafeHome: Error {}

    override func setUpWithError() throws {
        continueAfterFailure = false
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("plain-notch-\(UUID().uuidString)")
        for folder in [".claude", ".codex", ".cursor"] {
            try FileManager.default.createDirectory(at: temp.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        home = temp
        for name in Self.variables { before[name] = ProcessInfo.processInfo.environment[name] }
        setenv("CFFIXED_USER_HOME", temp.path, 1)
        unsetenv("CLAUDE_CONFIG_DIR")
        unsetenv("CODEX_HOME")
        let touched = HookInstaller.settingsURLs + [HookInstaller.Codex.hooksURL, HookInstaller.Cursor.hooksURL, ApprovalToken.url]
        guard touched.allSatisfy({ $0.path.hasPrefix(temp.path + "/") }) else { throw UnsafeHome() }
        // The token is read once per process, so the CLI has to find the same one in each new home.
        try FileManager.default.createDirectory(at: ApprovalToken.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(ApprovalToken.value.utf8).write(to: ApprovalToken.url)
        Preferences.register()
    }

    override func tearDown() {
        for (name, value) in before {
            if let value { setenv(name, value, 1) } else { unsetenv(name) }
        }
        if let home { try? FileManager.default.removeItem(at: home) }
    }

    private func write(_ object: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: object).write(to: url)
    }

    private func read(_ url: URL) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
    }

    private func statusLine() throws -> String? {
        (try read(settings)["statusLine"] as? [String: Any])?["command"] as? String
    }

    private let yours: [String: Any] = [
        "model": "opus",
        "statusLine": ["type": "command", "command": "echo \"it's $HOME\"", "padding": 0],
        "hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]],
    ]

    func testRemovingTheHooksGivesYourSettingsBack() throws {
        try write(yours, to: settings)
        try HookInstaller.install(port: 7824)
        XCTAssertTrue(HookInstaller.isInstalled)
        try HookInstaller.uninstall()
        XCTAssertEqual(try read(settings), yours as NSDictionary)
    }

    func testTheAppAndTheCLIWriteTheSameHooks() throws {
        let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
            .first(where: FileManager.default.isExecutableFile(atPath:)) ?? Self.nodeOnPath()
        guard let node else { throw XCTSkip("no node") }
        try write(yours, to: settings)
        try HookInstaller.install(port: 7824)
        try HookInstaller.Codex.install(port: 7824)
        try HookInstaller.Cursor.install(port: 7824)
        let files = [settings, codex, cursor]
        let app = try files.map(read)

        try write(yours, to: settings)
        for file in [codex, cursor] { try FileManager.default.removeItem(at: file) }
        let cli = Process()
        cli.executableURL = URL(fileURLWithPath: node)
        cli.arguments = [URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../bin/plain-notch.js").standardizedFileURL.path, "hooks"]
        cli.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        cli.standardOutput = FileHandle.nullDevice
        try cli.run()
        cli.waitUntilExit()
        XCTAssertEqual(cli.terminationStatus, 0)
        for (file, expected) in zip(files, app) { XCTAssertEqual(try read(file), expected, file.lastPathComponent) }
    }

    private static func nodeOnPath() -> String? {
        (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/node" }
            .first(where: FileManager.default.isExecutableFile(atPath:))
    }

    /// Nosy Notch installed last: its status line contains ours, which contains yours.
    func testRemovingOursFromInsideNosyNotchsStatusLineKeepsYours() throws {
        try write(yours, to: settings)
        try HookInstaller.install(port: 7824)
        var both = try XCTUnwrap(read(settings) as? [String: Any])
        both["statusLine"] = ["type": "command", "command": nosyWrapped(try XCTUnwrap(statusLine())), "padding": 0]
        try write(both, to: settings)

        try HookInstaller.uninstall()
        let left = try XCTUnwrap(statusLine(), "the whole status line is gone")
        XCTAssertTrue(left.contains("echo \"it's $HOME\""), left)
        XCTAssertTrue(left.contains("/usage?src=nosynotch"), left)
    }

    func testReconnectingInsideNosyNotchsStatusLineKeepsYours() throws {
        try write(yours, to: settings)
        try HookInstaller.install(port: 7824)
        var both = try XCTUnwrap(read(settings) as? [String: Any])
        both["statusLine"] = ["type": "command", "command": nosyWrapped(try XCTUnwrap(statusLine())), "padding": 0]
        try write(both, to: settings)

        try HookInstaller.install(port: 7824)
        let left = try XCTUnwrap(statusLine())
        XCTAssertTrue(left.contains("echo \"it's $HOME\""), left)
    }

    /// What Nosy Notch 0.4.0 writes (`wrapStatusLine` in its bin/nosynotch.js).
    private func nosyWrapped(_ original: String) -> String {
        "nosynotch_in=$(cat); printf '%s\\n' \"$nosynotch_in\" | { curl -s -m 1 -X POST -H 'Content-Type: application/json' "
            + "-H 'Expect:' --data-binary @- 'http://127.0.0.1:7823/usage?src=nosynotch' >/dev/null 2>&1; true; }; "
            + "printf '%s\\n' \"$nosynotch_in\" | {\n\(original)\n}"
    }

    /// People keep settings.json in a dotfiles repository and link to it.
    func testASymlinkedSettingsFileStaysALink() throws {
        let real = home.appendingPathComponent("dotfiles-settings.json")
        try write(yours, to: real)
        try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: real)
        try HookInstaller.install(port: 7824)
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: settings.path), "the link was replaced by a file")
        XCTAssertNotNil((try read(real)["hooks"] as? [String: Any])?["PreToolUse"], "the linked file was not updated")
    }

    func testPrivateSettingsStayPrivate() throws {
        try write(yours, to: settings)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settings.path)
        try HookInstaller.install(port: 7824)
        for file in [settings, settings.appendingPathExtension("plainnotch.bak")] {
            let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
            XCTAssertEqual(mode, 0o600, file.lastPathComponent)
        }
    }

    func testBrokenSettingsAreLeftAlone() throws {
        try Data("{ oops".utf8).write(to: settings)
        XCTAssertThrowsError(try HookInstaller.install(port: 7824))
        XCTAssertThrowsError(try HookInstaller.uninstall())
        XCTAssertEqual(try String(contentsOf: settings, encoding: .utf8), "{ oops")
    }
}
