import Foundation

/// What the widgets show. The app writes it each time it leaves the screen; the widget cannot open
/// the app's own store, so this small record is all it ever sees. It never leaves the phone.
struct WidgetSnapshot: Codable, Equatable {
    var targetDays: Int
    /// False until someone is in the household, so the widget can say how to start.
    var hasPeople: Bool
    var foodDays: Double
    var waterDays: Double
    /// Shortest medication supply when the snapshot was written. Nil when no medication has a count.
    var medicineDays: Double?
    /// When that supply reaches zero, so the widget can count down between visits to the app.
    var medicineRunsOut: Date?
    var stepTitle: String?
    var stepSymbol: String?
    var updatedAt: Date

    static let appGroup = "group.io.kismetstudio.lantern"
    static let storageKey = "widget.snapshot.v1"
    static let readinessKind = "ReadinessWidget"

    struct Line: Equatable, Identifiable {
        let title: String
        let symbol: String
        let days: Double
        var id: String { title }
    }

    func medicineDays(at now: Date) -> Double? {
        if let runsOut = medicineRunsOut { return max(0, runsOut.timeIntervalSince(now) / 86_400) }
        return medicineDays
    }

    /// Food and water always, medication when it is tracked.
    func lines(at now: Date) -> [Line] {
        var all = [Line(title: "Food", symbol: "fork.knife", days: foodDays),
                   Line(title: "Water", symbol: "drop.fill", days: waterDays)]
        if let d = medicineDays(at: now) { all.append(Line(title: "Medication", symbol: "pills.fill", days: d)) }
        return all
    }

    func weakest(at now: Date) -> Line? { lines(at: now).min { $0.days < $1.days } }

    func isCovered(at now: Date) -> Bool {
        guard let w = weakest(at: now) else { return false }
        return w.days >= Double(targetDays)
    }

    /// "Water runs out first, in 4.0 days" or "Covered for 14 days".
    func headline(at now: Date) -> String {
        guard hasPeople else { return "Add yourself to start" }
        guard let w = weakest(at: now) else { return "Add supplies to start" }
        if w.days >= Double(targetDays) { return "Covered for \(targetDays) days" }
        return w.days < 1 ? "\(w.title) runs out first, today" : "\(w.title) runs out first, in \(WidgetSnapshot.daysText(w.days))"
    }

    func fraction(_ line: Line) -> Double {
        targetDays <= 0 ? 1 : min(1, max(0, line.days / Double(targetDays)))
    }

    /// "14 days", "4.5 days", "under a day", "0 days".
    static func daysText(_ days: Double) -> String {
        if days >= 10 { return "\(Int(days.rounded())) days" }
        if days >= 1 { return String(format: "%.1f days", days) }
        if days <= 0 { return "0 days" }
        return "under a day"
    }

    /// "14d", "4.5d", "<1d", "0d" for the tight spaces.
    static func shortDays(_ days: Double) -> String {
        if days >= 10 { return "\(Int(days.rounded()))d" }
        if days >= 1 { return String(format: "%.1fd", days) }
        if days <= 0 { return "0d" }
        return "<1d"
    }

    // MARK: Storage

    static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load(from defaults: UserDefaults? = sharedDefaults) -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns true when what is stored changed.
    @discardableResult
    func save(to defaults: UserDefaults? = sharedDefaults) -> Bool {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return false }
        if let old = WidgetSnapshot.load(from: defaults), old.sameContent(as: self) { return false }
        defaults.set(data, forKey: WidgetSnapshot.storageKey)
        return true
    }

    private func sameContent(as other: WidgetSnapshot) -> Bool {
        var a = self, b = other
        a.updatedAt = .distantPast
        b.updatedAt = .distantPast
        return a == b
    }

    /// Shown in the widget gallery and while the real numbers load.
    static let sample = WidgetSnapshot(targetDays: 14, hasPeople: true, foodDays: 9.5, waterDays: 4, medicineDays: 21,
                                       medicineRunsOut: nil, stepTitle: "Add 2 gallons of water", stepSymbol: "drop.fill",
                                       updatedAt: Date(timeIntervalSince1970: 0))
}
