package com.planner.app

import android.content.Context
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

data class WidgetRow(
    val isHeader: Boolean,
    val title: String,
    val taskId: String?,
    val done: Boolean,
    val categoryId: String? = null,
)

/** Reads/writes planner_state_json in the file used by the Flutter home_widget plugin. */
object PlannerStorage {
    private const val PREFS = "HomeWidgetPreferences"
    private const val KEY = "planner_state_json"
    const val PAGE_SIZE = 7

    fun load(ctx: Context): JSONObject? {
        val raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
            ?: return null
        return try { JSONObject(raw) } catch (e: Exception) { null }
    }

    private fun save(ctx: Context, obj: JSONObject) {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US)
        fmt.timeZone = TimeZone.getTimeZone("UTC")
        obj.put("updatedAt", fmt.format(Date()))
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, obj.toString()).commit()
    }

    /** The title the user chose in the app (falls back to "Planner"). */
    fun title(state: JSONObject?): String {
        val t = state?.optString("appTitle", "")?.trim().orEmpty()
        return if (t.isEmpty()) "Planner" else t
    }

    fun toggle(ctx: Context, taskId: String) {
        val state = load(ctx) ?: return
        val tasks = state.optJSONArray("tasks") ?: return
        for (i in 0 until tasks.length()) {
            val t = tasks.getJSONObject(i)
            if (t.optString("id") == taskId) {
                t.put("isDone", !t.optBoolean("isDone", false))
                // Merge stamps: the app keeps the newer copy of each task.
                t.put("revision", t.optInt("revision", 0) + 1)
                t.put("updatedAt", System.currentTimeMillis())
                save(ctx, state)
                return
            }
        }
    }

    fun changePage(ctx: Context, delta: Int, size: Int = PAGE_SIZE, wrap: Boolean = false) {
        val state = load(ctx) ?: return
        val count = pageCount(rows(state), size)
        val cur = state.optInt("currentPage", 0).coerceIn(0, count - 1)
        val next = cur + delta
        state.put("currentPage", if (wrap) Math.floorMod(next, count) else next.coerceIn(0, count - 1))
        save(ctx, state)
    }

    /** A heading is never the last row of a page unless nothing follows it. */
    fun pages(rows: List<WidgetRow>, size: Int): List<List<WidgetRow>> {
        val out = ArrayList<List<WidgetRow>>()
        var cur = ArrayList<WidgetRow>()
        rows.forEachIndexed { i, row ->
            if (row.isHeader && cur.size == size - 1 && i + 1 < rows.size && !rows[i + 1].isHeader) {
                out.add(cur)
                cur = ArrayList()
            }
            cur.add(row)
            if (cur.size == size) {
                out.add(cur)
                cur = ArrayList()
            }
        }
        if (cur.isNotEmpty()) out.add(cur)
        return if (out.isEmpty()) listOf(emptyList()) else out
    }

    fun pageCount(rows: List<WidgetRow>, size: Int = PAGE_SIZE): Int = pages(rows, size).size

    fun rows(state: JSONObject): List<WidgetRow> {
        val cats = state.optJSONArray("categories") ?: return emptyList()
        // Privacy mode: show a generic label; ids and done state still drive the tap actions.
        val hide = state.optBoolean("hideTaskTitles", false)
        val tasks = state.optJSONArray("tasks")
        val allTasks = (0 until (tasks?.length() ?: 0)).map { tasks!!.getJSONObject(it) }
            .sortedWith(compareBy<JSONObject>({ it.optString("createdAt") }, { it.optString("id") }))
        val out = ArrayList<WidgetRow>()
        val sortedCats = (0 until cats.length()).map { cats.getJSONObject(it) }
            .sortedBy { it.optInt("sortOrder", 0) }
        for (c in sortedCats) {
            val mine = allTasks.filter { it.optString("categoryId") == c.optString("id") }
            out.add(WidgetRow(true, c.optString("title"), null, false, c.optString("id")))
            if (!c.optBoolean("isCollapsed", false)) {
                for (t in mine) {
                    out.add(WidgetRow(false, if (hide) "Task" else t.optString("title"), t.optString("id"), t.optBoolean("isDone", false)))
                }
            }
        }
        return out
    }
}
