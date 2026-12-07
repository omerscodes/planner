import ActivityKit
import Foundation

struct PlannerActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Changes on every update so the Lock Screen view re-reads the shared snapshot.
        var revision: Double
    }
}
