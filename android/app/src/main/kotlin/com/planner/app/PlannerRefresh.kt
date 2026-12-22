package com.planner.app

import android.content.Context
import android.util.Log

/** Keep each external surface independent: one renderer must not prevent the
 * others or a future reset from being refreshed. No service or screen wake-up. */
object PlannerRefresh {
    fun run(ctx: Context) {
        attempt("widget") { PlannerWidgetProvider.refreshAll(ctx) }
        attempt("lock card") { LockScreenCard.refresh(ctx) }
        attempt("reset alarm") { PlannerStorage.scheduleResetRefresh(ctx) }
    }

    fun attempt(label: String, work: () -> Unit) {
        try { work() }
        catch (e: Exception) {
            Log.w("Planner", "$label failed: " + e.javaClass.simpleName)
        }
    }
}
