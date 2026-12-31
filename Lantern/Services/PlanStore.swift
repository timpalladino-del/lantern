import Foundation
import StoreKit

/// What a household has. Free is one person and 50 items. Whole House is one payment and covers everyone.
/// Duo, Family 6 and Family 10 are the yearly plans sold before 1.1: no longer offered, still honored.
/// Everything in the Toolkit is free either way.
enum Plan: Int, Comparable, CaseIterable {
    case free = 0, duo, family6, family10, group50, wholeHouse

    static func < (a: Plan, b: Plan) -> Bool { a.rawValue < b.rawValue }

    /// The one thing on sale.
    static let sold: Plan = .wholeHouse

    var productID: String? {
        switch self {
        case .free: return nil
        case .duo: return "io.kismetstudio.lantern.duo"
        case .family6: return "io.kismetstudio.lantern.family6"
        case .family10: return "io.kismetstudio.lantern.family10"
        case .group50: return "io.kismetstudio.lantern.group50"
        case .wholeHouse: return "io.kismetstudio.lantern.wholehouse"
        }
    }

    init?(productID: String) {
        guard let p = Plan.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = p
    }

    var title: String {
        switch self {
        case .free: return "Free"
        case .duo: return "Duo"
        case .family6: return "Family 6"
        case .family10: return "Family 10"
        case .group50: return "Group 50"
        case .wholeHouse: return "Whole House"
        }
    }

    /// Whole House has no ceiling.
    var maxPeople: Int {
        switch self {
        case .free: return 1
        case .duo: return 2
        case .family6: return 6
        case .family10, .group50: return 10
        case .wholeHouse: return .max
        }
    }

    var isPaid: Bool { self != .free }

    /// A yearly plan from before 1.1. It renews until its owner cancels it.
    var isYearly: Bool { isPaid && self != .wholeHouse }

    /// One line under the plan name, used by the paywall and Settings.
    var peopleLine: String {
        switch self {
        case .free: return "One person, \(PlanStore.freeItemLimit) items, the whole Toolkit"
        case .duo: return "Two people in your house"
        case .family6: return "Up to 6 people in your house"
        case .family10: return "Up to 10 people in your house"
        case .group50: return "Up to 50 households, for organizers"
        case .wholeHouse: return "Everyone in your house, unlimited supplies"
        }
    }

    /// Fallback price for when the App Store has not answered yet.
    var fallbackPrice: String {
        switch self {
        case .free: return "$0"
        case .duo: return "$7.99"
        case .family6: return "$12.99"
        case .family10: return "$19.99"
        case .group50: return "$49.99"
        case .wholeHouse: return "$15.99"
        }
    }
}

/// Why the paywall is being shown. The headline changes with it.
enum PaywallReason: Identifiable, Equatable {
    case secondPerson(coveredDays: Double?)
    case itemLimit
    /// A yearly plan from before 1.1 that the household has outgrown.
    case morePeople
    case feature(String)
    case plans

    var id: String {
        switch self {
        case .secondPerson: return "secondPerson"
        case .itemLimit: return "itemLimit"
        case .morePeople: return "morePeople"
        case .feature(let f): return "feature-\(f)"
        case .plans: return "plans"
        }
    }
}

/// StoreKit 2. One non-consumable, Whole House, bought once. The yearly plans sold before 1.1 still count
/// for as long as they are active. No account: the entitlement lives in the App Store receipt and is
/// shared through Family Sharing.
@MainActor
@Observable
final class PlanStore {
    static let shared = PlanStore()
    nonisolated static let freeItemLimit = 50
    nonisolated static let freeKitLimit = 1

    private(set) var plan: Plan = .free
    /// True while a yearly plan from before 1.1 is still active, whatever else is owned.
    /// Settings uses it to point at "Manage subscription" so nobody pays for both by accident.
    private(set) var hasYearlyPlan = false
    private(set) var products: [Product] = []
    private(set) var isWorking = false
    var lastError: String?
    /// Set by a view that cannot present a sheet itself (it is dismissing). RootView presents it.
    var pendingPaywall: PaywallReason?

    private var updates: Task<Void, Never>?
    private var debugPlan: Plan?

    private init() {}

    func start() {
        #if DEBUG
        // Hosting the unit tests: StoreKit binds to whichever store it is asked about first, so the app
        // stays quiet and lets a test open its local store before anything else does.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-plan"), i + 1 < args.count {
            debugPlan = ["free": .free, "duo": .duo, "family6": .family6, "family10": .family10, "group50": .group50, "wholehouse": .wholeHouse][args[i + 1]]
        }
        #endif
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
        Task {
            await loadProducts()
            await refresh()
        }
    }

    func loadProducts() async {
        guard let id = Plan.sold.productID else { return }
        do {
            products = try await Product.products(for: [id])
            if !products.isEmpty { lastError = nil }
        } catch {
            lastError = "The App Store didn't answer. Check your connection and try again."
        }
    }

    /// Highest active entitlement wins.
    func refresh() async {
        var best = Plan.free
        var yearly = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            guard let p = Plan(productID: t.productID) else { continue }
            if p.isYearly { yearly = true }
            if p > best { best = p }
        }
        if let debugPlan { best = debugPlan; yearly = debugPlan.isYearly }
        plan = best
        hasYearlyPlan = yearly
    }

    func product(for plan: Plan) -> Product? {
        products.first { $0.id == plan.productID }
    }

    func price(for plan: Plan) -> String {
        product(for: plan)?.displayPrice ?? plan.fallbackPrice
    }

    /// Returns true when the purchase went through (or was already owned).
    @discardableResult
    func purchase(_ target: Plan) async -> Bool {
        isWorking = true
        defer { isWorking = false }
        lastError = nil
        if product(for: target) == nil { await loadProducts() }
        guard let product = product(for: target) else {
            lastError = "The App Store didn't answer. Check your connection and try again."
            return false
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let t) = verification { await t.finish() }
                await refresh()
                return plan >= target
            case .pending:
                lastError = "Waiting for approval. Whole House unlocks as soon as it comes through."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        try? await AppStore.sync()
        await refresh()
    }

    // MARK: Gates

    func canAddItem(currentCount: Int) -> Bool {
        plan.isPaid || currentCount < PlanStore.freeItemLimit
    }

    func canAddKit(currentCount: Int) -> Bool {
        plan.isPaid || currentCount < PlanStore.freeKitLimit
    }

    func canAddItems(_ n: Int, currentCount: Int) -> Bool {
        plan.isPaid || currentCount + n <= PlanStore.freeItemLimit
    }

    /// People beyond the plan can still be added (readiness needs them); this says whether they are covered.
    func covers(peopleCount: Int) -> Bool {
        peopleCount <= plan.maxPeople
    }

    /// Per-person features (medications, profile links, cards) for the person at this position in the household.
    func coversPerson(at index: Int) -> Bool {
        index < plan.maxPeople
    }

    func reasonForAdding(personNumber n: Int) -> PaywallReason? {
        if covers(peopleCount: n) { return nil }
        return plan == .free ? .secondPerson(coveredDays: nil) : .morePeople
    }
}
