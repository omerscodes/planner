package com.planner.app

import android.Manifest
import android.app.NotificationManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Only explicit in-app Allow notifications actions may request Android's
    // runtime notification permission. Complete the channel call after the
    // system dialog returns so the UI can re-read the actual permission state.
    private var notificationRequest: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "com.planner.app/journal").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(PlannerStorage.readJournal(applicationContext))
                    "readSnapshot" -> result.success(PlannerStorage.readSnapshot(applicationContext))
                    "preparePrivacy" -> {
                        val ctx = applicationContext
                        PlannerStorage.guardPrivacy(ctx)
                        // Remove the previously posted card first, so an interrupted
                        // refresh cannot leave its private contents in the shade.
                        ctx.getSystemService(NotificationManager::class.java).cancel(LockScreenCard.NOTIF_ID)
                        ReminderScheduler.dismissAllPosted(ctx, privateOnly = true)
                        val state = PlannerStorage.load(ctx)
                        PlannerWidgetProvider.refreshAll(ctx, state)
                        LockScreenCard.refresh(ctx, state)
                        result.success(true)
                    }
                    "publish" -> {
                        val ctx = applicationContext
                        val json = call.argument<String>("json")
                            ?: throw IllegalArgumentException("Missing snapshot")
                        val state = org.json.JSONObject(json)
                        PlannerStorage.publish(ctx, json)
                        // Privacy can change after a one-shot reminder was posted.
                        // Reconciliation only knows pending reminders, so explicitly
                        // remove already-posted reminders containing old titles.
                        if (state.optBoolean("hideTaskTitles")) ReminderScheduler.dismissAllPosted(ctx, privateOnly = true)
                        LockScreenCard.syncEnabled(ctx, state.optBoolean("lockScreenEnabled"))
                        PlannerRefresh.run(ctx)
                        result.success(true)
                    }
                    "ack" -> {
                        val ids = call.argument<List<String>>("ids") ?: emptyList()
                        PlannerStorage.acknowledge(applicationContext, ids)
                        PlannerRefresh.run(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("journal", e.javaClass.simpleName, null)
            }
        }

        MethodChannel(messenger, "com.planner.app/lockscreen").setMethodCallHandler { call, result ->
            try {
            when (call.method) {
                "start" -> {
                    LockScreenCard.enable(applicationContext)
                    result.success(true)
                }
                "refresh" -> {
                    LockScreenCard.refresh(applicationContext)
                    result.success(true)
                }
                "diagnostics" -> {
                    val ctx = applicationContext
                    val manager = ctx.getSystemService(NotificationManager::class.java)
                    fun channel(id: String): String {
                        val ch = manager.getNotificationChannel(id) ?: return "not created"
                        return if (ch.importance == NotificationManager.IMPORTANCE_NONE) "blocked" else "enabled"
                    }
                    val count = try {
                        JSONArray(PlannerStorage.readJournal(ctx)).length().toString()
                    } catch (_: Exception) { "unreadable" }
                    result.success(mapOf(
                        "Android" to "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
                        "Notifications" to if (NotificationManagerCompat.from(ctx).areNotificationsEnabled()) "allowed" else "blocked",
                        "Notification permission" to when {
                            Build.VERSION.SDK_INT < 33 -> "not required"
                            ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) ==
                                PackageManager.PERMISSION_GRANTED -> "granted"
                            else -> "not granted"
                        },
                        "Lock card channel" to channel(LockScreenCard.CHANNEL_ID),
                        "Reminder channel" to channel(ReminderScheduler.CHANNEL_ID),
                        "Lock card posted" to if (manager.activeNotifications.any { it.id == LockScreenCard.NOTIF_ID && it.tag == null }) "yes" else "no",
                        "Widget instances" to AppWidgetManager.getInstance(ctx)
                            .getAppWidgetIds(ComponentName(ctx, PlannerWidgetProvider::class.java)).size.toString(),
                        "Native actions pending" to count,
                        "Native reminder records" to ReminderScheduler.count(ctx).toString(),
                    ))
                }
                "pinWidget" -> {
                    val manager = AppWidgetManager.getInstance(this)
                    val requested = manager.isRequestPinAppWidgetSupported &&
                        manager.requestPinAppWidget(ComponentName(this, PlannerWidgetProvider::class.java), null, null)
                    result.success(requested)
                }
                "requestNotifications" -> {
                    requestNotificationPermission(result)
                }
                "notificationSettings" -> {
                    // Some manufacturer builds do not provide this exact
                    // settings activity. App details is the standard fallback.
                    try {
                        startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                    } catch (_: android.content.ActivityNotFoundException) {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                            .setData(android.net.Uri.parse("package:$packageName")))
                    }
                    result.success(true)
                }
                "stop" -> {
                    LockScreenCard.disable(applicationContext)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
            } catch (e: Exception) {
                result.error("lockscreen", e.javaClass.simpleName, null)
            }
        }

        MethodChannel(messenger, "com.planner.app/reminders").setMethodCallHandler { call, result ->
            try {
            when (call.method) {
                "reconcile" -> {
                    val records = call.argument<List<Map<String, Any>>>("records")
                        ?: throw IllegalArgumentException("Missing reminders")
                    ReminderScheduler.reconcile(applicationContext, records)
                    result.success(true)
                }
                "restore" -> {
                    ReminderScheduler.rescheduleAll(applicationContext)
                    result.success(true)
                }
                "schedule" -> {
                    val id = call.argument<String>("id")
                    val at = call.argument<Number>("at")?.toLong()
                    val title = call.argument<String>("title") ?: "Task"
                    if (id == null || at == null) {
                        result.error("bad_args", "id and at are required", null)
                    } else {
                        // Permission prompts belong to explicit user setup, never background reconciliation.
                        ReminderScheduler.schedule(applicationContext, id, at, title)
                        result.success(true)
                    }
                }
                "cancel" -> {
                    call.argument<String>("id")?.let { ReminderScheduler.cancel(applicationContext, it) }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
            } catch (e: Exception) {
                result.error("reminders", e.javaClass.simpleName, null)
            }
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (notificationRequest != null) {
            result.success(false)
            return
        }
        notificationRequest = result
        try {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001,
            )
        } catch (_: Exception) {
            notificationRequest = null
            result.success(false)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 1001) {
            PlannerRefresh.attempt("notification permission refresh") {
                LockScreenCard.refresh(applicationContext)
            }
            val pending = notificationRequest
            notificationRequest = null
            pending?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        }
    }

    override fun onDestroy() {
        // Rotation/activity destruction must not leave a pending Dart future.
        val pending = notificationRequest
        notificationRequest = null
        pending?.success(false)
        super.onDestroy()
    }
}
