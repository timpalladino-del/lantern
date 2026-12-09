import XCTest
@testable import Lantern

final class OutageClockTests: XCTestCase {
    func testADeadlineOnAnotherDayNamesTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 14, minute: 21))!
        let today = calendar.date(byAdding: .hour, value: 4, to: now)!
        let later = calendar.date(byAdding: .hour, value: 48, to: now)!

        XCTAssertEqual(ClockRow.untilText(today, now: now, calendar: calendar), today.formatted(date: .omitted, time: .shortened))
        let text = ClockRow.untilText(later, now: now, calendar: calendar)
        XCTAssertTrue(text.contains("Friday"), "Two days on from a Wednesday is a Friday, and the row says so: \(text)")
        XCTAssertNotEqual(text, later.formatted(date: .omitted, time: .shortened))
    }
}
