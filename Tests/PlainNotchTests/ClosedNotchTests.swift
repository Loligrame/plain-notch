import XCTest
@testable import PlainNotch

/// What the closed notch shows, and what opens it.
@MainActor
final class ClosedNotchTests: XCTestCase {
    private func makeModel() -> NotchViewModel {
        let store = SessionStore()
        let model = NotchViewModel(store: store, media: NowPlaying(observeSystem: false))
        model.hasPhysicalNotch = true
        store.onChange = { [weak model] in model?.recompute() }
        return model
    }

    private func usage(_ percent: Double, resetsIn seconds: TimeInterval = 3600) -> AgentUsage {
        AgentUsage(fiveHour: UsageWindow(usedPercent: percent, resetsAt: Date().addingTimeInterval(seconds)))
    }

    func testUsageShowsInTheClosedNotchWithoutAnySession() {
        let model = makeModel()
        model.usage.set(usage(36), for: .claude)
        XCTAssertEqual(model.presentation, .compact)
        XCTAssertEqual(model.closedUsage?.fiveHour?.usedPercent, 36)
    }

    func testCodexUsageAloneIsNotShownAsClaudes() {
        let model = makeModel()
        model.usage.set(usage(50), for: .codex)
        XCTAssertNil(model.closedUsage)
    }

    func testNoPermanentPillWithoutARealNotch() {
        let model = makeModel()
        model.hasPhysicalNotch = false
        model.usage.set(usage(36), for: .claude)
        XCTAssertNil(model.closedUsage)
    }

    func testAClickOpensTheListAndLeavingClosesIt() {
        let model = makeModel()
        model.usage.set(usage(36), for: .claude)
        XCTAssertTrue(model.openOnClick())
        XCTAssertEqual(model.presentation, .expanded)
        XCTAssertFalse(model.openOnClick(), "clicks inside the open list belong to its rows")
        model.isHovering = false
        XCTAssertEqual(model.presentation, .compact)
    }

    func testAClickOnAnAlertCardIsNotSwallowed() throws {
        let model = makeModel()
        model.store.onTransition = { [weak model] in model?.handle($0) }
        model.store.handle(try event("UserPromptSubmit"))
        model.store.handle(try event("Notification", ["message": "Claude needs your permission"]))
        XCTAssertEqual(model.presentation, .attention)
        XCTAssertFalse(model.openOnClick())
        XCTAssertEqual(model.presentation, .attention)
    }

    private func event(_ name: String, _ extra: [String: Any] = [:]) throws -> HookEvent {
        let json = ["hook_event_name": name, "session_id": "s1", "cwd": "/tmp/project"].merging(extra) { $1 }
        return try XCTUnwrap(HookEvent(data: JSONSerialization.data(withJSONObject: json), headers: [:], query: [:]))
    }
}
