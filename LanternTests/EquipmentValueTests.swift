import XCTest
@testable import Lantern

final class EquipmentValueTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testWarrantyCountsThroughItsLastDay() {
        let e = Equipment(name: "Generator", kind: "generator")
        XCTAssertEqual(e.warrantyStatus(on: day(2026, 12, 8), calendar: calendar), .none)
        XCTAssertNil(e.warrantyLine(on: day(2026, 12, 8), calendar: calendar))
        e.warrantyUntil = day(2026, 12, 20)
        XCTAssertEqual(e.warrantyStatus(on: day(2026, 12, 8), calendar: calendar), .active(daysLeft: 12))
        XCTAssertEqual(e.warrantyLine(on: day(2026, 12, 8), calendar: calendar), "Warranty ends in 12 days")
        XCTAssertEqual(e.warrantyLine(on: day(2026, 12, 19), calendar: calendar), "Warranty ends in 1 day")
        XCTAssertEqual(e.warrantyLine(on: day(2026, 12, 20), calendar: calendar), "Warranty ends today")
        XCTAssertEqual(e.warrantyStatus(on: day(2026, 12, 21), calendar: calendar), .ended)
        XCTAssertTrue(e.warrantyLine(on: day(2026, 12, 21), calendar: calendar)?.hasPrefix("Warranty ended") == true)
        XCTAssertTrue(e.warrantyLine(on: day(2026, 1, 1), calendar: calendar)?.hasPrefix("Under warranty until") == true)
    }

    func testRecordedValueCountsOnlyPricedGear() {
        let generator = Equipment(name: "Generator", kind: "generator")
        generator.purchasePrice = 1299
        let station = Equipment(name: "Power station", kind: "power_station")
        station.purchasePrice = 449.5
        let alarm = Equipment(name: "Smoke alarm", kind: "smoke_alarm")
        let free = Equipment(name: "Hand-me-down radio")
        free.purchasePrice = 0
        let value = Equipment.recordedValue([generator, station, alarm, free])
        XCTAssertEqual(value.total, 1748.5, accuracy: 0.001)
        XCTAssertEqual(value.priced, 2)
    }

    func testValueLine() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(EquipmentListView.valueLine(count: 4, value: (1748.5, 2), locale: us), "4 pieces of gear. $1,748.50 recorded across 2 of them.")
        XCTAssertEqual(EquipmentListView.valueLine(count: 1, value: (1299, 1), locale: us), "1 piece of gear. $1,299 recorded.")
        XCTAssertTrue(EquipmentListView.valueLine(count: 3, value: (0, 0), locale: us).hasPrefix("3 pieces of gear. Add what each one cost"))
    }

    func testPriceParsing() {
        XCTAssertEqual(EquipmentEditView.parsePrice("1,299.00"), 1299)
        XCTAssertEqual(EquipmentEditView.parsePrice("$449.50"), 449.5)
        XCTAssertNil(EquipmentEditView.parsePrice(""))
        XCTAssertNil(EquipmentEditView.parsePrice("0"))
        XCTAssertNil(EquipmentEditView.parsePrice("free"))
    }

    func testExportCarriesPriceAndWarranty() {
        let e = Equipment(name: "Generator", kind: "generator")
        e.purchasePrice = 1299
        e.warrantyUntil = day(2028, 3, 1)
        e.receiptData = Data([1, 2, 3])
        let lines = ExportService.equipmentCSV([e]).components(separatedBy: "\n")
        XCTAssertTrue(lines[0].hasSuffix("next_task,next_due,price_paid,warranty_until,receipt_photo,notes"))
        XCTAssertTrue(lines[1].hasSuffix(",1299,2028-03-01,yes,"), lines[1])
    }
}
