package com.planner.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import android.view.View
import android.widget.FrameLayout
import org.json.JSONArray

/** QA debug source set ONLY. Protected by android.permission.DUMP in the
 * generated debug manifest. Never ship or merge into the main manifest.
 * A shell-triggered receiver avoids instrumentation's force-stop semantics
 * while exercising production RemoteViews, PendingIntents and AlarmManager.
 */
class StressQaReceiver : BroadcastReceiver() {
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
                "reboot-alarm" -> ReminderScheduler.schedule(context, "t_seed_7",
                    System.currentTimeMillis() + 600000, "Boot recovery QA")
                "idle-alarm" -> ReminderScheduler.schedule(context, "t_seed_8",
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
