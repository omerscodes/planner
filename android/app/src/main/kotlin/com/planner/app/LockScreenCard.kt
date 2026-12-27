package com.planner.app

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.text.SpannableString
import android.text.Spanned
import android.text.style.StrikethroughSpan
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject

/** Persistent, lock-screen-visible task card (ongoing notification, VISIBILITY_PUBLIC, IMPORTANCE_LOW). */
object LockScreenCard {
    const val PAGE_SIZE = 3
    // Android restricts expanded custom notifications to a compact height.
    // Use fewer rows at larger text scales rather than clipping controls.
    fun pageSize(ctx: Context): Int =
        if (ctx.resources.configuration.fontScale > 1.3f) 2 else PAGE_SIZE
    const val CHANNEL_ID = "planner_lock_card"
    const val NOTIF_ID = 4201
    private const val PREFS = "planner_lock"
    private const val KEY_ENABLED = "enabled"

    private val ROW = intArrayOf(R.id.lrow0, R.id.lrow1, R.id.lrow2, R.id.lrow3, R.id.lrow4)
    private val CHK = intArrayOf(R.id.lchk0, R.id.lchk1, R.id.lchk2, R.id.lchk3, R.id.lchk4)
    private val TXT = intArrayOf(R.id.ltxt0, R.id.ltxt1, R.id.ltxt2, R.id.ltxt3, R.id.ltxt4)
    private val PILL = intArrayOf(R.id.lpill0, R.id.lpill1, R.id.lpill2, R.id.lpill3, R.id.lpill4)
    private val ICO = intArrayOf(R.id.lico0, R.id.lico1, R.id.lico2, R.id.lico3, R.id.lico4)
    private val DIV = intArrayOf(R.id.ldiv0, R.id.ldiv1, R.id.ldiv2, R.id.ldiv3, R.id.ldiv4)
    private val HDR = intArrayOf(R.id.lhdr0, R.id.lhdr1, R.id.lhdr2, R.id.lhdr3, R.id.lhdr4)

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    fun isEnabled(ctx: Context) = prefs(ctx).getBoolean(KEY_ENABLED, false)

    fun enable(ctx: Context) {
        check(prefs(ctx).edit().putBoolean(KEY_ENABLED, true).commit())
        show(ctx)
        PlannerStorage.scheduleResetRefresh(ctx)
    }

    fun disable(ctx: Context) {
        check(prefs(ctx).edit().putBoolean(KEY_ENABLED, false).commit())
        NotificationManagerCompat.from(ctx).cancel(NOTIF_ID)
        PlannerStorage.scheduleResetRefresh(ctx)
    }

    fun refresh(ctx: Context, state: JSONObject? = PlannerStorage.load(ctx)) {
        if (isEnabled(ctx)) show(ctx, state)
    }

    /** SQLite's committed setting wins after interrupted enable/disable. */
    fun syncEnabled(ctx: Context, enabled: Boolean) {
        if (enabled != isEnabled(ctx)) {
            check(prefs(ctx).edit().putBoolean(KEY_ENABLED, enabled).commit())
        }
        if (!enabled) NotificationManagerCompat.from(ctx).cancel(NOTIF_ID)
    }

    private fun ensureChannel(ctx: Context) {
        val ch = NotificationChannel(CHANNEL_ID, "Planner lock screen card", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shows your tasks on the lock screen"
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setShowBadge(false)
        }
        ctx.getSystemService(NotificationManager::class.java).createNotificationChannel(ch)
    }

