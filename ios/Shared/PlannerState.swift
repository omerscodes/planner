import Foundation

enum PlannerShared {
    static let group = "group.com.planner.app"
    static let key = "planner_state_json"
}

struct PCategory: Codable, Hashable {
    var id: String
    var title: String
    var sortOrder: Int
    var isCollapsed: Bool
    var isSystemDefault: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, sortOrder, isCollapsed, isSystemDefault
    }
}

extension PCategory {
    /// Tolerates snapshots that omit optional flags; id and title stay required.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        sortOrder = try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        isCollapsed = try c.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        isSystemDefault = try c.decodeIfPresent(Bool.self, forKey: .isSystemDefault) ?? false
    }
}

struct PTask: Codable, Hashable {
    var id: String
    var title: String
    var categoryId: String
    /// Any change to `isDone` (a widget or lock-screen tap) bumps the merge stamps.
    var isDone: Bool {
        didSet {
            if isDone != oldValue {
                revision += 1
                updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
            }
        }
    }
    var isImportant: Bool
    var hasReminder: Bool
    var hasDate: Bool
    var tagLabel: String?
    var createdAt: String
    var revision: Int = 0
    var updatedAt: Int64 = 0  // epoch ms

    enum CodingKeys: String, CodingKey {
        case id, title, categoryId, isDone, isImportant, hasReminder, hasDate, tagLabel, createdAt, revision, updatedAt
    }
}

extension PTask {
    /// Tolerates snapshots that omit flags or createdAt; id, title and categoryId stay required.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        categoryId = try c.decode(String.self, forKey: .categoryId)
        isDone = try c.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        isImportant = try c.decodeIfPresent(Bool.self, forKey: .isImportant) ?? false
        hasReminder = try c.decodeIfPresent(Bool.self, forKey: .hasReminder) ?? false
        hasDate = try c.decodeIfPresent(Bool.self, forKey: .hasDate) ?? false
        tagLabel = try c.decodeIfPresent(String.self, forKey: .tagLabel)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

struct PState: Codable {
    var updatedAt: String
    var currentPage: Int
    var categories: [PCategory]
    var tasks: [PTask]
    var appTitle: String? = nil
    var schemaVersion: Int = 1
    /// Privacy mode: `rows` shows a generic title for every task.
    var hideTaskTitles: Bool = false

    enum CodingKeys: String, CodingKey {
        case schemaVersion, updatedAt, currentPage, categories, tasks, appTitle, hideTaskTitles
    }

    static let sample = PState(
        updatedAt: "",
        currentPage: 0,
        categories: [
            PCategory(id: "important", title: "Important Tasks", sortOrder: 0, isCollapsed: false, isSystemDefault: true),
            PCategory(id: "daily", title: "Daily Tasks", sortOrder: 1, isCollapsed: false, isSystemDefault: true),
        ],
        tasks: [
            PTask(id: "s1", title: "Submit project proposal", categoryId: "important", isDone: false, isImportant: true, hasReminder: false, hasDate: true, tagLabel: nil, createdAt: "2026-01-01T00:00:00Z"),
            PTask(id: "s2", title: "Morning stretch", categoryId: "daily", isDone: true, isImportant: false, hasReminder: false, hasDate: false, tagLabel: nil, createdAt: "2026-01-01T00:00:01Z"),
        ]
    )
}

extension PState {
    /// Payloads from before versioning have no `schemaVersion` and read as 1.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        updatedAt = try c.decode(String.self, forKey: .updatedAt)
        currentPage = try c.decode(Int.self, forKey: .currentPage)
        categories = try c.decode([PCategory].self, forKey: .categories)
        tasks = try c.decode([PTask].self, forKey: .tasks)
        appTitle = try c.decodeIfPresent(String.self, forKey: .appTitle)
        hideTaskTitles = try c.decodeIfPresent(Bool.self, forKey: .hideTaskTitles) ?? false
    }
}

extension PTask {
    /// The same task with a generic title; id, state and stamps are untouched.
    var redacted: PTask {
        var copy = self
        copy.title = "Task"
        return copy
    }
}

enum PRow: Identifiable {
    case header(id: String, title: String, openCount: Int)
    case task(PTask)

    var id: String {
        switch self {
        case .header(let id, _, _): return "h_\(id)"
        case .task(let t): return "t_\(t.id)"
        }
    }
}

extension PState {
    /// The title the user chose in the app (falls back to "Planner").
    var title: String {
        let t = (appTitle ?? "").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Planner" : t
    }

    /// Flat list: category header, then its tasks (unless collapsed). Done tasks stay visible so they can be un-checked.
    var rows: [PRow] {
        var out: [PRow] = []
        for c in categories.sorted(by: { $0.sortOrder < $1.sortOrder }) {
            let ts = tasks
                .filter { $0.categoryId == c.id }
                .sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
            out.append(.header(id: c.id, title: c.title, openCount: ts.filter { !$0.isDone }.count))
            if !c.isCollapsed { out.append(contentsOf: ts.map { PRow.task(hideTaskTitles ? $0.redacted : $0) }) }
        }
        return out
    }

    /// A heading is never the last row of a page unless nothing follows it.
    func pages(size: Int) -> [[PRow]] {
        let all = rows
        var out: [[PRow]] = []
        var cur: [PRow] = []
        for (i, row) in all.enumerated() {
            if case .header = row, cur.count == size - 1, i + 1 < all.count {
                if case .task = all[i + 1] {
                    out.append(cur)
                    cur = []
                }
            }
            cur.append(row)
            if cur.count == size {
                out.append(cur)
                cur = []
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out.isEmpty ? [[]] : out
    }

    func pageCount(size: Int) -> Int {
        pages(size: size).count
    }

    func clampedPage(size: Int) -> Int {
        min(max(currentPage, 0), pageCount(size: size) - 1)
    }
}

enum PlannerStorage {
    static var defaults: UserDefaults? { UserDefaults(suiteName: PlannerShared.group) }

    static func load() -> PState? {
        guard let raw = defaults?.string(forKey: PlannerShared.key),
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PState.self, from: data)
    }

    static func save(_ state: PState) {
        var s = state
        s.updatedAt = ISO8601DateFormatter().string(from: Date())
        guard let data = try? JSONEncoder().encode(s),
              let raw = String(data: data, encoding: .utf8) else { return }
        defaults?.set(raw, forKey: PlannerShared.key)
    }
}
