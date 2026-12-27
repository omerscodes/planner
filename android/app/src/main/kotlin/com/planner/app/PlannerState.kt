package com.planner.app

import android.content.Context
import org.json.JSONObject
import org.json.JSONArray
import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.util.Log
import java.util.Calendar
import java.util.UUID
import java.text.SimpleDateFormat
import java.util.Locale

data class WidgetRow(
    val isHeader: Boolean,
    val title: String,
    val taskId: String?,
    val done: Boolean,
    val categoryId: String? = null,
)

/** Reads/writes planner_state_json in the original private preferences file (upgrade-compatible). */
object PlannerStorage {
    private class UnsupportedStateVersion : IllegalStateException("Incompatible Planner state")
    private const val JOURNAL_FORMAT = "formatVersion"
    private const val PREFS = "HomeWidgetPreferences"
    private const val KEY = "planner_state_json"
    // Written before SQLite's user preference changes. A process death or
    // incomplete snapshot sync must not keep showing old private titles.
    private const val PRIVACY_GUARD = "planner_privacy_guard"
    const val PAGE_SIZE = 7

    // The snapshot is written only by Flutter. These operations are durable
    // and independent of snapshot publication, including after process death.
    private const val JOURNAL_PREFS = "planner_native_journal"
    private const val JOURNAL_KEY = "actions"
    private const val JOURNAL_BACKUP = "actionsBackup"
    private fun journalPrefs(ctx: Context) =
        ctx.getSharedPreferences(JOURNAL_PREFS, Context.MODE_PRIVATE)

    private fun validId(value: Any?): Boolean = value is String && value.isNotBlank()

