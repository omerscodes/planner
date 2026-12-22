package com.planner.app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "com.planner.app/journal").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(PlannerStorage.readJournal(applicationContext))
                    "ack" -> {
                        val ids = call.argument<List<String>>("ids") ?: emptyList()
                        PlannerStorage.acknowledge(applicationContext, ids)
                        PlannerWidgetProvider.refreshAll(applicationContext)
                        LockScreenCard.refresh(applicationContext)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("journal", e.javaClass.simpleName, null)
            }
        }

        MethodChannel(messenger, "com.planner.app/lockscreen").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    requestNotificationPermission()
                    LockScreenCard.enable(applicationContext)
                    result.success(true)
                }
                "refresh" -> {
                    LockScreenCard.refresh(applicationContext)
                    result.success(true)
                }
                "stop" -> {
                    LockScreenCard.disable(applicationContext)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "com.planner.app/reminders").setMethodCallHandler { call, result ->
            when (call.method) {
                "schedule" -> {
                    val id = call.argument<String>("id")
                    val at = call.argument<Number>("at")?.toLong()
                    val title = call.argument<String>("title") ?: "Task"
                    if (id == null || at == null) {
                        result.error("bad_args", "id and at are required", null)
                    } else {
                        requestNotificationPermission()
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
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001,
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 1001) LockScreenCard.refresh(applicationContext)
    }
}
