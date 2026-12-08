import Foundation
import SwiftData

/// Reads a spreadsheet of supplies saved as CSV. Lantern's own export comes back in cleanly, and a
/// hand-made sheet works as long as it has a column for the name.
enum ImportService {
    /// One row, read and cleaned, before it becomes a SupplyItem.
    struct Row: Equatable {
        var name: String
        var brand: String = ""
        var category: SupplyCategory = .other
        var quantity: Double = 1
        var unit: String = CommonUnit.each.rawValue
        var location: String = ""
        var purchaseDate: Date?
        var expirationDate: Date?
        var dateSource: DateSource = .none
        var isOpened: Bool = false
        var isDeepStorage: Bool = false
        var fillDate: Date?
        var barcode: String?
        var notes: String = ""
    }

    struct Result: Equatable {
        var rows: [Row] = []
        /// Rows with no name. They cannot be imported.
        var skipped: Int = 0
        /// Column headings Lantern did not recognize, as written in the file.
        var ignoredColumns: [String] = []
        /// False when the file has no column that could be the name.
        var hasNameColumn: Bool = true

        var categoryCounts: [(SupplyCategory, Int)] {
            SupplyCategory.allCases.compactMap { c in
                let n = rows.filter { $0.category == c }.count
                return n > 0 ? (c, n) : nil
            }
        }

        static func == (a: Result, b: Result) -> Bool {
            a.rows == b.rows && a.skipped == b.skipped && a.ignoredColumns == b.ignoredColumns && a.hasNameColumn == b.hasNameColumn
        }
    }

    static let template = """
    name,brand,category,quantity,unit,location,purchase_date,expiration_date,notes
    Black beans,Goya,food,12,can,Kitchen pantry,2026-10-04,2029-03-01,
    Drinking water,,water,6,gal,Basement or garage shelf,2026-09-12,,Store-bought jugs
    Ibuprofen 200 mg,,medicine,1,bottle,Medicine cabinet,,2028-06-30,
    """

    // MARK: Reading

