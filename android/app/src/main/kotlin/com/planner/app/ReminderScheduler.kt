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

/** One-shot task reminders via AlarmManager (no exact-alarm permission needed). */
object ReminderScheduler {
    const val ACTION = "com.planner.app.action.REMINDER"
    const val EXTRA_ID = "task_id"
    const val EXTRA_TITLE = "title"
    private const val PREFS = "planner_reminders"
    private const val CHANNEL_ID = "planner_reminders_channel"

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun pending(ctx: Context, id: String, title: String): PendingIntent {
        val i = Intent(ctx, ReminderReceiver::class.java).apply {
            action = ACTION
            data = Uri.parse("planner://reminder/$id")
            putExtra(EXTRA_ID, id)
            putExtra(EXTRA_TITLE, title)
        }
        return PendingIntent.getBroadcast(
            ctx, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun setAlarm(ctx: Context, id: String, atMillis: Long, title: String) {
        val am = ctx.getSystemService(AlarmManager::class.java)
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pending(ctx, id, title))
    }

    fun schedule(ctx: Context, id: String, atMillis: Long, title: String) {
        val saved = JSONObject().put("at", atMillis).put("title", title).toString()
        prefs(ctx).edit().putString(id, saved).apply()
        setAlarm(ctx, id, atMillis, title)
    }

    fun cancel(ctx: Context, id: String) {
        prefs(ctx).edit().remove(id).apply()
        ctx.getSystemService(AlarmManager::class.java).cancel(pending(ctx, id, ""))
        NotificationManagerCompat.from(ctx).cancel(id.hashCode())
    }

    /** Alarms are cleared on reboot; call from the boot receiver. */
    fun rescheduleAll(ctx: Context) {
        val now = System.currentTimeMillis()
        for ((id, raw) in prefs(ctx).all) {
            try {
                val o = JSONObject(raw as String)
                val at = o.getLong("at")
                if (at > now) setAlarm(ctx, id, at, o.getString("title"))
                else prefs(ctx).edit().remove(id).apply()
            } catch (e: Exception) {
                prefs(ctx).edit().remove(id).apply()
            }
        }
    }

    private fun alreadyDone(ctx: Context, id: String): Boolean {
        val tasks = PlannerStorage.load(ctx)?.optJSONArray("tasks") ?: return false
        for (i in 0 until tasks.length()) {
            val t = tasks.getJSONObject(i)
            if (t.optString("id") == id) return t.optBoolean("isDone", false)
        }
        return true // deleted task: do not deliver a stale reminder
    }

    @SuppressLint("MissingPermission")
    fun fire(ctx: Context, id: String, title: String) {
        prefs(ctx).edit().remove(id).apply()
        if (alreadyDone(ctx, id)) return // finished from a widget in the meantime
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val channel = NotificationChannel(CHANNEL_ID, "Task reminders", NotificationManager.IMPORTANCE_DEFAULT)
        ctx.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
            PendingIntent.getActivity(ctx, 2, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
        val shownTitle = if (PlannerStorage.load(ctx)?.optBoolean("hideTaskTitles") == true) "Task reminder" else title
        val n = NotificationCompat.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_planner)
            .setContentTitle("Reminder")
            .setContentText(shownTitle)
            .setStyle(NotificationCompat.BigTextStyle().bigText(shownTitle))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .apply { open?.let { setContentIntent(it) } }
            .build()
        NotificationManagerCompat.from(ctx).notify(id.hashCode(), n)
    }
}
