package com.planner.app

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject
import java.util.UUID

/** One-shot, best-effort reminders; no exact-alarm permission required. */
object ReminderScheduler {
    const val ACTION = "com.planner.app.action.REMINDER"
    const val ACTION_CANCEL_RETRY = "com.planner.app.action.REMINDER_CANCEL_RETRY"
    const val EXTRA_ID = "task_id"
    const val EXTRA_TOKEN = "token"
    const val CHANNEL_ID = "planner_reminders_channel"
    private const val PREFS = "planner_reminders"
    // NotificationManager may still be posting a notice when activeNotifications
    // is queried. Persist just task IDs and a privacy bit until explicit cleanup.
    // Kept outside the pending alarm table, whose records are one-shot.
    private const val POSTED_PREFS = "planner_posted_reminders"
    // Android 11 may accept cancel() before its asynchronously enqueued
    // notification actually posts. Keep a private durable cancellation intent
    // until a bounded follow-up has removed the notice, including after death.
    private const val CANCEL_PREFS = "planner_reminder_cancellations"
    private val cancelHandler by lazy { Handler(Looper.getMainLooper()) }
    private val cancelling = mutableMapOf<String, String>()
    private const val NOTIF_ID = 4202
    private const val MAX_LATE_MS = 24L * 60 * 60 * 1000
    private const val RETRY_MS = 15L * 60 * 1000

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun postedPrefs(ctx: Context) = ctx.getSharedPreferences(POSTED_PREFS, Context.MODE_PRIVATE)
    private fun cancelPrefs(ctx: Context) = ctx.getSharedPreferences(CANCEL_PREFS, Context.MODE_PRIVATE)
    fun count(ctx: Context): Int = prefs(ctx).all.size

