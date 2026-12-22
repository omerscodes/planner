package com.planner.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Notifications and alarms are cleared on reboot, so restore them. */
class PlannerBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action in setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED)) {
            // Restore alarms independently of a potentially malformed widget snapshot.
            PlannerRefresh.attempt("reminder restore") { ReminderScheduler.rescheduleAll(context) }
            PlannerRefresh.attempt("lock setting restore") {
                PlannerStorage.readSnapshot(context)?.let {
                    val state = org.json.JSONObject(it)
                    if (state.has("lockScreenEnabled")) {
                        LockScreenCard.syncEnabled(context, state.getBoolean("lockScreenEnabled"))
                    }
                }
            }
            PlannerRefresh.run(context)
        }
    }
}
