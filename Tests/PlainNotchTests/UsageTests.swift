import XCTest
@testable import PlainNotch

@MainActor
final class UsageTests: XCTestCase {
    private func ingest(_ json: String) -> AgentUsage? {
        let store = UsageStore(load: false)
        store.ingestClaudeStatusLine(Data(json.utf8))
        return store.claude
    }

    func testReadsClaudesStatusLine() {
        let usage = ingest(#"{"rate_limits":{"five_hour":{"used_percentage":8,"resets_at":1797170400},"seven_day":{"used_percentage":36.4,"resets_at":1797192000}}}"#)
        XCTAssertEqual(usage?.fiveHour?.usedPercent, 8)
        XCTAssertEqual(usage?.fiveHour?.resetsAt, Date(timeIntervalSince1970: 1_797_170_400))
        XCTAssertEqual(usage?.week?.usedPercent, 36.4)
    }

    func testImpossibleNumbersStayBetween0And100() {
        XCTAssertEqual(ingest(#"{"rate_limits":{"five_hour":{"used_percentage":1e300}}}"#)?.fiveHour?.usedPercent, 100)
        XCTAssertEqual(ingest(#"{"rate_limits":{"five_hour":{"used_percentage":-5}}}"#)?.fiveHour?.usedPercent, 0)
        XCTAssertNil(ingest(#"{"rate_limits":{"five_hour":{"used_percentage":"nan"}}}"#))
    }

    func testGarbageIsIgnored() {
        XCTAssertNil(ingest("not json"))
        XCTAssertNil(ingest("{}"))
    }

    func testAWindowPastItsResetStartsFromZero() {
        let window = UsageWindow(usedPercent: 90, resetsAt: Date().addingTimeInterval(-1)).current
        XCTAssertEqual(window.usedPercent, 0)
        XCTAssertNil(window.resetsAt)
    }

    func testResetTimeIsRoundedToTheMinute() {
        // Claude sends 13:59:59.6 for a reset at 14:00.
        let noon = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
        XCTAssertEqual(UsageMeter.time(noon.addingTimeInterval(-0.4)), UsageMeter.time(noon))
    }
}