    private fun pending(ctx: Context, id: String, token: String): PendingIntent {
        val i = Intent(ctx, ReminderReceiver::class.java).apply {
            action = ACTION
            data = Uri.Builder().scheme("planner").authority("reminder").appendPath(id).build()
            putExtra(EXTRA_ID, id)
            putExtra(EXTRA_TOKEN, token)
        }
        return PendingIntent.getBroadcast(
            ctx, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun setAlarm(ctx: Context, id: String, atMillis: Long, token: String) {
        ctx.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, atMillis, pending(ctx, id, token),
        )
    }

    private fun persist(ctx: Context, id: String, record: JSONObject) {
        check(prefs(ctx).edit().putString(id, record.toString()).commit())
    }

    // Two-phase arm: a process killed between writing the record and installing
    // its alarm leaves a recoverable marker. Re-arming the same PendingIntent
    // replaces it rather than creating a second alarm.
    private fun arm(ctx: Context, id: String, record: JSONObject, trigger: Long) {
        record.put("armed", false).put("triggerAt", trigger)
        persist(ctx, id, record)
        setAlarm(ctx, id, trigger, record.getString("token"))
        record.put("armed", true)
        persist(ctx, id, record)
    }

    @Synchronized
    fun schedule(ctx: Context, id: String, atMillis: Long, title: String) {
        val prior = try {
            prefs(ctx).getString(id, null)?.let { JSONObject(it) }
        } catch (_: Exception) { null }
        // Repeated edits to unrelated task fields must not postpone an inexact
        // alarm. A partially armed record can be repaired using its old token.
        if (prior != null && prior.optLong("at") == atMillis &&
            prior.optString("title") == title && prior.optString("token").isNotEmpty()) {
            if (!prior.optBoolean("armed", false)) {
                arm(ctx, id, prior, maxOf(System.currentTimeMillis(), prior.optLong("triggerAt", atMillis)))
            }
            return
        }
        if (prior == null || prior.optLong("at") != atMillis) dismissPosted(ctx, id)
        val token = UUID.randomUUID().toString()
        val saved = JSONObject().put("at", atMillis).put("title", title).put("token", token)
        arm(ctx, id, saved, atMillis)
    }

    private fun hasNotice(ctx: Context, id: String): Boolean =
        ctx.getSystemService(NotificationManager::class.java).activeNotifications.any {
            it.tag == id && it.id == NOTIF_ID
        }

    private fun cancellationAlarm(ctx: Context): PendingIntent = PendingIntent.getBroadcast(
        ctx, 0, Intent(ctx, ReminderReceiver::class.java).setAction(ACTION_CANCEL_RETRY),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun guardCancellationRecovery(ctx: Context) {
        // In-process retries are prompt. This best-effort inexact alarm is a
        // fallback if Android kills the process before the retries finish.
        val manager = ctx.getSystemService(AlarmManager::class.java)
        val pending = cancellationAlarm(ctx)
        if (cancelPrefs(ctx).all.isEmpty()) manager.cancel(pending)
        else manager.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + 30_000, pending)
    }

    private fun startCancellation(ctx: Context, id: String) {
        if (cancelling.containsKey(id)) return
        val ticket = UUID.randomUUID().toString()
        cancelling[id] = ticket
        val app = ctx.applicationContext
        for (delay in listOf(250L, 750L, 1500L, 3000L, 4000L)) {
            cancelHandler.postDelayed({
                PlannerRefresh.attempt("notification cancellation retry") {
                    retryCancellation(app, id, ticket, delay == 4000L)
                }
            }, delay)
        }
    }

    @Synchronized
    private fun retryCancellation(ctx: Context, id: String, ticket: String, last: Boolean) {
        // A new reminder may reuse the same task ID. An old delayed callback
        // must never cancel that newly delivered notification.
        if (cancelling[id] != ticket || !cancelPrefs(ctx).contains(id)) return
        try {
            NotificationManagerCompat.from(ctx).cancel(id, NOTIF_ID)
            if (last && !hasNotice(ctx, id)) {
                check(cancelPrefs(ctx).edit().remove(id).commit())
            }
        } finally {
            if (last) {
                cancelling.remove(id)
                PlannerRefresh.attempt("notification cancellation recovery alarm") { guardCancellationRecovery(ctx) }
            }
        }
    }

    @Synchronized
    fun retryPendingCancellations(ctx: Context) {
        for (id in cancelPrefs(ctx).all.keys) {
            // A process could die between recording intent and retiring the old
            // delivery index. Complete that retirement before retrying.
            val posted = postedPrefs(ctx)
            if (posted.contains(id)) check(posted.edit().remove(id).commit())
            NotificationManagerCompat.from(ctx).cancel(id, NOTIF_ID)
            startCancellation(ctx, id)
        }
        PlannerRefresh.attempt("notification cancellation recovery alarm") { guardCancellationRecovery(ctx) }
    }

    private fun supersedeCancellation(ctx: Context, id: String) {
        if (cancelPrefs(ctx).contains(id)) {
            check(cancelPrefs(ctx).edit().remove(id).commit())
            cancelling.remove(id)
            PlannerRefresh.attempt("notification cancellation recovery alarm") { guardCancellationRecovery(ctx) }
        }
    }

    @Synchronized
    fun dismissPosted(ctx: Context, id: String) {
        val posted = postedPrefs(ctx)
        val pending = cancelPrefs(ctx)
        val tracked = posted.contains(id) || pending.contains(id) || hasNotice(ctx, id)
        if (tracked) {
            check(pending.edit().putBoolean(id, true).commit())
            if (posted.contains(id)) check(posted.edit().remove(id).commit())
            startCancellation(ctx, id)
            PlannerRefresh.attempt("notification cancellation recovery alarm") { guardCancellationRecovery(ctx) }
        }
        // Request cancellation immediately too, not solely via delayed work.
        NotificationManagerCompat.from(ctx).cancel(id, NOTIF_ID)
    }

    @Synchronized
    fun dismissAllPosted(ctx: Context, privateOnly: Boolean = false) {
        for ((id, privateText) in postedPrefs(ctx).all) {
            if (!privateOnly || privateText != false) dismissPosted(ctx, id)
        }
        // Also handle notifications from versions predating the delivery index.
        val manager = ctx.getSystemService(NotificationManager::class.java)
        for (notice in manager.activeNotifications) {
            if (notice.id == NOTIF_ID && notice.tag != null &&
                (!privateOnly || notice.notification.extras.getCharSequence(android.app.Notification.EXTRA_TEXT)?.toString() != "Task reminder")) {
                dismissPosted(ctx, notice.tag)
            }
        }
    }

    @Synchronized
    fun cancel(ctx: Context, id: String) {
        check(prefs(ctx).edit().remove(id).commit())
        val alarm = pending(ctx, id, "")
        ctx.getSystemService(AlarmManager::class.java).cancel(alarm)
        alarm.cancel()
        dismissPosted(ctx, id)
        // Remove any notification posted by older builds.
        val manager = ctx.getSystemService(NotificationManager::class.java)
        if (manager.activeNotifications.any {
                it.tag == null && it.id == id.hashCode() && it.notification.channelId == CHANNEL_ID
            }) manager.cancel(id.hashCode())
    }

    /** Repair the native cache from SQLite after publishing the canonical
     * snapshot. An unchanged reminder is not re-armed (which could postpone it
     * indefinitely). Never recreate an already delivered past reminder. */
    @Synchronized
    fun reconcile(ctx: Context, records: List<Map<String, Any>>) {
        if (cancelPrefs(ctx).all.isNotEmpty()) retryPendingCancellations(ctx)
        val expected = records.associateBy { it["id"] as String }
        prefs(ctx).all.keys.filter { it !in expected }.forEach { cancel(ctx, it) }
        // Unlike activeNotifications, the delivery index includes notices that
        // have been requested but are still in Android's asynchronous enqueue.
        postedPrefs(ctx).all.keys.filter { it !in expected }.forEach { dismissPosted(ctx, it) }
        val manager = ctx.getSystemService(NotificationManager::class.java)
        for (notice in manager.activeNotifications) {
            if (notice.id == NOTIF_ID && notice.tag != null && notice.tag !in expected) {
                dismissPosted(ctx, notice.tag)
            }
        }
        val now = System.currentTimeMillis()
        for ((id, record) in expected) {
            val at = (record["at"] as Number).toLong()
            val title = record["title"] as String
            val saved = try {
                prefs(ctx).getString(id, null)?.let { JSONObject(it) }
            } catch (_: Exception) { null }
            if (saved != null && saved.optLong("at") == at && saved.optString("title") == title &&
                saved.optString("token").isNotEmpty()) {
                if (now - at > MAX_LATE_MS) cancel(ctx, id)
                else if (!saved.optBoolean("armed", false)) {
                    // Also repairs records from versions predating the marker.
                    arm(ctx, id, saved, maxOf(now, saved.optLong("triggerAt", at)))
                }
                continue
            }
            if (at > now) schedule(ctx, id, at, title)
            else if (saved != null && saved.optLong("at") == at) {
                // Privacy changes must redact a pending overdue reminder too.
                val token = saved.optString("token")
                if (token.isNotEmpty()) {
                    saved.put("title", title)
                    if (now - at > MAX_LATE_MS) cancel(ctx, id)
                    else if (!saved.optBoolean("armed", false)) {
                        arm(ctx, id, saved, maxOf(now, saved.optLong("triggerAt", at)))
                    } else persist(ctx, id, saved)
                } else if (!saved.has("token") && now - at <= MAX_LATE_MS) {
                    // Pre-token builds persisted pending alarms as {at,title}.
                    // Only a matching outstanding record and canonical task
                    // permit migration; absence still means already consumed.
                    saved.put("token", UUID.randomUUID().toString()).put("title", title)
                    arm(ctx, id, saved, now + RETRY_MS)
                } else cancel(ctx, id)
            } else if (prefs(ctx).contains(id)) cancel(ctx, id)
        }
    }

    /** Restore alarms after reboot, app update or changes to system time. */
    @Synchronized
    fun rescheduleAll(ctx: Context) {
        if (cancelPrefs(ctx).all.isNotEmpty()) retryPendingCancellations(ctx)
        val now = System.currentTimeMillis()
        for ((id, raw) in prefs(ctx).all) {
            try {
                val o = JSONObject(raw as String)
                val at = o.getLong("at")
                if (at > now) {
                    o.put("token", UUID.randomUUID().toString())
                    arm(ctx, id, o, at)
                } else if (now - at <= MAX_LATE_MS) fire(ctx, id, o.optString("token"))
                else cancel(ctx, id)
            } catch (e: Exception) {
                // A bad entry must not prevent other reminders from restoring.
                android.util.Log.w("Planner", "Reminder restore failed: " + e.javaClass.simpleName)
            }
        }
    }

    private fun activeTask(state: JSONObject, id: String): JSONObject? {
        val tasks = state.optJSONArray("tasks") ?: return null
        for (i in 0 until tasks.length()) {
            val t = tasks.optJSONObject(i) ?: continue
            if (t.optString("id") == id && !t.optBoolean("isDone", false)) return t
        }
        return null
    }

    @SuppressLint("MissingPermission")
    @Synchronized
    fun fire(ctx: Context, id: String, token: String) {
        val saved = try {
            prefs(ctx).getString(id, null)?.let { JSONObject(it) }
        } catch (_: Exception) { null } ?: return
        // Ignore cancelled, superseded, early or legacy broadcasts. In particular,
        // an old alarm must never consume a newer reminder for the same task.
        if (token.isEmpty() || saved.optString("token") != token) return
        val scheduledAt = saved.optLong("at", Long.MAX_VALUE)
        if (scheduledAt == Long.MAX_VALUE) return
        if (scheduledAt > System.currentTimeMillis()) {
            // Wall-clock rollback between alarm delivery and receiver execution.
            arm(ctx, id, saved, scheduledAt)
            return
        }
        // Fail closed if the shared state is missing or unreadable. Keep the
        // outstanding reminder briefly for recovery rather than silently lose it.
        val now = System.currentTimeMillis()
        val at = saved.optLong("at")
        if (now - at > MAX_LATE_MS) {
            cancel(ctx, id)
            return
        }
        // The one-shot alarm has been delivered; a crash before consuming or
        // re-arming it must leave an outstanding record that reconcile repairs.
        saved.put("armed", false).put("triggerAt", now)
        persist(ctx, id, saved)
        val state = PlannerStorage.load(ctx)
        if (state == null) {
            arm(ctx, id, saved, now + RETRY_MS)
            return
        }
        val task = activeTask(state, id)
        // New canonical snapshots carry an explicit hasReminder flag.
        // An old alarm can survive an interrupted cancellation/reconciliation.
        // Legacy snapshots without the flag retain their previous behavior.
        if (task == null || (task.has("hasReminder") && !task.optBoolean("hasReminder"))) {
            cancel(ctx, id)
            return
        }
        val manager = ctx.getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(CHANNEL_ID, "Task reminders", NotificationManager.IMPORTANCE_DEFAULT)
        manager.createNotificationChannel(channel)
        if (!NotificationManagerCompat.from(ctx).areNotificationsEnabled() ||
            manager.getNotificationChannel(CHANNEL_ID)?.importance == NotificationManager.IMPORTANCE_NONE
        ) {
            // Retain a due reminder if the app OR its reminder channel is blocked.
            arm(ctx, id, saved, now + RETRY_MS)
            return
        }
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
            PendingIntent.getActivity(ctx, 2, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
        val shownTitle = if (state.optBoolean("hideTaskTitles")) "Task reminder"
            else PlannerStorage.externalText(task.optString("title", "Task reminder"))
        val n = NotificationCompat.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_planner)
            .setContentTitle("Reminder")
            .setContentText(shownTitle)
            .setStyle(NotificationCompat.BigTextStyle().bigText(shownTitle))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .apply { open?.let { setContentIntent(it) } }
            .build()
        // Task IDs can have identical hashCodes. The tag prevents collisions.
        // Notify before consuming: a crash between these two operations can
        // replace the same tagged notification, rather than silently lose it.
        // Record before enqueuing, not after consuming the alarm. A cancelled
        // or privacy-redacted task can now remove even an in-flight notice.
        // No reminder text, date or other content is stored in this index.
        supersedeCancellation(ctx, id)
        check(postedPrefs(ctx).edit().putBoolean(id, shownTitle != "Task reminder").commit())
        NotificationManagerCompat.from(ctx).notify(id, NOTIF_ID, n)
        check(prefs(ctx).edit().remove(id).commit())
    }
}
