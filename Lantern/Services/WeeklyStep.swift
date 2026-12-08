import Foundation

/// One small thing to do this week, picked from the readiness report. No streaks and no score:
/// when the numbers change, the step changes with them.
struct WeeklyStep: Equatable {
    let id: String
    let symbol: String
    let title: String
    let detail: String
    /// Set when the step is something to buy, so it can go on the shopping list in one tap.
    var shoppingName: String? = nil
    var shoppingQuantity: Double = 1
    var shoppingUnit: String = CommonUnit.each.rawValue

    static let shoppingReason = "This week's step"

    /// Critical medication comes first, then whichever of food and water runs out sooner (one more
    /// day of it, not the whole shortfall), then dates, checks and the quieter gaps.
    static func pick(report r: ReadinessReport,
                     expiringNames: [String] = [],
                     dueTaskTitles: [String] = []) -> WeeklyStep? {
        let target = Double(r.targetDays)

        if let m = r.medications
            .filter({ $0.isCritical && ($0.daysOfSupply ?? .infinity) < 7 })
            .min(by: { ($0.daysOfSupply ?? 0) < ($1.daysOfSupply ?? 0) }) {
            let days = m.daysOfSupply ?? 0
            return WeeklyStep(
                id: "med-\(m.id.uuidString)", symbol: "pills.fill",
                title: "Refill \(m.name) for \(m.personName)",
                detail: "\(leftText(days)) left. Ask the pharmacist about an early refill or a vacation supply.")
        }

        if r.people > 0, min(r.foodDays, r.waterDays) < target {
            if r.waterDays <= r.foodDays, r.waterLitersPerDay > 0 {
                let shortGallons = (r.waterLitersPerDay * target - r.waterLiters) / ReadinessReport.litersPerPersonPerDay
                let oneDay = r.waterLitersPerDay / ReadinessReport.litersPerPersonPerDay
                let gallons = max(1, wholeUp(min(oneDay, shortGallons)))
                let after = (r.waterLiters + Double(gallons) * ReadinessReport.litersPerPersonPerDay) / r.waterLitersPerDay
                return WeeklyStep(
                    id: "water", symbol: "drop.fill",
                    title: "Add \(gallons) \(gallons == 1 ? "gallon" : "gallons") of water",
                    detail: movesText("water", from: r.waterDays, to: after, target: r.targetDays),
                    shoppingName: "Water", shoppingQuantity: Double(gallons), shoppingUnit: CommonUnit.gal.rawValue)
            }
            let shortCalories = r.caloriesPerDay * target - r.caloriesOnHand
            let calories = min(r.caloriesPerDay, shortCalories)
            let cans = max(1, wholeUp(calories / caloriesPerCan))
            let after = (r.caloriesOnHand + Double(cans) * caloriesPerCan) / r.caloriesPerDay
            return WeeklyStep(
                id: "food", symbol: "fork.knife",
                title: "Add \(cans) \(cans == 1 ? "can" : "cans") of food",
                detail: movesText("food", from: r.foodDays, to: after, target: r.targetDays)
                    + " Rice, pasta or peanut butter count the same.",
                shoppingName: "Shelf-stable food", shoppingQuantity: Double(cans), shoppingUnit: CommonUnit.can.rawValue)
        }

        if let m = r.medications
            .filter({ ($0.daysOfSupply ?? .infinity) < target })
            .min(by: { ($0.daysOfSupply ?? 0) < ($1.daysOfSupply ?? 0) }) {
            return WeeklyStep(
                id: "med-\(m.id.uuidString)", symbol: "pills.fill",
                title: "Ask about a refill of \(m.name) for \(m.personName)",
                detail: "\(leftText(m.daysOfSupply ?? 0)) left, and your goal is \(r.targetDays) days.")
        }

        if let first = expiringNames.first {
            let more = expiringNames.count - 1
            return WeeklyStep(
                id: "use", symbol: "clock.badge.exclamationmark",
                title: more == 0 ? "Use \(first) this week" : "Use \(first) and \(more) more this week",
                detail: "It is close to its date. Eat it, then replace it on the next shop.")
        }

        if let task = dueTaskTitles.first {
            return WeeklyStep(
                id: "task", symbol: "wrench.and.screwdriver.fill",
                title: task,
                detail: dueTaskTitles.count == 1 ? "One gear check is due. It takes a few minutes."
                                                 : "\(dueTaskTitles.count) gear checks are due. Start with this one.")
        }

        if r.petFoodKcalPerDay > 0, r.petFoodDays < target {
            let pounds = max(1, wholeUp(min(r.petFoodKcalPerDay * 7, r.petFoodKcalPerDay * target - r.petFoodCalories) / 1600))
            return WeeklyStep(
                id: "petfood", symbol: "pawprint.fill",
                title: "Add \(pounds) \(pounds == 1 ? "pound" : "pounds") of pet food",
                detail: "Pet food covers \(ReadinessCalculator.formatDays(r.petFoodDays)) of your \(r.targetDays)-day goal.",
                shoppingName: "Pet food", shoppingQuantity: Double(pounds), shoppingUnit: "lb")
        }

        if !r.hasCash, r.people > 0 {
            return WeeklyStep(
                id: "cash", symbol: "banknote.fill",
                title: "Set aside some cash in small bills",
                detail: "Card readers and ATMs stop with the power. Log it under Cash when it is in the drawer.")
        }

        if let gap = r.gaps.first(where: { $0.id == "formula" || $0.id == "medicine" }) {
            return WeeklyStep(
                id: gap.id, symbol: gap.id == "formula" ? "waterbottle.fill" : "cross.case.fill",
                title: gap.id == "formula" ? "Log the infant formula you have" : "Log your first aid kit",
                detail: gap.detail)
        }

        return nil
    }

    /// One line for the weekly notification.
    var digestLine: String { "This week: \(title)." }

    /// The step for the data as it stands, as the line the weekly notification leads with.
    static func digestLine(items: [SupplyItem], tasks: [MaintenanceTask], household: Household?, now: Date = Date()) -> String? {
        guard let household else { return nil }
        let report = ReadinessCalculator.compute(items: items, tasks: tasks, household: household, now: now)
        let expiring = items.filter { $0.status(on: now).needsAttention && $0.quantity > 0 }
            .sorted { ($0.daysUntilExpiration(from: now) ?? 0) < ($1.daysUntilExpiration(from: now) ?? 0) }
            .map(\.name)
        let due = tasks.filter { $0.isDue(on: now) }.sorted { $0.nextDue < $1.nextDue }.map(\.title)
        return pick(report: report, expiringNames: expiring, dueTaskTitles: due)?.digestLine
    }

    private static let caloriesPerCan: Double = 350

    /// Rounds up to a whole number, forgiving the last few bits of floating point (2.0000000004 is 2, not 3).
    private static func wholeUp(_ value: Double) -> Int {
        Int(((value * 1000).rounded() / 1000).rounded(.up))
    }

    private static func leftText(_ days: Double) -> String {
        let text = ReadinessCalculator.formatDays(days)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func movesText(_ noun: String, from: Double, to: Double, target: Int) -> String {
        "That takes \(noun) from \(ReadinessCalculator.formatDays(from)) to \(ReadinessCalculator.formatDays(to)). Your goal is \(target)."
    }
}
