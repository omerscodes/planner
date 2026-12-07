// Compiled together with ios/Shared/PlannerState.swift by CI (see ci.yml).
import Foundation

func check(_ ok: Bool, _ msg: String) {
    if !ok { fputs("FAIL: \(msg)\n", stderr); exit(1) }
}

// A snapshot with unknown keys and missing optional flags must still decode.
let json = """
{"updatedAt":"2026-11-30T00:00:00Z","currentPage":0,"futureKey":1,
 "categories":[{"id":"daily","title":"Daily","extra":"x"}],
 "tasks":[{"id":"t1","title":"A","categoryId":"daily","isDone":true}]}
"""
let state = try! JSONDecoder().decode(PState.self, from: Data(json.utf8))
check(state.categories[0].sortOrder == 0 && !state.categories[0].isCollapsed, "category defaults")
check(state.tasks[0].isDone && !state.tasks[0].hasReminder && state.tasks[0].createdAt == "", "task defaults")

// The memberwise init (used by PState.sample) must still exist and round-trip.
let data = try! JSONEncoder().encode(PState.sample)
let back = try! JSONDecoder().decode(PState.self, from: data)
check(back.tasks.count == PState.sample.tasks.count, "sample round trip")

// id/title/categoryId stay required.
let bad = Data(#"{"updatedAt":"","currentPage":0,"categories":[{"title":"x"}],"tasks":[]}"#.utf8)
check((try? JSONDecoder().decode(PState.self, from: bad)) == nil, "missing id must fail")
// Contract versioning and per-task merge stamps.
check(state.schemaVersion == 1, "legacy payload reads as schemaVersion 1")
check(state.tasks[0].revision == 0 && state.tasks[0].updatedAt == 0, "legacy task has no stamps")

let stamped = """
{"schemaVersion":2,"updatedAt":"x","currentPage":0,"categories":[],
 "tasks":[{"id":"t1","title":"A","categoryId":"c","isDone":false,"revision":4,"updatedAt":1700000000000}]}
"""
var sp = try! JSONDecoder().decode(PState.self, from: Data(stamped.utf8))
check(sp.schemaVersion == 2, "a newer schemaVersion is kept, not rejected")
check(sp.tasks[0].revision == 4 && sp.tasks[0].updatedAt == 1700000000000, "stamps decode unchanged")
sp.tasks[0].isDone.toggle() // what a widget or lock-screen tap does
check(sp.tasks[0].revision == 5 && sp.tasks[0].updatedAt > 1700000000000, "a tap bumps the stamps")
let again = try! JSONDecoder().decode(PState.self, from: try! JSONEncoder().encode(sp))
check(again.schemaVersion == 2 && again.tasks[0].revision == 5 && again.tasks[0].isDone, "stamps round trip")
// Privacy flag: absent means off; when on, rows carry a generic title but the
// ids, done state and open counts that drive the tap actions are unchanged.
check(!state.hideTaskTitles, "hideTaskTitles defaults to false")
check(state.rows.contains { if case .task(let t) = $0 { return t.title == "A" } else { return false } }, "titles shown when off")
let hiddenJson = """
{"schemaVersion":1,"hideTaskTitles":true,"updatedAt":"x","currentPage":0,
 "categories":[{"id":"c","title":"List"}],
 "tasks":[{"id":"t1","title":"Secret dentist","categoryId":"c","isDone":false},
          {"id":"t2","title":"Secret bank","categoryId":"c","isDone":true}]}
"""
let hs = try! JSONDecoder().decode(PState.self, from: Data(hiddenJson.utf8))
check(hs.hideTaskTitles, "hideTaskTitles decodes")
var shown: [String] = [], ids: [String] = [], open = -1
for r in hs.rows {
    switch r {
    case .task(let t): shown.append(t.title); ids.append(t.id)
    case .header(_, _, let n): open = n
    }
}
check(shown == ["Task", "Task"], "task titles are hidden")
check(ids == ["t1", "t2"] && open == 1, "ids and open count are unchanged")
let hs2 = try! JSONDecoder().decode(PState.self, from: try! JSONEncoder().encode(hs))
check(hs2.hideTaskTitles, "hideTaskTitles round trips")
print("swift decode check ok")
