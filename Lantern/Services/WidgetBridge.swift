import Foundation
import WidgetKit

/// Hands the widgets a fresh snapshot. Call when the app leaves the screen.
enum WidgetBridge {
    /// With the app lock on, a step that names a medication is not written where the Home Screen can show it.
    static func snapshot(items: [SupplyItem], tasks: [MaintenanceTask], household: Household?,
                         lockEnabled: Bool, now: Date = Date()) -> WidgetSnapshot {
        guard let household else {
            return WidgetSnapshot(targetDays: 14, hasPeople: false, foodDays: 0, waterDays: 0, medicineDays: nil,
                                  medicineRunsOut: nil, stepTitle: nil, stepSymbol: nil, updatedAt: now)
        }
        let report = ReadinessCalculator.compute(items: items, tasks: tasks, household: household, now: now)
        let expiring = items.filter { $0.status(on: now).needsAttention && $0.quantity > 0 }
            .sorted { ($0.daysUntilExpiration(from: now) ?? 0) < ($1.daysUntilExpiration(from: now) ?? 0) }
            .map(\.name)
        let due = tasks.filter { $0.isDue(on: now) }.sorted { $0.nextDue < $1.nextDue }.map(\.title)
        var step = WeeklyStep.pick(report: report, expiringNames: expiring, dueTaskTitles: due)
        if lockEnabled, let s = step, s.id.hasPrefix("med-") {
            step = WeeklyStep(id: "private", symbol: "lock.fill", title: "Open Lantern for this week's step", detail: "")
        }

        let medications = household.sortedPeople.flatMap(\.medications)
        let shortest = medications
            .compactMap { m in m.daysOfSupply(on: now).map { (days: $0, runsOut: m.runsOutOn) } }
            .min { $0.days < $1.days }

        return WidgetSnapshot(targetDays: report.targetDays, hasPeople: report.people > 0,
                              foodDays: report.foodDays, waterDays: report.waterDays,
                              medicineDays: shortest?.days, medicineRunsOut: shortest?.runsOut,
                              stepTitle: step?.title, stepSymbol: step?.symbol, updatedAt: now)
    }

    static func publish(items: [SupplyItem], tasks: [MaintenanceTask], household: Household?, now: Date = Date()) {
        let lock = UserDefaults.standard.bool(forKey: AppSettings.appLockEnabled)
        let snapshot = snapshot(items: items, tasks: tasks, household: household, lockEnabled: lock, now: now)
        if snapshot.save() {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.readinessKind)
        }
    }
}
