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
            ReminderScheduler.rescheduleAll(context)
            PlannerWidgetProvider.refreshAll(context)
            LockScreenCard.refresh(context)
        }
    }
}
