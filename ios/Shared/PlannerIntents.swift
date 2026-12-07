import ActivityKit
import AppIntents
import WidgetKit

/// Home Screen widget taps. They are LiveActivityIntents so they run in the app's
/// process (in the background, no launch) and can also refresh the Lock Screen
/// Live Activity. This file must belong to BOTH the Runner and PlannerWidgets targets.
struct ToggleTaskIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Toggle task"
    static let isDiscoverable = false

    @Parameter(title: "Task ID") var taskId: String

    init() {}
    init(taskId: String) { self.taskId = taskId }

    func perform() async throws -> some IntentResult {
        guard var s = PlannerStorage.load(),
              let i = s.tasks.firstIndex(where: { $0.id == taskId }) else { return .result() }
        s.tasks[i].isDone.toggle()
        PlannerStorage.save(s)
        await LiveActivityRefresher.refresh()
        return .result()
    }
}

struct ChangePageIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change page"
    static let isDiscoverable = false

    @Parameter(title: "Delta") var delta: Int
    @Parameter(title: "Page size") var pageSize: Int

    init() {}
    init(delta: Int, pageSize: Int) {
        self.delta = delta
        self.pageSize = pageSize
    }

    func perform() async throws -> some IntentResult {
        guard var s = PlannerStorage.load() else { return .result() }
        let last = s.pageCount(size: pageSize) - 1
        s.currentPage = min(max(s.clampedPage(size: pageSize) + delta, 0), last)
        PlannerStorage.save(s)
        await LiveActivityRefresher.refresh()
        return .result()
    }
}
