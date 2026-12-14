import ActivityKit
import Foundation

/// Zet de lopende timer op het vergrendelscherm en in het eiland, en haalt hem weg als er niets meer loopt. Getoond
/// wordt de timer die het laatst gestart is; een pauze haalt hem weg (een stilstaande klok hoort daar niet).
@MainActor
enum TimerActivity {
    static func sync(_ entries: [TimeEntry]) {
        let running = entries.filter { $0.status == .running && $0.runningSince != nil }
            .sorted { ($0.lastStart ?? .distantPast) > ($1.lastStart ?? .distantPast) }
        let shown = Activity<TimerActivityAttributes>.activities
        guard let entry = running.first, let since = entry.runningSince else {
            for activity in shown { Task { await activity.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let state = TimerActivityAttributes.ContentState(client: entry.client, title: entry.title,
                                                         zero: since.addingTimeInterval(-entry.accumulated),
                                                         others: running.count - 1)
        if let activity = shown.first {
            guard activity.content.state != state else { return }
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(attributes: TimerActivityAttributes(),
                                      content: ActivityContent(state: state, staleDate: nil))
        }
    }
}