    private fun broadcast(ctx: Context, action: String, path: String, configure: Intent.() -> Unit = {}): PendingIntent {
        val i = Intent(ctx, PlannerActionReceiver::class.java).apply {
            this.action = action
            data = Uri.parse("planner://lock/$path")
            configure()
        }
        return PendingIntent.getBroadcast(ctx, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun openApp(ctx: Context): PendingIntent? =
        ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
            PendingIntent.getActivity(ctx, 1, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

    /** Used by the posted notification and the emulator's real RemoteViews inflation. */
    fun buildExpandedViews(ctx: Context, state: JSONObject?,
                           rows: List<WidgetRow> = state?.let { PlannerStorage.rows(it) } ?: emptyList()): RemoteViews {
        val empty = state?.optJSONArray("tasks")?.length() == 0
        val pages = PlannerStorage.pages(if (empty) emptyList() else rows, pageSize(ctx))
        val count = pages.size
        val page = (state?.optInt("currentPage", 0) ?: 0).coerceIn(0, count - 1)
        val slice = pages[page]
        val big = RemoteViews(ctx.packageName, R.layout.lock_planner)

        for (i in ROW.indices) {
            val row = slice.getOrNull(i)
            if (row == null) {
                big.setOnClickPendingIntent(ROW[i], null)
                big.setViewVisibility(ROW[i], View.GONE)
                continue
            }
            big.setViewVisibility(ROW[i], View.VISIBLE)
            if (row.isHeader) {
                big.setOnClickPendingIntent(ROW[i], null)
                big.setViewVisibility(CHK[i], View.GONE)
                big.setViewVisibility(TXT[i], View.GONE)
                big.setViewVisibility(PILL[i], View.VISIBLE)
                big.setViewVisibility(DIV[i], View.GONE)
                big.setTextViewText(HDR[i], row.title)
                big.setImageViewResource(
                    ICO[i],
                    when (row.categoryId) {
                        "important" -> R.drawable.ic_star
                        "daily" -> R.drawable.ic_sun
                        else -> R.drawable.ic_list
                    },
                )
            } else {
                big.setViewVisibility(PILL[i], View.GONE)
                big.setViewVisibility(DIV[i], View.VISIBLE)
                big.setViewVisibility(CHK[i], View.VISIBLE)
                big.setViewVisibility(TXT[i], View.VISIBLE)
                val text = SpannableString(row.title)
                if (row.done) {
                    text.setSpan(StrikethroughSpan(), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
                big.setTextViewText(TXT[i], text)
                big.setImageViewResource(CHK[i], if (row.done) R.drawable.ic_lock_check_on else R.drawable.ic_lock_check_off)
                val id = row.taskId.orEmpty()
                val pending = broadcast(ctx, PlannerActionReceiver.ACTION_TOGGLE, "toggle/$id") {
                    putExtra(PlannerActionReceiver.EXTRA_TASK_ID, id)
                }
                big.setOnClickPendingIntent(ROW[i], pending)
                big.setOnClickPendingIntent(CHK[i], pending)
                big.setOnClickPendingIntent(TXT[i], pending)
                big.setContentDescription(CHK[i],
                    "${if (row.done) "Mark incomplete" else "Mark complete"}: ${row.title}, row ${i + 1}")
            }
        }

        if (state == null || empty) {
            big.setViewVisibility(ROW[0], View.VISIBLE)
            big.setViewVisibility(CHK[0], View.GONE)
            big.setViewVisibility(PILL[0], View.GONE)
            big.setViewVisibility(DIV[0], View.GONE)
            big.setViewVisibility(TXT[0], View.VISIBLE)
            big.setTextViewText(TXT[0], if (empty) "No tasks yet. Open Planner to add one." else "Open Planner to get started")
        }

        big.setTextViewText(R.id.ltitle, PlannerStorage.title(state))
        big.setTextViewText(R.id.lpage, "${page + 1}/$count")
        big.setContentDescription(R.id.lpage, "Page ${page + 1} of $count")
        big.setContentDescription(R.id.lnext, "Next page, page ${page + 1} of $count")
        big.setContentDescription(R.id.lmanage, if (empty) "No tasks yet. Open Planner to add one." else "Manage tasks in Planner")
        big.setOnClickPendingIntent(R.id.lnext, broadcast(ctx, PlannerActionReceiver.ACTION_LOCK_NEXT, "next"))
        openApp(ctx)?.let {
            big.setOnClickPendingIntent(R.id.lmanage, it)
        }

        return big
    }

    @SuppressLint("MissingPermission")
    fun show(ctx: Context, state: JSONObject? = PlannerStorage.load(ctx)) {
        if (!isEnabled(ctx)) return
        ensureChannel(ctx)
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return

        val rows = state?.let { PlannerStorage.rows(it) } ?: emptyList()
        // The summary is for all tasks, even when a list is collapsed.
        val tasks = state?.optJSONArray("tasks")
        val total = tasks?.length() ?: 0
        val doneCount = (0 until total).count { tasks!!.getJSONObject(it).optBoolean("isDone") }
        val big = buildExpandedViews(ctx, state, rows)

        val collapsed = RemoteViews(ctx.packageName, R.layout.lock_planner_collapsed)
        collapsed.setTextViewText(R.id.lctitle, PlannerStorage.title(state))
        collapsed.setTextViewText(R.id.lsummary, "$doneCount of $total done")

        val notification = NotificationCompat.Builder(ctx, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_planner)
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(collapsed)
            .setCustomBigContentView(big)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .apply { openApp(ctx)?.let { setContentIntent(it) } }
            .build()

        NotificationManagerCompat.from(ctx).notify(NOTIF_ID, notification)
    }
}
