import ActivityKit
import Foundation

@available(iOS 16.2, *)
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    private let startedKey = "planner_live_started_at"

    private func content() -> ActivityContent<PlannerActivityAttributes.ContentState> {
        ActivityContent(
            state: PlannerActivityAttributes.ContentState(revision: Date().timeIntervalSince1970),
            staleDate: nil
        )
    }

    /// Reuses a running activity; restarts it when older than 6 h (the system ends activities after ~8 h).
    func start() async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let now = Date().timeIntervalSince1970
        let started = UserDefaults.standard.double(forKey: startedKey)
        if !Activity<PlannerActivityAttributes>.activities.isEmpty, now - started < 6 * 3600 {
            await refresh()
            return
        }
        await stopAll()
        do {
            _ = try Activity.request(
                attributes: PlannerActivityAttributes(),
                content: content(),
                pushType: nil
            )
            UserDefaults.standard.set(now, forKey: startedKey)
        } catch {
            // Activities disabled or too many running: nothing to do.
        }
    }

    func refresh() async {
        for a in Activity<PlannerActivityAttributes>.activities {
            await a.update(content())
        }
    }

    func stopAll() async {
        for a in Activity<PlannerActivityAttributes>.activities {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }
}