    static func supplies(from text: String, calendar: Calendar = .current) -> Result {
        let table = parse(text)
        guard let header = table.first else { return Result(hasNameColumn: false) }

        var columns: [Field: Int] = [:]
        var ignored: [String] = []
        for (index, heading) in header.enumerated() {
            if let field = Field.match(heading) {
                if columns[field] == nil { columns[field] = index }
            } else if !heading.trimmingCharacters(in: .whitespaces).isEmpty {
                ignored.append(heading.trimmingCharacters(in: .whitespaces))
            }
        }
        guard let nameColumn = columns[.name] else { return Result(ignoredColumns: ignored, hasNameColumn: false) }

        var result = Result(ignoredColumns: ignored)
        for record in table.dropFirst() {
            func value(_ field: Field) -> String {
                guard let i = columns[field], i < record.count else { return "" }
                return record[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if record.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let name = nameColumn < record.count ? record[nameColumn].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !name.isEmpty else { result.skipped += 1; continue }

            var row = Row(name: name)
            row.brand = value(.brand)
            // A sheet with no category column is almost always a pantry list.
            row.category = columns[.category] == nil ? .food : category(value(.category))
            let (quantity, unitInQuantity) = quantityAndUnit(value(.quantity))
            row.quantity = quantity ?? 1
            let unitText = value(.unit)
            row.unit = unit(unitText.isEmpty ? (unitInQuantity ?? "") : unitText)
            row.location = value(.location)
            row.purchaseDate = date(value(.purchaseDate), calendar: calendar)
            row.expirationDate = date(value(.expirationDate), calendar: calendar)
            if row.expirationDate != nil {
                row.dateSource = DateSource(rawValue: value(.dateSource).lowercased()).flatMap { $0 == .none ? nil : $0 } ?? .manual
            }
            row.isOpened = truthy(value(.opened))
            row.isDeepStorage = truthy(value(.deepStorage))
            row.fillDate = date(value(.fillDate), calendar: calendar)
            let barcode = value(.barcode).filter(\.isNumber)
            row.barcode = barcode.count >= 8 ? barcode : nil
            row.notes = value(.notes)
            result.rows.append(row)
        }
        return result
    }

    /// Adds the rows as items, up to `limit`. Places that do not exist yet are created. Returns how many went in.
    @discardableResult
    static func insert(_ rows: [Row], limit: Int = .max, into context: ModelContext, locations: [StorageLocation]) -> Int {
        var byName = Dictionary(locations.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        var nextOrder = (locations.map(\.sortOrder).max() ?? -1) + 1
        var added = 0
        for row in rows.prefix(max(0, limit)) {
            let item = SupplyItem(name: row.name, category: row.category, quantity: max(0, row.quantity), unit: row.unit)
            item.brand = row.brand
            item.purchaseDate = row.purchaseDate
            item.expirationDate = row.expirationDate
            item.dateSource = row.dateSource
            item.isOpened = row.isOpened
            item.isDeepStorage = row.isDeepStorage
            item.fillDate = row.fillDate
            item.barcode = row.barcode
            item.notes = row.notes
            if !row.location.isEmpty {
                if let place = byName[row.location.lowercased()] {
                    item.location = place
                } else {
                    let place = StorageLocation(name: row.location, sortOrder: nextOrder)
                    nextOrder += 1
                    context.insert(place)
                    byName[row.location.lowercased()] = place
                    item.location = place
                }
            }
            context.insert(item)
            added += 1
        }
        try? context.save()
        return added
    }

    // MARK: Columns

    enum Field: CaseIterable {
        case name, brand, category, quantity, unit, location, purchaseDate, expirationDate, dateSource, opened, deepStorage, fillDate, barcode, notes

        var headings: [String] {
            switch self {
            case .name: return ["name", "item", "item name", "product", "product name", "description", "supply", "what"]
            case .brand: return ["brand", "maker", "manufacturer"]
            case .category: return ["category", "type", "group", "kind"]
            case .quantity: return ["quantity", "qty", "count", "amount", "number", "how many", "on hand"]
            case .unit: return ["unit", "units", "size", "package", "container"]
            case .location: return ["location", "where", "place", "storage", "stored", "room", "shelf"]
            case .purchaseDate: return ["purchase date", "purchased", "bought", "date bought", "date purchased", "bought on"]
            case .expirationDate: return ["expiration date", "expiration", "expires", "expiry", "expiry date", "exp", "exp date", "best by", "best before", "use by", "bb date"]
            case .dateSource: return ["date source"]
            case .opened: return ["opened", "open"]
            case .deepStorage: return ["deep storage", "long term", "long term storage"]
            case .fillDate: return ["fill date", "filled", "filled on"]
            case .barcode: return ["barcode", "upc", "ean", "gtin"]
            case .notes: return ["notes", "note", "comments", "comment", "details"]
            }
        }

        static func match(_ heading: String) -> Field? {
            let key = heading.lowercased()
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: ".", with: "")
                .split(separator: " ").joined(separator: " ")
            return allCases.first { $0.headings.contains(key) }
        }
    }

    // MARK: Values

    static func category(_ text: String) -> SupplyCategory {
        let key = text.lowercased().trimmingCharacters(in: .whitespaces)
        if key.isEmpty { return .other }
        if let exact = SupplyCategory(rawValue: key) { return exact }
        if let titled = SupplyCategory.allCases.first(where: { $0.title.lowercased() == key }) { return titled }
        let words: [(SupplyCategory, [String])] = [
            (.water, ["water", "drink", "beverage"]),
            (.medicine, ["med", "first aid", "health", "pharmacy", "vitamin"]),
            (.pet, ["pet", "dog", "cat"]),
            (.baby, ["baby", "infant", "formula", "diaper"]),
            (.hygiene, ["hygiene", "toiletr", "sanitation", "cleaning", "soap", "paper goods"]),
            (.power, ["power", "light", "batter", "fuel", "electric"]),
            (.tools, ["tool", "gear", "equipment", "hardware", "camping"]),
            (.documents, ["document", "paper", "record"]),
            (.cash, ["cash", "money"]),
            (.food, ["food", "pantry", "canned", "grocer", "grain", "snack", "dry goods", "freeze", "meal"])
        ]
        return words.first { $0.1.contains { key.contains($0) } }?.0 ?? .other
    }

    /// "12", "1,200", "2.5" or "12 cans".
    static func quantityAndUnit(_ text: String) -> (Double?, String?) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return (nil, nil) }
        let numberPart = trimmed.prefix { $0.isNumber || $0 == "." || $0 == "," }
        let rest = trimmed.dropFirst(numberPart.count).trimmingCharacters(in: .whitespaces)
        let number = Double(numberPart.replacingOccurrences(of: ",", with: ""))
        return (number.map { max(0, $0) }, rest.isEmpty ? nil : rest)
    }

