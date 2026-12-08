import Foundation
import ActivityKit

/// Puts the fridge and freezer clocks on the Lock Screen while an outage is running.
/// Nothing here needs the network: the activity is started and ended by the app itself.
@MainActor
enum OutageActivity {
    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private static func state(for outage: OutageEvent) -> OutageActivityAttributes.ContentState {
        .init(fridgeDeadline: outage.fridgeDeadline, freezerDeadline: outage.freezerDeadline, freezerIsFull: outage.freezerIsFull)
    }

    /// The content goes stale at the next deadline, which is when the Lock Screen swaps a countdown for what to do.
    private static func content(for outage: OutageEvent, now: Date = Date()) -> ActivityContent<OutageActivityAttributes.ContentState> {
        let next = [outage.fridgeDeadline, outage.freezerDeadline].filter { $0 > now }.min()
        return ActivityContent(state: state(for: outage), staleDate: next)
    }

    /// Starts the clocks, or brings a running one up to date. Does nothing for an outage whose clocks have both run out.
    static func start(for outage: OutageEvent, now: Date = Date()) {
        guard isAvailable, outage.isActive, outage.freezerDeadline > now else { return }
        if let running = Activity<OutageActivityAttributes>.activities.first {
            let content = content(for: outage, now: now)
            Task { await running.update(content) }
            return
        }
        _ = try? Activity<OutageActivityAttributes>.request(attributes: OutageActivityAttributes(startedAt: outage.startedAt),
                                  content: content(for: outage, now: now), pushType: nil)
    }

    static func update(for outage: OutageEvent, now: Date = Date()) {
        let content = content(for: outage, now: now)
        for activity in Activity<OutageActivityAttributes>.activities {
            Task { await activity.update(content) }
        }
    }

    static func end() {
        for activity in Activity<OutageActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Lines the Lock Screen up with the data: called when Outage mode opens.
    static func sync(active: OutageEvent?) {
        if let active { start(for: active) } else { end() }
    }
}