    private fun validDay(value: Any?): Boolean =
        value is String && Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}").matches(value) &&
            try { java.time.LocalDate.parse(value); true } catch (_: Exception) { false }

    private fun requireJournalVersion(ctx: Context) {
        val all = journalPrefs(ctx).all
        if (all.containsKey(JOURNAL_FORMAT) && all[JOURNAL_FORMAT] != 1) {
            throw UnsupportedStateVersion()
        }
    }

    private fun journal(ctx: Context): JSONArray {
        requireJournalVersion(ctx)
        val prefs = journalPrefs(ctx)
        val records = prefs.all
        val primary = records[JOURNAL_KEY] as? String
        val backup = records[JOURNAL_BACKUP] as? String
        // Absent records mean no actions. Wrong-typed records are corruption,
        // not an empty queue; attempt the redundant copy before failing closed.
        if (!records.containsKey(JOURNAL_KEY) && !records.containsKey(JOURNAL_BACKUP)) return JSONArray()
        fun parse(raw: String?): JSONArray? = try {
            raw?.let { JSONArray(it) }?.also { a ->
                val ids = HashSet<String>()
                for (i in 0 until a.length()) {
                    val entry = a.getJSONObject(i)
                    val id = entry.opt("id")
                    require(id is String && id.isNotBlank() && id.length <= 100 && ids.add(id))
                    when (entry.opt("kind")) {
                        "done" -> require(validId(entry.opt("taskId")) && entry.opt("done") is Boolean)
                        "page" -> require((entry.opt("page") as? Int)?.let { it >= 0 } == true)
                        "reset" -> require(validId(entry.opt("categoryId")) &&
                            (entry.opt("hour") as? Int)?.let { it in 0..23 } == true &&
                            validDay(entry.opt("day")))
                        else -> if (entry.opt("kind") is String) throw UnsupportedStateVersion()
                            else error("Invalid native operation")
                    }
                }
            }
        } catch (e: UnsupportedStateVersion) { throw e }
        catch (_: Exception) { null }
        parse(primary)?.let { return it }
        val recovered = parse(backup) ?: error("Native journal unreadable")
        // Preserve the primary record for diagnostics/recovery before repair.
        if (records.containsKey(JOURNAL_KEY)) {
            check(prefs.edit().putString("quarantinedActions", primary ?: "<non-string record>").commit())
        }
        saveJournal(ctx, recovered)
        Log.w("Planner", "Recovered native journal from redundant record")
        return recovered
    }

    private fun saveJournal(ctx: Context, actions: JSONArray) {
        requireJournalVersion(ctx)
        val raw = actions.toString()
        check(journalPrefs(ctx).edit().putInt(JOURNAL_FORMAT, 1).putString(JOURNAL_KEY, raw)
            .putString(JOURNAL_BACKUP, raw).commit()) {
            "Could not persist Planner actions"
        }
    }

    fun readSnapshot(ctx: Context): String? =
        try {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
        } catch (_: ClassCastException) {
            // Flutter's authoritative SQLite copy can republish this snapshot.
            Log.w("Planner", "Invalid snapshot preference type")
            null
        }

    private fun requireSnapshotVersion(state: JSONObject) {
        if (state.has("schemaVersion") && state.opt("schemaVersion") != 1) {
            throw UnsupportedStateVersion()
        }
        if (state.has("nativeJournalVersion")) {
            val version = state.opt("nativeJournalVersion")
            if (version != 0 && version != 1) throw UnsupportedStateVersion()
        }
    }

    @Synchronized
    fun readSnapshotForBoot(ctx: Context): JSONObject? =
        readSnapshot(ctx)?.let { JSONObject(it).also(::validateSnapshot) }

    private fun validateSnapshot(state: JSONObject) {
        requireSnapshotVersion(state)
        val categoryIds = HashSet<String>()
        for (key in listOf("categories", "tasks")) {
            val rows = state.getJSONArray(key)
            val ids = if (key == "categories") categoryIds else HashSet<String>()
            for (i in 0 until rows.length()) {
                val row = rows.getJSONObject(i)
                val id = row.opt("id")
                require(id is String && id.isNotBlank() && ids.add(id)) { "Invalid snapshot IDs" }
                require(row.opt("title") is String) { "Invalid snapshot title" }
                if (key == "tasks") {
                    val categoryId = row.opt("categoryId")
                    require(categoryId is String && categoryId in categoryIds && row.opt("isDone") is Boolean) {
                        "Invalid snapshot task"
                    }
                }
            }
        }
        if (state.has("hideTaskTitles")) require(state.opt("hideTaskTitles") is Boolean)
        if (state.has("appliedNativeActions")) {
            val applied = state.getJSONArray("appliedNativeActions")
            val ids = HashSet<String>()
            for (i in 0 until applied.length()) {
                val id = applied.opt(i)
                require(id is String && id.isNotBlank() && ids.add(id)) { "Invalid native receipts" }
            }
        }
    }

    /** Persist this before changing the SQLite setting; display remains
     * private until a canonical publication atomically clears the guard. */
    @Synchronized
    fun guardPrivacy(ctx: Context) {
        check(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(PRIVACY_GUARD, true).commit()) { "Could not guard private surfaces" }
    }

    /** Acknowledgment is only safe after this synchronous disk commit. */
    @Synchronized
    fun publish(ctx: Context, raw: String) {
        val state = JSONObject(raw)
        validateSnapshot(state)
        require(state.optInt("nativeJournalVersion") == 1)
        // Preserve valid but incompatible state rather than replacing it with
        // an older writer. A malformed known snapshot can still be rebuilt.
        val prior = readSnapshot(ctx)?.let {
            try { JSONObject(it) } catch (_: org.json.JSONException) { null }
        }
        if (prior != null) requireSnapshotVersion(prior)
        requireJournalVersion(ctx)
        check(ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY, raw).remove(PRIVACY_GUARD).commit()) { "Could not persist Planner snapshot" }
    }

    @Synchronized
    fun readJournal(ctx: Context): String = journal(ctx).toString()

    @Synchronized
    fun acknowledge(ctx: Context, ids: List<String>) {
        val snapshot = readSnapshot(ctx)?.let { JSONObject(it).also(::validateSnapshot) }
        val applied = snapshot?.optJSONArray("appliedNativeActions") ?: JSONArray()
        val published = (0 until applied.length()).map { applied.getString(it) }.toSet()
        require(ids.all { it in published }) { "Action not in committed snapshot" }
        val accepted = ids.toHashSet()
        val old = journal(ctx)
        val remaining = JSONArray()
        for (i in 0 until old.length()) {
            val action = old.getJSONObject(i)
            if (action.optString("id") !in accepted) remaining.put(action)
        }
        saveJournal(ctx, remaining)
    }

    private fun action(kind: String) =
        JSONObject().put("id", UUID.randomUUID().toString()).put("kind", kind)

    private fun apply(state: JSONObject, a: JSONObject, tasksById: Map<String, JSONObject>) {
        val tasks = state.optJSONArray("tasks") ?: JSONArray()
        when (a.optString("kind")) {
            "done" -> {
                tasksById[a.optString("taskId")]?.put("isDone", a.getBoolean("done"))
            }
            "page" -> state.put("currentPage", a.getInt("page"))
            "reset" -> {
                val cats = state.optJSONArray("categories") ?: return
                for (i in 0 until cats.length()) {
                    val c = cats.getJSONObject(i)
                    val id = c.optString("id")
                    if (id != a.optString("categoryId") ||
                        c.optInt("resetHour", -1) != a.optInt("hour", -2)) continue
                    val day = a.getString("day")
                    val prior = resetMarker(c)
                    if (prior.isNotEmpty() && day <= prior) continue
                    c.put("lastResetDay", day)
                    if (prior.isEmpty()) continue
                    for (j in 0 until tasks.length()) {
                        val t = tasks.getJSONObject(j)
                        if (t.optString("categoryId") != id) continue
                        if (t.optBoolean("isDone")) t.put("isDone", false)
                        else if (id != "tasks" && !c.optBoolean("carryOver", true)) {
                            t.put("categoryId", "tasks")
                        }
                    }
                }
            }
        }
    }

    // Android's JSONObject may stringify JSONObject.NULL as "null"; this
    // is not a reset marker and must not block all future daily resets.
    private fun resetMarker(category: JSONObject): String =
        category.opt("lastResetDay").let { if (validDay(it)) it as String else "" }

    private fun dayKey(hour: Int): String {
        val date = java.util.GregorianCalendar()
        if (date.get(Calendar.HOUR_OF_DAY) < hour) date.add(Calendar.DAY_OF_YEAR, -1)
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(date.time)
    }

    @Synchronized
    fun load(ctx: Context): JSONObject? {
        val raw = readSnapshot(ctx) ?: return null
        return try {
            val state = JSONObject(raw)
            // A syntactically valid but incomplete snapshot must not be
            // mistaken for an empty task list (e.g. by the reminder receiver).
            validateSnapshot(state)
            if (ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(PRIVACY_GUARD, false)) {
                state.put("hideTaskTitles", true)
            }
            val actions = journal(ctx)
            val tasks = state.getJSONArray("tasks")
            // Task IDs are validated unique; reset/page operations do not change IDs.
            // Build once only when a journal actually needs replay.
            val tasksById = if (actions.length() == 0) emptyMap() else
                (0 until tasks.length()).associate { i ->
                    val task = tasks.getJSONObject(i)
                    task.getString("id") to task
                }
            val applied = state.optJSONArray("appliedNativeActions") ?: JSONArray()
            val accepted = (0 until applied.length()).map { applied.getString(it) }.toHashSet()
            for (i in 0 until actions.length()) {
                val a = actions.getJSONObject(i)
                if (a.optString("id") !in accepted) apply(state, a, tasksById)
            }
            val cats = state.optJSONArray("categories") ?: JSONArray()
            var added = false
            for (i in 0 until cats.length()) {
                val c = cats.getJSONObject(i)
                val hour = c.optInt("resetHour", -1)
                if (hour !in 0..23) continue
                val day = dayKey(hour)
                val last = resetMarker(c)
                if (last.isEmpty() || day > last) {
                    val a = action("reset").put("categoryId", c.getString("id"))
                        .put("hour", hour).put("day", day)
                    actions.put(a)
                    apply(state, a, tasksById)
                    added = true
                }
            }
            if (added) saveJournal(ctx, actions)
            state
        } catch (e: Exception) {
            Log.w("Planner", "Could not load widget state: " + e.javaClass.simpleName)
            null
        }
    }

    /** The title the user chose in the app (falls back to "Planner"). */
    fun title(state: JSONObject?): String {
        if (state?.optBoolean("hideTaskTitles", false) == true) return "Planner"
        val t = state?.optString("appTitle", "")?.trim().orEmpty()
        return if (t.isEmpty()) "Planner" else externalText(t)
    }

    // RemoteViews and notifications cross Android Binder with a finite parcel
    // size. Preserve full Unicode text in SQLite/snapshot; only bound rendered
    // text and accessibility labels. Never split a UTF-16 surrogate pair.
    fun externalText(value: String, maxCodePoints: Int = 512): String {
        require(maxCodePoints > 0)
        if (value.codePointCount(0, value.length) <= maxCodePoints) return value
        return value.substring(0, value.offsetByCodePoints(0, maxCodePoints - 1)) + "…"
    }

    @Synchronized
    fun toggle(ctx: Context, taskId: String): Boolean? {
        val state = load(ctx) ?: return null
        val tasks = state.optJSONArray("tasks") ?: return null
        for (i in 0 until tasks.length()) {
            val t = tasks.getJSONObject(i)
            if (t.optString("id") == taskId) {
                val done = !t.optBoolean("isDone", false)
                val next = journal(ctx).put(action("done").put("taskId", taskId).put("done", done))
                saveJournal(ctx, next)
                return done
            }
        }
        return null
    }

    @Synchronized
    fun changePage(ctx: Context, delta: Int, size: Int = PAGE_SIZE, wrap: Boolean = false) {
        val state = load(ctx) ?: return
        val count = pageCount(rows(state), size)
        val cur = state.optInt("currentPage", 0).coerceIn(0, count - 1)
        val next = cur.toLong() + delta.toLong()
        val page = if (wrap) Math.floorMod(next, count.toLong()).toInt()
            else next.coerceIn(0L, (count - 1).toLong()).toInt()
        if (page != cur) saveJournal(ctx, journal(ctx).put(action("page").put("page", page)))
    }

    /** Build tomorrow's wall-clock boundary independently of today's DST
     * normalization. A skipped local hour should not shift tomorrow's alarm. */
    fun nextResetAt(now: Long, hour: Int, zone: java.util.TimeZone = java.util.TimeZone.getDefault()): Long {
        fun at(days: Int): Long = Calendar.getInstance(zone).apply {
            timeInMillis = now
            add(Calendar.DAY_OF_YEAR, days)
            set(Calendar.HOUR_OF_DAY, hour)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val today = at(0)
        return if (today > now) today else at(1)
    }

    /** A best-effort inexact reset refresh while a widget or card is enabled. */
    fun scheduleResetRefresh(ctx: Context, state: JSONObject? = load(ctx)) {
        val manager = ctx.getSystemService(AlarmManager::class.java)
        val intent = Intent(ctx, PlannerActionReceiver::class.java)
            .setAction(PlannerActionReceiver.ACTION_RESET_REFRESH)
        val pending = PendingIntent.getBroadcast(ctx, 93, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val widgets = AppWidgetManager.getInstance(ctx)
            .getAppWidgetIds(ComponentName(ctx, PlannerWidgetProvider::class.java))
        if (widgets.isEmpty() && !LockScreenCard.isEnabled(ctx)) {
            manager.cancel(pending)
            return
        }
        val cats = state?.optJSONArray("categories") ?: run {
            manager.cancel(pending)
            return
        }
        var earliest = Long.MAX_VALUE
        val now = System.currentTimeMillis()
        for (i in 0 until cats.length()) {
            val hour = cats.getJSONObject(i).optInt("resetHour", -1)
            if (hour !in 0..23) continue
            val at = nextResetAt(now, hour)
            earliest = minOf(earliest, at)
        }
        if (earliest == Long.MAX_VALUE) manager.cancel(pending)
        else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, earliest, pending)
    }

    /** A heading is never the last row of a page unless nothing follows it. */
    fun pages(rows: List<WidgetRow>, size: Int): List<List<WidgetRow>> {
        require(size > 0) { "Page size must be positive" }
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

    private fun privateCategoryTitle(id: String): String = when (id) {
        "important" -> "Important Tasks"
        "daily" -> "Daily Tasks"
        "tasks" -> "Tasks"
        else -> "List"
    }

    fun rows(state: JSONObject): List<WidgetRow> {
        val cats = state.optJSONArray("categories") ?: return emptyList()
        // Privacy mode: show a generic label; ids and done state still drive the tap actions.
        val hide = state.optBoolean("hideTaskTitles", false)
        val tasks = state.optJSONArray("tasks")
        val allTasks = (0 until (tasks?.length() ?: 0)).map { tasks!!.getJSONObject(it) }
            .sortedWith(compareBy<JSONObject>({ it.optString("createdAt") }, { it.optString("id") }))
        val byCategory = allTasks.groupBy { it.optString("categoryId") }
        val out = ArrayList<WidgetRow>()
        val sortedCats = (0 until cats.length()).map { cats.getJSONObject(it) }
            .sortedBy { it.optInt("sortOrder", 0) }
        for (c in sortedCats) {
            val mine = byCategory[c.optString("id")].orEmpty()
            val id = c.optString("id")
            out.add(WidgetRow(true, if (hide) privateCategoryTitle(id) else externalText(c.optString("title")), null, false, id))
            if (!c.optBoolean("isCollapsed", false)) {
                for (t in mine) {
                    out.add(WidgetRow(false, if (hide) "Task" else externalText(t.optString("title")), t.optString("id"), t.optBoolean("isDone", false)))
                }
            }
        }
        return out
    }
}
