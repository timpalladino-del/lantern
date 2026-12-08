import XCTest
import SwiftData
@testable import Lantern

@MainActor
final class ImportServiceTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }

    // MARK: CSV

    func testParsesQuotesCommasAndLineBreaks() {
        let rows = ImportService.parse("name,notes\r\n\"Beans, black\",\"He said \"\"good\"\"\"\n\"Two\nlines\",x\n")
        XCTAssertEqual(rows, [["name", "notes"], ["Beans, black", "He said \"good\""], ["Two\nlines", "x"]])
    }

    func testSkipsBlankLinesAndByteOrderMark() {
        let rows = ImportService.parse("\u{FEFF}name,qty\n\nRice,2\n\n")
        XCTAssertEqual(rows, [["name", "qty"], ["Rice", "2"]])
    }

    func testSemicolonAndTabSheets() {
        XCTAssertEqual(ImportService.parse("name;qty\nRice;2"), [["name", "qty"], ["Rice", "2"]])
        XCTAssertEqual(ImportService.parse("name\tqty\nRice\t2"), [["name", "qty"], ["Rice", "2"]])
    }

    // MARK: Rows

    func testReadsAHandMadeSheet() {
        let csv = """
        Item,Qty,Units,Type,Where,Best By,Comments,Price
        Black beans,12,cans,Pantry,Basement,3/1/2028,rotate,9.99
        Water jugs,6 gallons,,Water,Garage,,,
        ,4,,,,,,
        Ibuprofen,1,bottle,First aid,Bathroom,Jun 2028,,
        """
        let r = ImportService.supplies(from: csv, calendar: calendar)
        XCTAssertTrue(r.hasNameColumn)
        XCTAssertEqual(r.rows.count, 3)
        XCTAssertEqual(r.skipped, 1)
        XCTAssertEqual(r.ignoredColumns, ["Price"])

        let beans = r.rows[0]
        XCTAssertEqual(beans.name, "Black beans")
        XCTAssertEqual(beans.quantity, 12)
        XCTAssertEqual(beans.unit, "can")
        XCTAssertEqual(beans.category, .food)
        XCTAssertEqual(beans.location, "Basement")
        XCTAssertEqual(beans.expirationDate, day(2028, 3, 1))
        XCTAssertEqual(beans.dateSource, .manual)
        XCTAssertEqual(beans.notes, "rotate")

        let water = r.rows[1]
        XCTAssertEqual(water.quantity, 6)
        XCTAssertEqual(water.unit, "gal")
        XCTAssertEqual(water.category, .water)
        XCTAssertNil(water.expirationDate)
        XCTAssertEqual(water.dateSource, DateSource.none)

        let pills = r.rows[2]
        XCTAssertEqual(pills.category, .medicine)
        XCTAssertEqual(pills.expirationDate, day(2028, 6, 30))          // a month alone means its last day
    }

    func testNoCategoryColumnMeansAPantryList() {
        let r = ImportService.supplies(from: "name,qty\nRice,2\nPasta,4", calendar: calendar)
        XCTAssertEqual(r.rows.map(\.category), [.food, .food])
        XCTAssertEqual(r.rows.map(\.quantity), [2, 4])
        XCTAssertEqual(r.rows.map(\.unit), ["each", "each"])
    }

    func testNoNameColumnIsReported() {
        let r = ImportService.supplies(from: "qty,unit\n2,can", calendar: calendar)
        XCTAssertFalse(r.hasNameColumn)
        XCTAssertTrue(r.rows.isEmpty)
        XCTAssertFalse(ImportService.supplies(from: "", calendar: calendar).hasNameColumn)
    }

    func testDates() {
        XCTAssertEqual(ImportService.date("2028-03-01", calendar: calendar), day(2028, 3, 1))
        XCTAssertEqual(ImportService.date("3/1/28", calendar: calendar), day(2028, 3, 1))
        XCTAssertEqual(ImportService.date("March 1, 2028", calendar: calendar), day(2028, 3, 1))
        XCTAssertEqual(ImportService.date("2028-02", calendar: calendar), day(2028, 2, 29))
        XCTAssertEqual(ImportService.date("02/2027", calendar: calendar), day(2027, 2, 28))
        XCTAssertNil(ImportService.date("soon", calendar: calendar))
        XCTAssertNil(ImportService.date("", calendar: calendar))
    }

    func testUnitsAndCategories() {
        XCTAssertEqual(ImportService.unit("Gallons"), "gal")
        XCTAssertEqual(ImportService.unit("lbs."), "lb")
        XCTAssertEqual(ImportService.unit(""), "each")
        XCTAssertEqual(ImportService.unit("sleeve"), "sleeve")
        XCTAssertEqual(ImportService.category("Medicine & first aid"), .medicine)
        XCTAssertEqual(ImportService.category("Canned goods"), .food)
        XCTAssertEqual(ImportService.category("Batteries"), .power)
        XCTAssertEqual(ImportService.category("misc"), .other)
        XCTAssertEqual(ImportService.quantityAndUnit("1,200").0, 1200)
        XCTAssertEqual(ImportService.quantityAndUnit("2.5 lb").1, "lb")
    }

    func testTemplateReadsCleanly() {
        let r = ImportService.supplies(from: ImportService.template, calendar: calendar)
        XCTAssertEqual(r.rows.count, 3)
        XCTAssertEqual(r.skipped, 0)
        XCTAssertTrue(r.ignoredColumns.isEmpty)
        XCTAssertEqual(r.rows.map(\.category), [.food, .water, .medicine])
    }

    // MARK: Round trip and limits

    func testExportComesBackIn() throws {
        let container = try AppSchema.container(inMemory: true)
        let context = ModelContext(container)
        let pantry = StorageLocation(name: "Kitchen pantry", sortOrder: 0)
        context.insert(pantry)
        let beans = SupplyItem(name: "Beans, black", category: .food, quantity: 12, unit: "can", location: pantry)
        beans.brand = "Goya"
        beans.expirationDate = day(2028, 3, 1)
        beans.dateSource = .printed
        beans.isDeepStorage = true
        beans.barcode = "041331124614"
        beans.notes = "Top \"shelf\""
        context.insert(beans)

        let r = ImportService.supplies(from: ExportService.suppliesCSV([beans]), calendar: calendar)
        XCTAssertEqual(r.rows.count, 1)
        XCTAssertTrue(r.ignoredColumns.isEmpty, "\(r.ignoredColumns)")
        let row = try XCTUnwrap(r.rows.first)
        XCTAssertEqual(row.name, "Beans, black")
        XCTAssertEqual(row.brand, "Goya")
        XCTAssertEqual(row.quantity, 12)
        XCTAssertEqual(row.unit, "can")
        XCTAssertEqual(row.location, "Kitchen pantry")
        XCTAssertEqual(row.dateSource, .printed)
        XCTAssertTrue(row.isDeepStorage)
        XCTAssertFalse(row.isOpened)
        XCTAssertEqual(row.barcode, "041331124614")
        XCTAssertEqual(row.notes, "Top \"shelf\"")
    }

    func testInsertRespectsTheLimitAndReusesPlaces() throws {
        let container = try AppSchema.container(inMemory: true)
        let context = ModelContext(container)
        let pantry = StorageLocation(name: "Kitchen pantry", sortOrder: 3)
        context.insert(pantry)
        let rows = [
            ImportService.Row(name: "Rice", category: .food, quantity: 2, unit: "bag", location: "kitchen pantry"),
            ImportService.Row(name: "Water", category: .water, quantity: 6, unit: "gal", location: "Garage"),
            ImportService.Row(name: "Soap", category: .hygiene, location: "Garage")
        ]
        let added = ImportService.insert(rows, limit: 2, into: context, locations: [pantry])
        XCTAssertEqual(added, 2)
        let items = try context.fetch(FetchDescriptor<SupplyItem>(sortBy: [SortDescriptor(\.name)]))
        XCTAssertEqual(items.map(\.name), ["Rice", "Water"])
        XCTAssertEqual(items[0].location?.name, "Kitchen pantry")
        let places = try context.fetch(FetchDescriptor<StorageLocation>(sortBy: [SortDescriptor(\.sortOrder)]))
        XCTAssertEqual(places.map(\.name), ["Kitchen pantry", "Garage"])
        XCTAssertEqual(places.last?.sortOrder, 4)
        XCTAssertEqual(ImportService.insert(rows, limit: 0, into: context, locations: places), 0)
    }
}
