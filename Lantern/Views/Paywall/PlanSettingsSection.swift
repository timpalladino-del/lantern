import SwiftUI

/// "Your plan" in Settings.
struct PlanSettingsSection: View {
    @State private var store = PlanStore.shared
    @State private var showPaywall = false

    var body: some View {
        Section {
            LabeledContent("Plan", value: store.plan.title)
            if store.plan < Plan.sold {
                Button(store.plan.isPaid ? "Switch to \(Plan.sold.title)" : "Unlock \(Plan.sold.title)") { showPaywall = true }
                    .sheet(isPresented: $showPaywall) { PaywallView(reason: .plans).tint(Color.ink) }
            }
            if store.hasYearlyPlan {
                Link("Manage subscription", destination: URL(string: "https://apps.apple.com/account/subscriptions")!)
            }
            Button("Restore purchases") { Task { await store.restore() } }
        } header: { Text("Your plan") } footer: { Text(footer) }
    }

    private var footer: String {
        switch store.plan {
        case .free:
            return "\(store.plan.peopleLine). \(Plan.sold.title) covers everyone for one payment. Everything in the Toolkit is free either way."
        case .wholeHouse:
            return store.hasYearlyPlan
                ? "\(store.plan.peopleLine). Paid once, yours to keep. Your yearly plan is still active and you no longer need it: cancel it under Manage subscription so it does not renew."
                : "\(store.plan.peopleLine). Paid once, yours to keep. Shared with your Apple Family Sharing group."
        default:
            return "\(store.plan.peopleLine). Your yearly plan keeps working for as long as you keep it. \(Plan.sold.title) covers everyone for one payment."
        }
    }
}
