package com.planner.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Handles checkmark and page taps (home widget + lock-screen card) without launching the app. */
class PlannerActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Ignore stale card links after the user disabled the card.
        if (intent.data?.authority == "lock" && !LockScreenCard.isEnabled(context)) return
        try {
        when (intent.action) {
            ACTION_RESET_REFRESH -> { PlannerStorage.load(context) }
            ACTION_TOGGLE -> intent.getStringExtra(EXTRA_TASK_ID)?.let {
                if (PlannerStorage.toggle(context, it) == true) {
                    ReminderScheduler.dismissPosted(context, it)
                }
            }
            ACTION_PAGE -> PlannerStorage.changePage(
                context, intent.getIntExtra(EXTRA_DELTA, 0),
                intent.getIntExtra(EXTRA_PAGE_SIZE, PlannerStorage.PAGE_SIZE)
                    .coerceIn(2, PlannerStorage.PAGE_SIZE),
            )
            ACTION_LOCK_NEXT -> PlannerStorage.changePage(
                context, 1, LockScreenCard.pageSize(context), wrap = true,
            )
            else -> return
        }
        PlannerRefresh.run(context)
        } catch (e: Exception) {
            android.util.Log.w("Planner", "Widget action failed: " + e.javaClass.simpleName)
        }
    }

    companion object {
        const val ACTION_RESET_REFRESH = "com.planner.app.action.RESET_REFRESH"
        const val ACTION_TOGGLE = "com.planner.app.action.TOGGLE"
        const val ACTION_PAGE = "com.planner.app.action.PAGE"
        const val ACTION_LOCK_NEXT = "com.planner.app.action.LOCK_NEXT"
        const val EXTRA_TASK_ID = "task_id"
        const val EXTRA_DELTA = "delta"
        const val EXTRA_PAGE_SIZE = "page_size"
    }
}
