package com.planner.app

import android.content.Context
import android.util.Log

/** Keep each external surface independent: one renderer must not prevent the
 * others or a future reset from being refreshed. No service or screen wake-up. */
object PlannerRefresh {
    fun run(ctx: Context) {
        // All surfaces render one consistent view of the committed state.
        // Avoid reparsing the full snapshot/journal for each widget instance.
        val state = PlannerStorage.load(ctx)
        attempt("widget") { PlannerWidgetProvider.refreshAll(ctx, state) }
        attempt("lock card") { LockScreenCard.refresh(ctx, state) }
        attempt("reset alarm") { PlannerStorage.scheduleResetRefresh(ctx, state) }
    }

    fun attempt(label: String, work: () -> Unit) {
        try { work() }
        catch (e: Exception) {
            Log.w("Planner", "$label failed: " + e.javaClass.simpleName)
        }
    }
}
