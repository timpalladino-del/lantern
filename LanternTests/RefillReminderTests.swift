import XCTest
@testable import Lantern

final class RefillReminderTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    func testSupplyCountsDownFromTheDayItWasCounted() {
        let m = Medication(name: "Metformin", dosesPerDay: 2, unitsPerDose: 1, unitsOnHand: 60)
        m.supplyCountedAt = day(2026, 12, 1)
        XCTAssertEqual(m.estimatedUnitsOnHand(on: day(2026, 12, 11)), 40, accuracy: 0.001)
        XCTAssertEqual(m.daysOfSupply(on: day(2026, 12, 11)) ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(m.estimatedUnitsOnHand(on: day(2027, 3, 1)), 0)       // never below zero
        XCTAssertEqual(m.estimatedUnitsOnHand(on: day(2026, 11, 1)), 60)     // a clock set back does not add pills
        XCTAssertEqual(m.runsOutOn, day(2026, 12, 31))
    }

    func testNoCountDateKeepsTheOldBehaviour() {
        let m = Medication(name: "Metformin", dosesPerDay: 2, unitsPerDose: 1, unitsOnHand: 60)
        XCTAssertEqual(m.daysOfSupply, 30)
        XCTAssertNil(m.runsOutOn)
        let asNeeded = Medication(name: "Ibuprofen", dosesPerDay: 0, unitsOnHand: 20)
        asNeeded.supplyCountedAt = day(2026, 12, 1)
        XCTAssertNil(asNeeded.runsOutOn)
        XCTAssertEqual(asNeeded.estimatedUnitsOnHand(on: day(2027, 1, 1)), 20)
    }

    func testReminderFiresAWeekAheadInTheMorning() {
        let fire = NotificationScheduler.refillFireDate(runsOut: day(2026, 12, 31), isCritical: false,
                                                        now: day(2026, 12, 1), hour: 9, calendar: calendar)
        XCTAssertEqual(fire, day(2026, 12, 24, hour: 9))
    }

    func testCriticalMedicationGetsTenDays() {
        let fire = NotificationScheduler.refillFireDate(runsOut: day(2026, 12, 31), isCritical: true,
                                                        now: day(2026, 12, 1), hour: 9, calendar: calendar)
        XCTAssertEqual(fire, day(2026, 12, 21, hour: 9))
    }

    func testAlreadyInsideTheWindowMeansTomorrowMorning() {
        let fire = NotificationScheduler.refillFireDate(runsOut: day(2026, 12, 31), isCritical: false,
                                                        now: day(2026, 12, 28), hour: 9, calendar: calendar)
        XCTAssertEqual(fire, day(2026, 12, 29, hour: 9))
    }

    func testNothingScheduledWhenEmptyOrUnknown() {
        XCTAssertNil(NotificationScheduler.refillFireDate(runsOut: nil, isCritical: false, now: day(2026, 12, 1), hour: 9, calendar: calendar))
        XCTAssertNil(NotificationScheduler.refillFireDate(runsOut: day(2026, 11, 30), isCritical: false, now: day(2026, 12, 1), hour: 9, calendar: calendar))
        // Runs out before tomorrow morning: too late for a reminder to help.
        XCTAssertNil(NotificationScheduler.refillFireDate(runsOut: day(2026, 12, 1, hour: 20), isCritical: false, now: day(2026, 12, 1), hour: 9, calendar: calendar))
    }

    func testReminderTextCarriesThePharmacy() {
        let full = NotificationScheduler.refillText(name: "Metformin", personName: "Sam", daysLeft: 7, pharmacy: "Walgreens", pharmacyPhone: "555-0100", rxNumber: "123456")
        XCTAssertEqual(full.title, "Sam: refill Metformin")
        XCTAssertEqual(full.body, "About 7 days left. Walgreens, 555-0100. Rx 123456.")
        let bare = NotificationScheduler.refillText(name: "Metformin", personName: nil, daysLeft: 1, pharmacy: "", pharmacyPhone: " ", rxNumber: "")
        XCTAssertEqual(bare.title, "Refill Metformin")
        XCTAssertEqual(bare.body, "About a day left.")
    }
}
