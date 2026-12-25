package com.planner.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import android.view.View
import android.widget.FrameLayout
import org.json.JSONArray
import org.json.JSONObject

/** QA debug source set ONLY. Protected by android.permission.DUMP in the
 * generated debug manifest. Never ship or merge into the main manifest.
 * A shell-triggered receiver avoids instrumentation's force-stop semantics
 * while exercising production RemoteViews, PendingIntents and AlarmManager.
 */
class StressQaReceiver : BroadcastReceiver() {
    private fun stageReminder(context: Context, id: String, at: Long, title: String) {
        // This debug-only fixture installs a short, native-only alarm without
        // opening Flutter (which would drain the pending stress journal). The
        // real seed tasks have hasReminder=false; the production scheduler
        // now correctly rejects alarms for explicitly unscheduled tasks.
        // Republish the RAW snapshot, not the overlay from load(), so pending
        // completion/reset actions remain independently replayable.
        val raw = JSONObject(requireNotNull(PlannerStorage.readSnapshot(context)))
        val tasks = raw.getJSONArray("tasks")
        val task = (0 until tasks.length()).map { tasks.getJSONObject(it) }
            .single { it.getString("id") == id }
        check(!task.getBoolean("isDone"))
        task.put("hasReminder", true)
        PlannerStorage.publish(context, raw.toString())
        ReminderScheduler.schedule(context, id, at, title)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "com.planner.app.qa.STRESS") return
        try {
            when (intent.getStringExtra("stage")) {
                "queue" -> {
                    val state = requireNotNull(PlannerStorage.load(context))
                    check(JSONArray(PlannerStorage.readJournal(context)).length() == 0)
                    check(LockScreenCard.isEnabled(context))
                    check(state.optInt("currentPage") == 0)
                    val widget = PlannerWidgetProvider.buildViews(context, state = state)
                        .apply(context, FrameLayout(context))
                    val lock = LockScreenCard.buildExpandedViews(context, state)
                        .apply(context, FrameLayout(context))
                    // Actual immutable PendingIntents; Android delivers the
                    // production action receiver asynchronously after this returns.
                    repeat(11) { check(widget.findViewById<View>(R.id.chk1).performClick()) }
                    repeat(9) { check(lock.findViewById<View>(R.id.lchk2).performClick()) }
                }
                "reboot-alarm" -> stageReminder(context, "t_seed_7",
                    System.currentTimeMillis() + 600000, "Boot recovery QA")
                "idle-alarm" -> stageReminder(context, "t_seed_8",
                    System.currentTimeMillis() + 25000, "Idle delivery QA")
                else -> error("Invalid QA stage")
            }
            resultCode = 1
        } catch (e: Exception) {
            Log.e("PlannerStress", "QA stage failed", e)
            resultCode = -1
            resultData = e.javaClass.simpleName
        }
    }
}
