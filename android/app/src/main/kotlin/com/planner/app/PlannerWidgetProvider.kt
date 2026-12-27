package com.planner.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.StrikethroughSpan
import android.view.View
import android.widget.RemoteViews

class PlannerWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val state = PlannerStorage.load(context)
        ids.forEach { id -> PlannerRefresh.attempt("widget update") { render(context, manager, id, state) } }
        PlannerRefresh.attempt("reset alarm") { PlannerStorage.scheduleResetRefresh(context, state) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, widgetId: Int, newOptions: Bundle,
    ) {
        PlannerRefresh.attempt("widget resize") { render(context, manager, widgetId) }
    }

    override fun onDisabled(context: Context) {
        PlannerRefresh.attempt("reset alarm") { PlannerStorage.scheduleResetRefresh(context) }
    }

    companion object {
        private val ROW = intArrayOf(R.id.row0, R.id.row1, R.id.row2, R.id.row3, R.id.row4, R.id.row5, R.id.row6)
        private val CHK = intArrayOf(R.id.chk0, R.id.chk1, R.id.chk2, R.id.chk3, R.id.chk4, R.id.chk5, R.id.chk6)
        private val TXT = intArrayOf(R.id.txt0, R.id.txt1, R.id.txt2, R.id.txt3, R.id.txt4, R.id.txt5, R.id.txt6)
        private val HDR = intArrayOf(R.id.hdr0, R.id.hdr1, R.id.hdr2, R.id.hdr3, R.id.hdr4, R.id.hdr5, R.id.hdr6)

        fun refreshAll(context: Context, state: org.json.JSONObject? = PlannerStorage.load(context)) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, PlannerWidgetProvider::class.java))
            ids.forEach { id -> PlannerRefresh.attempt("widget update") { render(context, mgr, id, state) } }
        }

        private fun actionIntent(
            ctx: Context, action: String, path: String, configure: Intent.() -> Unit,
        ): PendingIntent {
            val i = Intent(ctx, PlannerActionReceiver::class.java).apply {
                this.action = action
                data = Uri.parse("planner://$path") // makes each PendingIntent distinct
                configure()
            }
            return PendingIntent.getBroadcast(
                ctx, 0, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        /** 48dp controls; reserve additional vertical room at enlarged text scales. */
        fun rowsForHeight(heightDp: Int, fontScale: Float = 1f): Int {
            val header = if (fontScale > 1.3f) 96 else 76
            val row = if (fontScale > 1.3f) 56 else 48
            return ((heightDp - header) / row).coerceIn(2, PlannerStorage.PAGE_SIZE)
        }

        private fun render(ctx: Context, mgr: AppWidgetManager, widgetId: Int,
                           state: org.json.JSONObject? = PlannerStorage.load(ctx)) {
            val height = mgr.getAppWidgetOptions(widgetId)
                .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 250)
            mgr.updateAppWidget(widgetId, buildViews(ctx, rowsForHeight(height, ctx.resources.configuration.fontScale), state))
        }

        /** Shared rendering path for the widget host and device tests. */
        fun buildViews(ctx: Context, size: Int = PlannerStorage.PAGE_SIZE,
                       state: org.json.JSONObject? = PlannerStorage.load(ctx)): RemoteViews {
            val v = RemoteViews(ctx.packageName, R.layout.widget_planner)
            val empty = state?.optJSONArray("tasks")?.length() == 0
            val rows = if (empty) emptyList() else state?.let { PlannerStorage.rows(it) } ?: emptyList()
            val pages = PlannerStorage.pages(rows, size)
            val count = pages.size
            val page = (state?.optInt("currentPage", 0) ?: 0).coerceIn(0, count - 1)
            val slice = pages[page]

            val secondary = ctx.getColor(R.color.planner_text_secondary)

            for (i in 0 until PlannerStorage.PAGE_SIZE) {
                val row = slice.getOrNull(i)
                if (row == null) {
                    v.setOnClickPendingIntent(ROW[i], null)
                    v.setViewVisibility(ROW[i], View.GONE)
                    continue
                }
                v.setViewVisibility(ROW[i], View.VISIBLE)
                if (row.isHeader) {
                    v.setOnClickPendingIntent(ROW[i], null)
                    v.setViewVisibility(CHK[i], View.GONE)
                    v.setViewVisibility(TXT[i], View.GONE)
                    v.setViewVisibility(HDR[i], View.VISIBLE)
                    v.setTextViewText(HDR[i], row.title)
                } else {
                    v.setViewVisibility(CHK[i], View.VISIBLE)
                    v.setViewVisibility(TXT[i], View.VISIBLE)
                    v.setViewVisibility(HDR[i], View.GONE)
                    val text = SpannableString(row.title)
                    if (row.done) {
                        text.setSpan(StrikethroughSpan(), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                        text.setSpan(ForegroundColorSpan(secondary), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    }
                    v.setTextViewText(TXT[i], text)
                    v.setImageViewResource(CHK[i], if (row.done) R.drawable.ic_check_on else R.drawable.ic_check_off)
                    val id = row.taskId.orEmpty()
                    val pending = actionIntent(ctx, PlannerActionReceiver.ACTION_TOGGLE, "toggle/$id") {
                        putExtra(PlannerActionReceiver.EXTRA_TASK_ID, id)
                    }
                    v.setOnClickPendingIntent(ROW[i], pending)
                    v.setOnClickPendingIntent(CHK[i], pending)
                    v.setOnClickPendingIntent(TXT[i], pending)
                    // The row and text also respond to touch, but only this control is
                    // exposed to screen readers to avoid duplicate task actions.
                    v.setContentDescription(CHK[i],
                        "${if (row.done) "Mark incomplete" else "Mark complete"}: ${row.title}, row ${i + 1}")
                }
            }

            if (state == null || empty) {
                v.setViewVisibility(ROW[0], View.VISIBLE)
                v.setViewVisibility(CHK[0], View.GONE)
                v.setViewVisibility(TXT[0], View.GONE)
                v.setViewVisibility(HDR[0], View.VISIBLE)
                v.setTextViewText(HDR[0], if (empty) "No tasks yet. Open Planner to add one." else "Open Planner to get started")
            }

            v.setTextViewText(R.id.title, PlannerStorage.title(state))
            v.setTextViewText(R.id.page_label, "${page + 1}/$count")
            v.setContentDescription(R.id.page_label, "Page ${page + 1} of $count")
            v.setContentDescription(R.id.title, if (empty) "No tasks yet. Open Planner to add one." else "Open ${PlannerStorage.title(state)}")
            v.setContentDescription(R.id.btn_up, if (page > 0) "Previous page" else "Previous page, first page")
            v.setContentDescription(R.id.btn_down, if (page < count - 1) "Next page" else "Next page, last page")
            // Retain contrast even at the boundary; use disabled state, not faded glyphs.
            v.setBoolean(R.id.btn_up, "setEnabled", page > 0)
            v.setBoolean(R.id.btn_down, "setEnabled", page < count - 1)
            v.setOnClickPendingIntent(
                R.id.btn_up,
                actionIntent(ctx, PlannerActionReceiver.ACTION_PAGE, "page/$size/up") {
                    putExtra(PlannerActionReceiver.EXTRA_DELTA, -1)
                    putExtra(PlannerActionReceiver.EXTRA_PAGE_SIZE, size)
                },
            )
            v.setOnClickPendingIntent(
                R.id.btn_down,
                actionIntent(ctx, PlannerActionReceiver.ACTION_PAGE, "page/$size/down") {
                    putExtra(PlannerActionReceiver.EXTRA_DELTA, 1)
                    putExtra(PlannerActionReceiver.EXTRA_PAGE_SIZE, size)
                },
            )

            ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let { launch ->
                v.setOnClickPendingIntent(
                    R.id.title,
                    PendingIntent.getActivity(ctx, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
                )
            }

            return v
        }
    }
}
