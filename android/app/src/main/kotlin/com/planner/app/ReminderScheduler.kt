package com.planner.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.util.UUID

/** One-shot, best-effort reminders; no exact-alarm permission required. */
object ReminderScheduler {
    const val ACTION = "com.planner.app.action.REMINDER"
    const val EXTRA_ID = "task_id"
    const val EXTRA_TOKEN = "token"
    const val CHANNEL_ID = "planner_reminders_channel"
    private const val PREFS = "planner_reminders"
    private const val NOTIF_ID = 4202
    private const val MAX_LATE_MS = 24L * 60 * 60 * 1000
    private const val RETRY_MS = 15L * 60 * 1000

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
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

    @Synchronized
    fun schedule(ctx: Context, id: String, atMillis: Long, title: String) {
        val token = UUID.randomUUID().toString()
        val saved = JSONObject().put("at", atMillis).put("title", title).put("token", token)
        check(prefs(ctx).edit().putString(id, saved.toString()).commit())
        setAlarm(ctx, id, atMillis, token)
    }

    fun dismissPosted(ctx: Context, id: String) {
        NotificationManagerCompat.from(ctx).cancel(id, NOTIF_ID)
    }

    @Synchronized
    fun cancel(ctx: Context, id: String) {
        check(prefs(ctx).edit().remove(id).commit())
        val alarm = pending(ctx, id, "")
        ctx.getSystemService(AlarmManager::class.java).cancel(alarm)
        alarm.cancel()
        dismissPosted(ctx, id)
        // Remove any notification posted by older builds.
        NotificationManagerCompat.from(ctx).cancel(id.hashCode())
    }

    /** Repair the native cache from SQLite after publishing the canonical
     * snapshot. An unchanged reminder is not re-armed (which could postpone it
     * indefinitely). Never recreate an already delivered past reminder. */
    @Synchronized
    fun reconcile(ctx: Context, records: List<Map<String, Any>>) {
        val expected = records.associateBy { it["id"] as String }
        prefs(ctx).all.keys.filter { it !in expected }.forEach { cancel(ctx, it) }
        val now = System.currentTimeMillis()
        for ((id, record) in expected) {
            val at = (record["at"] as Number).toLong()
            val title = record["title"] as String
            val saved = try {
                prefs(ctx).getString(id, null)?.let { JSONObject(it) }
            } catch (_: Exception) { null }
            if (saved != null && saved.optLong("at") == at && saved.optString("title") == title &&
                saved.optString("token").isNotEmpty()) continue
            if (at > now) schedule(ctx, id, at, title)
            else if (saved != null && saved.optLong("at") == at) {
                // Privacy changes must redact a pending overdue reminder too.
                val token = saved.optString("token")
                if (token.isNotEmpty()) {
                    saved.put("title", title)
                    check(prefs(ctx).edit().putString(id, saved.toString()).commit())
                } else cancel(ctx, id)
            } else if (prefs(ctx).contains(id)) cancel(ctx, id)
        }
    }

    /** Restore alarms after reboot, app update or changes to system time. */
    @Synchronized
    fun rescheduleAll(ctx: Context) {
        val now = System.currentTimeMillis()
        for ((id, raw) in prefs(ctx).all) {
            try {
                val o = JSONObject(raw as String)
                val at = o.getLong("at")
                if (at > now) schedule(ctx, id, at, o.getString("title"))
                else if (now - at <= MAX_LATE_MS) fire(ctx, id, o.optString("token"))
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
        val raw = prefs(ctx).getString(id, null) ?: return
        val saved = try { JSONObject(raw) } catch (_: Exception) { return }
        // Ignore cancelled, superseded, early or legacy broadcasts. In particular,
        // an old alarm must never consume a newer reminder for the same task.
        if (token.isEmpty() || saved.optString("token") != token) return
        if (saved.optLong("at", Long.MAX_VALUE) > System.currentTimeMillis()) return
        // Fail closed if the shared state is missing or unreadable. Keep the
        // outstanding reminder briefly for recovery rather than silently lose it.
        val now = System.currentTimeMillis()
        val at = saved.optLong("at")
        if (now - at > MAX_LATE_MS) {
            cancel(ctx, id)
            return
        }
        val state = PlannerStorage.load(ctx)
        if (state == null) {
            setAlarm(ctx, id, now + RETRY_MS, token)
            return
        }
        val task = activeTask(state, id)
        if (task == null) {
            cancel(ctx, id)
            return
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            // No alerts while permission is denied. Retain the due record for
            // a bounded retry if the user subsequently enables notifications.
            setAlarm(ctx, id, now + RETRY_MS, token)
            return
        }
        val channel = NotificationChannel(CHANNEL_ID, "Task reminders", NotificationManager.IMPORTANCE_DEFAULT)
        ctx.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
            PendingIntent.getActivity(ctx, 2, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
        val shownTitle = if (state.optBoolean("hideTaskTitles")) "Task reminder"
            else saved.optString("title", task.optString("title", "Task reminder"))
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
        NotificationManagerCompat.from(ctx).notify(id, NOTIF_ID, n)
        check(prefs(ctx).edit().remove(id).commit())
    }
}
