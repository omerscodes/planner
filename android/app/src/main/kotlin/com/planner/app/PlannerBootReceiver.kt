package com.planner.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Notifications and alarms are cleared on reboot, so restore them. */
class PlannerBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            LockScreenCard.refresh(context)
            PlannerWidgetProvider.refreshAll(context)
            ReminderScheduler.rescheduleAll(context)
        }
    }
}
