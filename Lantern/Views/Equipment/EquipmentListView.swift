import SwiftUI
import SwiftData

struct EquipmentListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Equipment.name) private var equipment: [Equipment]
    @State private var showAdd = false
    private var sorted: [Equipment] {
        equipment.sorted { a, b in
            let da = a.nextTask?.daysUntilDue() ?? Int.max
            let db = b.nextTask?.daysUntilDue() ?? Int.max
            if da != db { return da < db }
            return a.name < b.name
        }
    }

    /// "6 pieces of gear. $2,340 recorded across 4 of them." Says how to start when nothing is priced.
    private var valueLine: String {
        EquipmentListView.valueLine(count: equipment.count, value: Equipment.recordedValue(equipment))
    }

    static func valueLine(count: Int, value: (total: Double, priced: Int), locale: Locale = .current) -> String {
        let pieces = count == 1 ? "1 piece of gear" : "\(count) pieces of gear"
        guard value.priced > 0 else {
            return "\(pieces). Add what each one cost and a photo of the receipt, and this becomes your list for insurance."
        }
        let across = value.priced == count ? "" : " across \(value.priced) of them"
        return "\(pieces). \(Equipment.money(value.total, locale: locale)) recorded\(across)."
    }

    var body: some View {
        SplitContainer {
            Group {
                if equipment.isEmpty {
                    ContentUnavailableView {
                        Label("No gear yet", systemImage: "wrench.and.screwdriver")
                    } description: {
                        Text("Add the generator, smoke alarms, extinguisher, or power station. Each comes with a sensible check schedule you can edit.")
                    } actions: {
                        Button { showAdd = true } label: { Label("Add gear", systemImage: "plus") }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        Section {
                            ForEach(sorted, id: \.uuid) { e in
                                NavigationLink { EquipmentDetailView(equipment: e) } label: { EquipmentRow(equipment: e) }
                                    .swipeActions {
                                        Button(role: .destructive) { context.delete(e); try? context.save() } label: { Label("Delete", systemImage: "trash") }
                                    }
                            }
                        } footer: { Text(valueLine) }
                    }
                }
            }
            .navigationTitle("Gear")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add gear")
                }
            }
            .sheet(isPresented: $showAdd) { EquipmentEditView() }
        } detail: {
            DetailPlaceholder(symbol: "wrench.and.screwdriver", title: "Pick a piece of gear", text: "Its check schedule, notes and photos open here.")
        }
    }
}

struct EquipmentRow: View {
    let equipment: Equipment
    private let library = MaintenanceLibrary.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: library.symbol(for: equipment.kindRaw)).frame(width: 28).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(equipment.name)
                HStack(spacing: 6) {
                    if let loc = equipment.location?.name { Text(loc) }
                    if let next = equipment.nextTask {
                        if equipment.location != nil { Text("·").foregroundStyle(.tertiary) }
                        Text(nextText(next))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let next = equipment.nextTask {
                let d = next.daysUntilDue()
                Text(d <= 0 ? "Due" : "\(d)d")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background((d <= 0 ? Color.ember : Color.secondary).opacity(0.15), in: Capsule())
                    .foregroundStyle(d <= 0 ? Color.ember : Color.secondary)
            }
        }
    }

    private func nextText(_ t: MaintenanceTask) -> String {
        let d = t.daysUntilDue()
        if d < 0 { return "\(t.title) · \(-d)d overdue" }
        if d == 0 { return "\(t.title) · today" }
        return "\(t.title) · in \(d)d"
    }
}
