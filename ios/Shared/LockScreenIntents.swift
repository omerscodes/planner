import ActivityKit
import AppIntents
import WidgetKit

enum LiveActivityRefresher {
    static func refresh() async {
        let content = ActivityContent(
            state: PlannerActivityAttributes.ContentState(revision: Date().timeIntervalSince1970),
            staleDate: nil
        )
        for a in Activity<PlannerActivityAttributes>.activities {
            await a.update(content)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// LiveActivityIntent runs in the app's process (in the background), so this file
/// must belong to BOTH the Runner and PlannerWidgets targets.
struct ToggleTaskLiveIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Toggle task"
    static let isDiscoverable = false

    @Parameter(title: "Task ID") var taskId: String

    init() {}
    init(taskId: String) { self.taskId = taskId }

    func perform() async throws -> some IntentResult {
        if var s = PlannerStorage.load(),
           let i = s.tasks.firstIndex(where: { $0.id == taskId }) {
            s.tasks[i].isDone.toggle()
            PlannerStorage.save(s)
        }
        await LiveActivityRefresher.refresh()
        return .result()
    }
}

/// `<` and `>` cycle pages; they wrap around at the ends.
struct ChangePageLiveIntent: LiveActivityIntent {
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
        if var s = PlannerStorage.load() {
            let count = s.pageCount(size: pageSize)
            let next = s.clampedPage(size: pageSize) + delta
            s.currentPage = ((next % count) + count) % count
            PlannerStorage.save(s)
        }
        await LiveActivityRefresher.refresh()
        return .result()
    }
}
