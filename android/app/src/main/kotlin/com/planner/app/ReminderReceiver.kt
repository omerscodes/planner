package com.planner.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ReminderScheduler.ACTION_CANCEL_RETRY) {
            PlannerRefresh.attempt("notification cancellation recovery") {
                ReminderScheduler.retryPendingCancellations(context)
            }
            return
        }
        if (intent.action != ReminderScheduler.ACTION) return
        val id = intent.getStringExtra(ReminderScheduler.EXTRA_ID) ?: return
        val token = intent.getStringExtra(ReminderScheduler.EXTRA_TOKEN) ?: return
        PlannerRefresh.attempt("reminder delivery") { ReminderScheduler.fire(context, id, token) }
    }
}