    /// Maps "cans", "Gallons" or "lbs" onto the app's units. Anything else is kept as written.
    static func unit(_ text: String) -> String {
        let key = text.lowercased().trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        if key.isEmpty { return CommonUnit.each.rawValue }
        let table: [String: CommonUnit] = [
            "each": .each, "ea": .each, "item": .each, "items": .each, "piece": .each, "pieces": .each, "pc": .each, "pcs": .each, "unit": .each, "units": .each,
            "can": .can, "cans": .can, "jar": .jar, "jars": .jar, "box": .box, "boxes": .box, "bag": .bag, "bags": .bag,
            "bottle": .bottle, "bottles": .bottle, "carton": .carton, "cartons": .carton, "pouch": .pouch, "pouches": .pouch,
            "kit": .kit, "kits": .kit, "set": .set, "sets": .set,
            "lb": .lb, "lbs": .lb, "pound": .lb, "pounds": .lb, "oz": .oz, "ounce": .oz, "ounces": .oz,
            "gal": .gal, "gallon": .gal, "gallons": .gal, "l": .L, "liter": .L, "liters": .L, "litre": .L, "litres": .L,
            "bar": .bar, "bars": .bar, "pack": .pack, "packs": .pack, "pk": .pack, "package": .pack, "packages": .pack
        ]
        return table[key]?.rawValue ?? text.trimmingCharacters(in: .whitespaces)
    }

    static func truthy(_ text: String) -> Bool {
        ["yes", "y", "true", "1", "x"].contains(text.lowercased())
    }

    /// 2028-03-01, 3/1/2028, 3/1/28, Mar 2028, March 1, 2028, 03/2028 and 2028-03. A month alone means its last day.
    static func date(_ text: String, calendar: Calendar = .current) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.isLenient = false
        for format in ["yyyy-MM-dd", "yyyy/MM/dd", "M/d/yyyy", "M-d-yyyy", "M/d/yy", "MMM d, yyyy", "MMMM d, yyyy", "d MMM yyyy", "d MMMM yyyy"] {
            formatter.dateFormat = format
            if let d = formatter.date(from: trimmed), plausible(d, calendar: calendar) { return d }
        }
        for format in ["yyyy-MM", "M/yyyy", "MM/yy", "MMM yyyy", "MMMM yyyy", "MMM yy"] {
            formatter.dateFormat = format
            if let start = formatter.date(from: trimmed), plausible(start, calendar: calendar),
               let days = calendar.range(of: .day, in: .month, for: start) {
                return calendar.date(byAdding: .day, value: days.count - 1, to: start)
            }
        }
        return nil
    }

    private static func plausible(_ date: Date, calendar: Calendar) -> Bool {
        let year = calendar.component(.year, from: date)
        return (1990...2100).contains(year)
    }

    // MARK: CSV

    /// Splits text into records and fields. Handles quoted fields, doubled quotes, line breaks inside
    /// quotes, a byte order mark, and sheets separated by commas, semicolons or tabs.
    static func parse(_ text: String) -> [[String]] {
        var source = Substring(text)
        if source.hasPrefix("\u{FEFF}") { source = source.dropFirst() }
        let delimiter = sniffDelimiter(source)

        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var fieldWasQuoted = false
        var index = source.startIndex

        func endField() {
            record.append(field)
            field = ""
            fieldWasQuoted = false
        }
        func endRecord() {
            endField()
            if !(record.count == 1 && record[0].isEmpty) { records.append(record) }
            record = []
        }

        while index < source.endIndex {
            let c = source[index]
            let next = source.index(after: index)
            if inQuotes {
                if c == "\"" {
                    if next < source.endIndex, source[next] == "\"" {
                        field.append("\"")
                        index = source.index(after: next)
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(c)
                }
            } else if c == "\"", field.isEmpty, !fieldWasQuoted {
                inQuotes = true
                fieldWasQuoted = true
            } else if c == delimiter {
                endField()
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                endRecord()
            } else {
                field.append(c)
            }
            index = next
        }
        if !field.isEmpty || !record.isEmpty { endRecord() }
        return records
    }

    private static func sniffDelimiter(_ source: Substring) -> Character {
        let firstLine = source.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        let candidates: [Character] = [",", ";", "\t"]
        return candidates.max { a, b in firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count } ?? ","
    }
}
