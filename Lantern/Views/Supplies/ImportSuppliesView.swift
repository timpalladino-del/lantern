import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Bring a spreadsheet of supplies in. Pick a CSV, look over what was read, then add it.
struct ImportSuppliesView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [SupplyItem]
    @Query(sort: \StorageLocation.sortOrder) private var locations: [StorageLocation]

    @State private var plan = PlanStore.shared
    @State private var result: ImportService.Result?
    @State private var fileName = ""
    @State private var showPicker = false
    @State private var problem: String?
    @State private var paywall: PaywallReason?
    @State private var template: ShareableFile?
    @State private var addedCount: Int?

    /// How many more items the plan allows.
    private var room: Int {
        plan.plan.isPaid ? Int.max : max(0, PlanStore.freeItemLimit - items.count)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let addedCount {
                    done(addedCount)
                } else if let result {
                    review(result)
                } else {
                    start
                }
            }
            .navigationTitle("Import supplies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(addedCount == nil ? "Cancel" : "Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { picked in
                switch picked {
                case .success(let url): read(url)
                case .failure(let error): problem = "Could not open the file: \(error.localizedDescription)"
                }
            }
            .sheet(item: $paywall) { PaywallView(reason: $0).tint(Color.ink) }
            .sheet(item: $template) { FileShareSheet(file: $0, title: "Fill it in, save as CSV, then import it here") }
        }
    }

    // MARK: Steps

    @ViewBuilder
    private var start: some View {
        Section {
            Button { showPicker = true } label: { Label("Choose a CSV file", systemImage: "doc.badge.plus") }
            PasteButton(payloadType: String.self) { strings in
                if let text = strings.first { load(text, name: "Pasted rows") }
            }
            .labelStyle(.titleAndIcon)
        } footer: {
            Text("In Numbers, Excel or Google Sheets, export or download the sheet as CSV. Or copy the rows, heading row included, and paste them here.")
        }
        if let problem {
            Section { Text(problem).font(.footnote).foregroundStyle(Color.ember) }
        }
        Section {
            Button { shareTemplate() } label: { Label("Get a blank template", systemImage: "tablecells") }
        } header: { Text("What the sheet needs") } footer: {
            Text("One row per item, with a heading row on top. Only a name column is required. Quantity, unit, category, location, purchase date, expiration date and notes come in when they are there. A file exported from Lantern works as it is.")
        }
    }

    @ViewBuilder
    private func review(_ r: ImportService.Result) -> some View {
        let count = r.rows.count
        if !r.hasNameColumn {
            Section {
                Label("No name column found", systemImage: "exclamationmark.circle").foregroundStyle(Color.ember)
                Text("The first row needs a heading such as name, item or product, so Lantern knows which column holds the items.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Choose another file") { reset() }
            }
        } else if count == 0 {
            Section {
                Label("No items found", systemImage: "exclamationmark.circle").foregroundStyle(Color.ember)
                Text("The heading row is there, but no row under it has a name.").font(.footnote).foregroundStyle(.secondary)
                Button("Choose another file") { reset() }
            }
        } else {
            Section {
                LabeledContent(fileName.isEmpty ? "Items" : fileName, value: count == 1 ? "1 item" : "\(count) items")
                ForEach(r.categoryCounts, id: \.0) { category, n in
                    Label { Text("\(category.title): \(n)") } icon: { Image(systemName: category.symbol).foregroundStyle(.secondary) }
                        .font(.subheadline)
                }
            } header: { Text("Ready to add") } footer: {
                Text(footnote(r))
            }

            Section("First rows") {
                ForEach(Array(r.rows.prefix(6).enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(.subheadline)
                        Text(summary(row)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if count > 6 { Text("and \(count - 6) more").font(.subheadline).foregroundStyle(.secondary) }
            }

            Section {
                if room >= count {
                    Button { add(r.rows, limit: count) } label: { Text(count == 1 ? "Add 1 item" : "Add \(count) items").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                } else {
                    if room > 0 {
                        Button { add(r.rows, limit: room) } label: { Text(room == 1 ? "Add the first item" : "Add the first \(room) items").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                    }
                    Button("Unlock \(Plan.sold.title)") { paywall = .itemLimit }
                }
                Button("Choose another file") { reset() }
            } footer: {
                if room < count {
                    Text(room == 0
                         ? "You have reached the \(PlanStore.freeItemLimit) items that come with Lantern. \(Plan.sold.title) has no item limit."
                         : "There is room for \(room) more of the \(PlanStore.freeItemLimit) items that come with Lantern. \(Plan.sold.title) has no item limit.")
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        }
    }

    @ViewBuilder
    private func done(_ count: Int) -> some View {
        Section {
            Label(count == 1 ? "1 item added" : "\(count) items added", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.moss)
            Text("They are in Supplies now. Food and water count toward your days right away. Open an item to add calories or a shelf life.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: Text

    private func footnote(_ r: ImportService.Result) -> String {
        var parts: [String] = []
        if r.skipped > 0 { parts.append(r.skipped == 1 ? "1 row has no name and is left out." : "\(r.skipped) rows have no name and are left out.") }
        if !r.ignoredColumns.isEmpty { parts.append("Not read: \(r.ignoredColumns.prefix(6).joined(separator: ", ")).") }
        let newPlaces = Set(r.rows.map { $0.location.lowercased() }.filter { !$0.isEmpty }).subtracting(locations.map { $0.name.lowercased() })
        if !newPlaces.isEmpty { parts.append(newPlaces.count == 1 ? "1 new storage location is created." : "\(newPlaces.count) new storage locations are created.") }
        if parts.isEmpty { return "Nothing is added until you tap the button." }
        return parts.joined(separator: " ")
    }

    private func summary(_ row: ImportService.Row) -> String {
        let qty = row.quantity == row.quantity.rounded() ? String(Int(row.quantity)) : String(row.quantity)
        var parts = ["\(qty) \(row.unit)", row.category.title]
        if !row.location.isEmpty { parts.append(row.location) }
        if let exp = row.expirationDate { parts.append("dated \(exp.formatted(date: .abbreviated, time: .omitted))") }
        return parts.joined(separator: " · ")
    }

    // MARK: Actions

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            problem = "Could not read that file."
            return
        }
        guard let text = ImportSuppliesView.decode(data) else {
            problem = "That file is not plain text. Save the sheet as CSV and try again."
            return
        }
        load(text, name: url.lastPathComponent)
    }

    /// Spreadsheets save CSV as UTF-8, UTF-16 or an older Windows encoding depending on the app.
    static func decode(_ data: Data) -> String? {
        for encoding in [String.Encoding.utf8, .utf16, .windowsCP1252, .isoLatin1] {
            if let text = String(data: data, encoding: encoding), !text.isEmpty { return text }
        }
        return nil
    }

    private func load(_ text: String, name: String) {
        problem = nil
        fileName = name
        result = ImportService.supplies(from: text)
    }

    private func add(_ rows: [ImportService.Row], limit: Int) {
        addedCount = ImportService.insert(rows, limit: limit, into: context, locations: locations)
    }

    private func reset() {
        result = nil
        fileName = ""
        problem = nil
    }

    private func shareTemplate() {
        if let url = try? ExportService.writeTemp(ImportService.template, filename: "lantern-supplies-template.csv") {
            template = ShareableFile(url: url)
        }
    }
}
