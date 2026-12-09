import ActivityKit
import WidgetKit
import SwiftUI

/// The fridge and freezer clocks on the Lock Screen and in the Dynamic Island during an outage.
struct OutageLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OutageActivityAttributes.self) { context in
            OutageLockScreenView(startedAt: context.attributes.startedAt, state: context.state)
                .activityBackgroundTint(Color.widgetNight)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "lantern://outage"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Power out", systemImage: "powerplug.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            OutageClock(title: "Fridge", symbol: "refrigerator.fill", deadline: context.state.fridgeDeadline, pastText: "Past 4 hours")
                            OutageClock(title: context.state.freezerIsFull ? "Freezer, full" : "Freezer, half full", symbol: "snowflake",
                                        deadline: context.state.freezerDeadline, pastText: "Check it")
                        }
                        // The corner regions beside the camera are too narrow for a time, so it sits here.
                        Text("Since \(context.attributes.startedAt.formatted(date: .omitted, time: .shortened)). \(context.state.fridgeDeadline > Date() ? "Keep both doors shut." : "Never taste to check.")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "refrigerator.fill").foregroundStyle(Color.widgetAmberOnNight)
            } compactTrailing: {
                // Small and fixed in width: a timer otherwise asks for the whole island and gets cut short.
                OutageCountdown(deadline: next(context.state), pastText: "Check", alignment: .trailing)
                    .font(.caption2.weight(.semibold))
                    .frame(width: 58, alignment: .trailing)
            } minimal: {
                Image(systemName: "powerplug.fill").foregroundStyle(Color.widgetAmberOnNight)
            }
            .widgetURL(URL(string: "lantern://outage"))
        }
    }

    /// The clock that runs out next: the fridge until it is past, then the freezer.
    private func next(_ state: OutageActivityAttributes.ContentState) -> Date {
        state.fridgeDeadline > Date() ? state.fridgeDeadline : state.freezerDeadline
    }
}

struct OutageLockScreenView: View {
    let startedAt: Date
    let state: OutageActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Power out", systemImage: "powerplug.fill").font(.subheadline.weight(.semibold))
                Spacer()
                Text("since \(startedAt.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            HStack(spacing: 12) {
                OutageClock(title: "Fridge", symbol: "refrigerator.fill", deadline: state.fridgeDeadline, pastText: "Past 4 hours")
                OutageClock(title: state.freezerIsFull ? "Freezer, full" : "Freezer, half full", symbol: "snowflake",
                            deadline: state.freezerDeadline, pastText: "Check it")
            }
            Text(state.fridgeDeadline > Date() ? "Keep both doors shut." : "Fridge: toss meat, dairy, eggs and leftovers. Never taste to check.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

/// One clock: a label and the time left.
struct OutageClock: View {
    let title: String
    let symbol: String
    let deadline: Date
    let pastText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption).lineLimit(1)
            OutageCountdown(deadline: deadline, pastText: pastText).font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Counts down to the deadline, then says what to do. The system keeps the timer moving on its own.
struct OutageCountdown: View {
    let deadline: Date
    let pastText: String
    var alignment: TextAlignment = .leading

    var body: some View {
        if deadline > Date() {
            Text(timerInterval: Date()...deadline, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(alignment)
        } else {
            Text(pastText)
        }
    }
}
