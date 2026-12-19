import XCTest
@testable import CampusWorkbench

final class NativeSupportTests: XCTestCase {
    func testJSONHelpersTolerateLooseTypes() {
        let sample: JSON = [
            "tokens": 1234,
            "flag": true,
            "name": "江江",
            "missing": NSNull()
        ]
        XCTAssertEqual(asInt(sample["tokens"]), 1234)
        XCTAssertEqual(asString(sample["name"]), "江江")
        XCTAssertTrue(asBool(sample["flag"]))
        XCTAssertEqual(asString(sample["missing"]), "")
        XCTAssertNil(asNumber(sample["missing"]))
        XCTAssertTrue(asJSON("not-a-dictionary").isEmpty)
        XCTAssertEqual(asDictArray([["a": 1], "ignored", NSNull()]).count, 1)
    }

    func testMonthGridStartsOnMondayAndKeepsAllDays() throws {
        let december = try XCTUnwrap(CampusDate.dayFormatter.date(from: "2026-12-01"))
        let grid = CampusDate.monthGrid(december)
        XCTAssertEqual(grid.count % 7, 0)
        let days = grid.compactMap { $0 }
        XCTAssertEqual(days.count, 31)
        XCTAssertEqual(CampusDate.dayKey(try XCTUnwrap(days.first)), "2026-12-01")
        XCTAssertEqual(CampusDate.dayKey(try XCTUnwrap(days.last)), "2026-12-31")
        // 2026-12-01 is a Tuesday, so Monday-first grid has exactly one leading blank.
        XCTAssertEqual(grid.prefix(2).compactMap { $0 }.count, 1)
        XCTAssertTrue(grid.first == nil)
    }

    func testAllDayEventUsesExclusiveEndDate() {
        let event: JSON = ["all_day": true, "start": "2026-12-01", "end": "2026-12-02"]
        XCTAssertTrue(CampusDate.eventOccursOn(event, day: "2026-12-01"))
        XCTAssertFalse(CampusDate.eventOccursOn(event, day: "2026-12-02"))
        XCTAssertEqual(CampusDate.eventTimeText(event), "12月1日 · 全天")
    }
}
