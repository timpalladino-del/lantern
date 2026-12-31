import SwiftUI
import StoreKit

/// One sheet for every upgrade moment. One thing to buy: Whole House, paid once.
/// Ink buttons, never amber. Never shown inside the Toolkit.
struct PaywallView: View {
    let reason: PaywallReason
    @Environment(\.dismiss) private var dismiss
    @State private var store = PlanStore.shared
    @State private var purchased = false

    private let offer = Plan.sold

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    bullets
                    OfferCard(plan: offer, price: store.price(for: offer))
                    cta
                    legal
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
            }
            .onAppear {
                if store.products.isEmpty { Task { await store.loadProducts() } }
            }
            .onChange(of: store.plan) { _, newPlan in
                if newPlan >= offer { purchased = true; dismiss() }
            }
            .sensoryFeedback(.success, trigger: purchased)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "lightbulb.max.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.glow)
                .symbolEffect(.bounce, options: .nonRepeating)
                .accessibilityHidden(true)
            Text(headline).font(.title.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(subhead).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var headline: String {
        switch reason {
        case .secondPerson(let days?):
            let whole = Int(days.rounded(.down))
            return whole <= 0 ? "Lantern covers one person." : "Your household is covered for \(whole) day\(whole == 1 ? "" : "s")."
        case .secondPerson(nil): return "Lantern covers one person."
        case .itemLimit: return "You've tracked \(PlanStore.freeItemLimit) items. That's a real pantry."
        case .morePeople: return "\(offer.title) has room for everyone."
        case .feature(let f): return "\(f) comes with \(offer.title)."
        case .plans: return "Pay once. Cover the whole house."
        }
    }

    private var subhead: String {
        switch reason {
        case .secondPerson: return "\(offer.title) covers everyone under your roof: everyone's medications, a card you can hand to whoever is helping, and no item limit. You pay once and it stays yours."
        case .itemLimit: return "\(offer.title) keeps going: unlimited items, everyone in the house, and reminders for the gear that keeps you safe. You pay once and it stays yours."
        case .morePeople: return "One payment covers everyone in the house, with no limit on people. Once you have it, you can cancel your yearly plan so it does not renew."
        case .feature: return "One payment covers everyone in the house. Everything in the Toolkit stays free."
        case .plans: return store.hasYearlyPlan
            ? "One payment covers everyone in the house, with no limit on people. Once you have it, you can cancel your yearly plan so it does not renew."
            : "One payment covers everyone in the house. No subscription. Everything in the Toolkit stays free, always."
        }
    }

    private var bullets: some View {
        VStack(alignment: .leading, spacing: 12) {
            PaywallBullet(symbol: "person.2.fill", text: "Everyone in the house, with medications and medication cards")
            PaywallBullet(symbol: "shippingbox.fill", text: "Unlimited supplies, not \(PlanStore.freeItemLimit)")
            PaywallBullet(symbol: "paperplane.fill", text: "Profile links, so family fills in their own details")
            PaywallBullet(symbol: "wrench.and.screwdriver.fill", text: "Reminders for the generator, alarms and extinguisher")
            PaywallBullet(symbol: "flashlight.on.fill", text: "The Toolkit stays free for everyone, always", muted: true)
        }
    }

    private var cta: some View {
        VStack(spacing: 10) {
            Button {
                Task { await store.purchase(offer) }
            } label: {
                HStack {
                    if store.isWorking { ProgressView().tint(.white) }
                    Text("Unlock \(offer.title)").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.ink)
            .disabled(store.isWorking)

            Text("\(store.price(for: offer)) once. No subscription, nothing to cancel.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)

            if let err = store.lastError {
                Text(err).font(.footnote).foregroundStyle(Color.ember).multilineTextAlignment(.center)
            }

            Button("Restore purchases") { Task { await store.restore() } }
                .font(.footnote)
                .disabled(store.isWorking)
        }
    }

    private var legal: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Payment is charged to your Apple Account at confirmation. This is a one-time purchase, not a subscription, and it does not renew. Shared with your Apple Family Sharing group.")
            HStack(spacing: 14) {
                Link("Privacy", destination: Legal.privacy)
                Link("Terms", destination: Legal.terms)
            }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }
}

enum Legal {
    static let privacy = URL(string: "https://kismetstudio.io/lantern/privacy")!
    static let terms = URL(string: "https://kismetstudio.io/lantern/terms")!
}

private struct PaywallBullet: View {
    let symbol: String
    let text: String
    var muted = false
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(muted ? Color.secondary : Color.glow)
            Text(text).foregroundStyle(muted ? .secondary : .primary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }
}

/// What is on offer and what it costs. Nothing to choose, so nothing to tap.
private struct OfferCard: View {
    let plan: Plan
    let price: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(plan.title).font(.headline)
                Text(plan.peopleLine).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(price).font(.headline)
                Text("one time").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ink, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(plan.title), \(price), one time, \(plan.peopleLine)")
    }
}

/// A list row that opens the paywall. Used wherever a paid feature is shown to a free household.
struct LockedRow: View {
    let title: String
    let reason: PaywallReason
    @State private var showPaywall = false
    var body: some View {
        Button { showPaywall = true } label: {
            Label(title, systemImage: "lock.fill").foregroundStyle(.primary)
        }
        .sheet(isPresented: $showPaywall) { PaywallView(reason: reason).tint(Color.ink) }
    }
}
