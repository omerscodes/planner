package com.planner.app

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.rules.TestRule
import org.junit.rules.RuleChain

/** Real framework tests on isolated CI-emulator data, NEVER on a personal device. */
@RunWith(AndroidJUnit4::class)
class PlannerAndroidTest {
    @get:Rule val permission: TestRule = if (Build.VERSION.SDK_INT >= 33)
        GrantPermissionRule.grant(Manifest.permission.POST_NOTIFICATIONS)
    else RuleChain.emptyRuleChain()
    private val ctx get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val snapshot get() = ctx.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
    private val journal get() = ctx.getSharedPreferences("planner_native_journal", Context.MODE_PRIVATE)
    private val reminders get() = ctx.getSharedPreferences("planner_reminders", Context.MODE_PRIVATE)
    private val posted get() = ctx.getSharedPreferences("planner_posted_reminders", Context.MODE_PRIVATE)
    private val cancellations get() = ctx.getSharedPreferences("planner_reminder_cancellations", Context.MODE_PRIVATE)
    private val notifications get() = ctx.getSystemService(NotificationManager::class.java)
    private val key = "planner_state_json"

    @Before fun setUp() {
        clearData()
        publish(fixture())
    }

    @After fun tearDown() = clearData()

    private fun clearData() {
        reminders.all.keys.toList().forEach { ReminderScheduler.cancel(ctx, it) }
        LockScreenCard.disable(ctx)
        ReminderScheduler.dismissAllPosted(ctx)
        notifications.cancelAll()
        snapshot.edit().clear().commit()
        journal.edit().clear().commit()
    }

    private fun fixture(hidden: Boolean = false, count: Int = 10): JSONObject {
        val cats = JSONArray().put(JSONObject().put("id", "tasks").put("title", "Tasks"))
        val tasks = JSONArray()
        repeat(count) { i ->
            tasks.put(JSONObject().put("id", "t$i").put("categoryId", "tasks")
                .put("title", "Sample task $i").put("createdAt", "%02d".format(i)).put("isDone", false))
        }
        return JSONObject().put("appTitle", "Planner").put("currentPage", 0)
            .put("hideTaskTitles", hidden).put("categories", cats).put("tasks", tasks)
    }
    private fun publish(state: JSONObject) {
        assertTrue(snapshot.edit().putString(key, state.toString()).commit())
    }
    private fun actions(): JSONArray = JSONArray(PlannerStorage.readJournal(ctx))
    private fun task(state: JSONObject?, index: Int = 0): JSONObject =
        requireNotNull(state).getJSONArray("tasks").getJSONObject(index)
    private fun token(id: String): String = JSONObject(reminders.getString(id, null)!!).getString("token")
    private fun notice(tag: String? = null, id: Int? = null) =
        notifications.activeNotifications.firstOrNull { it.tag == tag && (id == null || it.id == id) }
    private fun eventually(check: () -> Boolean) {
        val deadline = android.os.SystemClock.elapsedRealtime() + 5000
        while (!check() && android.os.SystemClock.elapsedRealtime() < deadline) {
            Thread.sleep(50)
        }
        assertTrue("Expected Android state did not arrive", check())
    }

    @Test fun futureSnapshotCannotBeReplacedOrEditedByOlderWriter() {
        val supported = fixture().put("schemaVersion", 1).put("nativeJournalVersion", 1)
        for (marker in listOf("schemaVersion", "nativeJournalVersion")) {
            val future = JSONObject(supported.toString()).put(marker, 99).toString()
            assertTrue(snapshot.edit().putString(key, future).commit())
            assertNull(PlannerStorage.load(ctx))
            assertNull(PlannerStorage.toggle(ctx, "t0"))
            assertTrue(runCatching { PlannerStorage.publish(ctx, supported.toString()) }.isFailure)
            assertEquals(future, PlannerStorage.readSnapshot(ctx))
        }
    }

    @Test fun futureJournalMarkerOrActionPreservesPendingRecords() {
        PlannerStorage.toggle(ctx, "t0")
        val legacy = journal.getString("actions", null)!!
        val backup = journal.getString("actionsBackup", null)!!
        val publication = fixture().put("nativeJournalVersion", 1).toString()
        assertTrue(journal.edit().putInt("formatVersion", 2).commit())
        assertTrue(runCatching { PlannerStorage.readJournal(ctx) }.isFailure)
        assertTrue(runCatching { PlannerStorage.publish(ctx, publication) }.isFailure)
        assertNull(PlannerStorage.toggle(ctx, "t1"))
        assertEquals(legacy, journal.getString("actions", null))
        assertEquals(backup, journal.getString("actionsBackup", null))
        val unknown = JSONArray(legacy).apply { getJSONObject(0).put("kind", "future") }.toString()
        assertTrue(journal.edit().remove("formatVersion").putString("actions", unknown).commit())
        assertTrue(runCatching { PlannerStorage.readJournal(ctx) }.isFailure)
        assertEquals(unknown, journal.getString("actions", null))
        assertEquals(backup, journal.getString("actionsBackup", null))
        assertTrue(journal.edit().putString("actions", legacy).commit())
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
    }

    @Test fun legacyPendingReminderMigratesWithoutRecreatingConsumedReminder() {
        val now = System.currentTimeMillis()
        val recent = now - 60_000
        val future = now + 60 * 60_000
        val legacy = JSONObject().put("at", recent).put("title", "Old title")
        val legacyFuture = JSONObject().put("at", future).put("title", "Old title")
        assertTrue(reminders.edit().putString("t0", legacy.toString())
            .putString("t1", legacyFuture.toString()).commit())
        ReminderScheduler.rescheduleAll(ctx)
        assertTrue(token("t1").isNotEmpty())
        val expected = listOf(
            mapOf("id" to "t0", "at" to recent, "title" to "Task reminder"),
            mapOf("id" to "t1", "at" to future, "title" to "Old title"),
            mapOf("id" to "t2", "at" to recent, "title" to "Already consumed")
        )
        ReminderScheduler.reconcile(ctx, expected)
        val migrated = JSONObject(reminders.getString("t0", null)!!)
        assertEquals(recent, migrated.getLong("at"))
        assertEquals("Task reminder", migrated.getString("title"))
        assertTrue(migrated.getBoolean("armed"))
        assertTrue(migrated.getString("token").isNotEmpty())
        ReminderScheduler.fire(ctx, "t0", "")
        assertEquals(migrated.toString(), reminders.getString("t0", null))
        assertFalse(reminders.contains("t2"))
    }

    @Test fun widgetActionSurvivesSnapshotPublicationAndAcknowledgment() {
        val raw = snapshot.getString(key, null)
        // Exercise the actual immutable widget PendingIntent, not an artificial
        // direct broadcast (Android 11 can defer it in fresh instrumentation).
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val widget = PlannerWidgetProvider.buildViews(ctx).apply(ctx, FrameLayout(ctx))
            assertTrue(widget.findViewById<View>(R.id.chk1).performClick())
        }
        eventually { actions().length() == 1 }
        assertEquals(raw, snapshot.getString(key, null))
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        val first = actions().getJSONObject(0).getString("id")
        PlannerStorage.toggle(ctx, "t1")
        val published = fixture()
        task(published).put("isDone", true)
        published.put("appliedNativeActions", JSONArray().put(first))
        publish(published)
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        assertTrue(task(PlannerStorage.load(ctx), 1).getBoolean("isDone"))
        PlannerStorage.acknowledge(ctx, listOf(first))
        assertEquals(1, actions().length())
        assertTrue(task(PlannerStorage.load(ctx), 1).getBoolean("isDone"))
    }

    @Test fun realRemoteViewsClicksReachJournalWithoutOpeningActivity() {
        LockScreenCard.enable(ctx)
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.runOnMainSync {
            val lock = LockScreenCard.buildExpandedViews(ctx, PlannerStorage.load(ctx))
                .apply(ctx, FrameLayout(ctx))
            assertTrue(lock.findViewById<View>(R.id.ltxt1).performClick())
        }
        eventually { actions().length() == 1 }
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        instrumentation.runOnMainSync {
            val widget = PlannerWidgetProvider.buildViews(ctx).apply(ctx, FrameLayout(ctx))
            assertTrue(widget.findViewById<View>(R.id.txt1).performClick())
            val lock = LockScreenCard.buildExpandedViews(ctx, PlannerStorage.load(ctx))
                .apply(ctx, FrameLayout(ctx))
            assertTrue(lock.findViewById<View>(R.id.lnext).performClick())
        }
        eventually { actions().length() == 3 }
        assertFalse(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        assertEquals(1, PlannerStorage.load(ctx)!!.getInt("currentPage"))
    }

    @Test fun ackCannotRemoveAnActionBeforeDurablePublication() {
        PlannerStorage.toggle(ctx, "t0")
        val id = actions().getJSONObject(0).getString("id")
        try {
            PlannerStorage.acknowledge(ctx, listOf(id))
            fail("Unpublished action was acknowledged")
        } catch (_: IllegalArgumentException) {}
        assertEquals(1, actions().length())
        val state = fixture().put("nativeJournalVersion", 1)
            .put("appliedNativeActions", JSONArray().put(id))
        task(state).put("isDone", true)
        PlannerStorage.publish(ctx, state.toString())
        PlannerStorage.acknowledge(ctx, listOf(id))
        assertEquals(0, actions().length())
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
    }

    @Test fun journalPrimaryDamageRecoversPendingOperations() {
        PlannerStorage.toggle(ctx, "t0")
        PlannerStorage.toggle(ctx, "t1")
        journal.edit().putString("actions", "[damaged").commit()
        assertEquals(2, actions().length())
        assertEquals("[damaged", journal.getString("quarantinedActions", null))
        val good = actions().toString()
        // Syntactically valid corruption is also rejected, without losing actions.
        val bad = JSONArray(good).apply { getJSONObject(0).put("done", "true") }
        journal.edit().putString("actions", bad.toString()).commit()
        assertEquals(good, actions().toString())
        val duplicate = JSONArray(good).apply { put(getJSONObject(0)) }
        journal.edit().putString("actions", duplicate.toString()).commit()
        assertEquals(good, actions().toString())
        journal.edit().putString("actions", "[{}]").putString("actionsBackup", "[{}]").commit()
        assertNull(PlannerStorage.load(ctx))
        assertEquals("[{}]", journal.getString("actions", null))
        journal.edit().putString("actions", good).putString("actionsBackup", good).commit()
        assertTrue(task(PlannerStorage.load(ctx), 0).getBoolean("isDone"))
        assertTrue(task(PlannerStorage.load(ctx), 1).getBoolean("isDone"))
    }

    @Test fun rapidActionsAndLargePageSetsRemainConsistent() {
        publish(fixture(count = 1000))
        repeat(20) { PlannerStorage.toggle(ctx, "t0") }
        PlannerStorage.toggle(ctx, "t999")
        val state = PlannerStorage.load(ctx)
        assertFalse(task(state).getBoolean("isDone"))
        assertTrue(task(state, 999).getBoolean("isDone"))
        val rows = PlannerStorage.rows(state!!)
        for (size in 2..7) {
            val pages = PlannerStorage.pages(rows, size)
            assertEquals(1000, pages.flatten().count { !it.isHeader })
            assertTrue(pages.all { it.size <= size })
        }
    }

    @Test fun largePendingJournalReplaysInOrder() {
        val original = fixture(count = 1000)
        val pending = JSONArray()
        repeat(500) { i ->
            pending.put(JSONObject().put("id", "load-$i").put("kind", "done")
                .put("taskId", "t${999 - i}").put("done", true))
        }
        pending.put(JSONObject().put("id", "undo").put("kind", "done")
            .put("taskId", "t999").put("done", false))
        pending.put(JSONObject().put("id", "missing").put("kind", "done")
            .put("taskId", "deleted-task").put("done", true))
        original.put("appliedNativeActions", JSONArray().put("load-1"))
        publish(original)
        journal.edit().putString("actions", pending.toString())
            .putString("actionsBackup", pending.toString()).commit()
        val state = PlannerStorage.load(ctx)
        assertFalse(task(state, 499).getBoolean("isDone"))
        assertTrue(task(state, 500).getBoolean("isDone"))
        assertFalse(task(state, 998).getBoolean("isDone"))
        assertFalse(task(state, 999).getBoolean("isDone"))
        assertEquals(498, (0 until 1000).count { task(state, it).getBoolean("isDone") })
        assertEquals(502, actions().length())
    }

    @Test fun pagesClampAndWrapAndWidgetActuallyInflates() {
        for (receiver in listOf(PlannerWidgetProvider::class.java, PlannerActionReceiver::class.java,
                ReminderReceiver::class.java, PlannerBootReceiver::class.java)) {
            val info = ctx.packageManager.getReceiverInfo(android.content.ComponentName(ctx, receiver), 0)
            assertFalse("Receiver is exported: ${receiver.simpleName}", info.exported)
        }
        PlannerStorage.changePage(ctx, -1)
        assertEquals(0, actions().length())
        PlannerStorage.changePage(ctx, 99)
        assertEquals(1, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        PlannerStorage.changePage(ctx, 1, LockScreenCard.PAGE_SIZE, wrap = true)
        assertEquals(2, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        repeat(2) { PlannerStorage.changePage(ctx, 1, LockScreenCard.pageSize(ctx), wrap = true) }
        assertEquals(0, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val view = PlannerWidgetProvider.buildViews(ctx).apply(ctx, FrameLayout(ctx))
            assertEquals("Planner", view.findViewById<TextView>(R.id.title).text.toString())
            assertEquals("Sample task 0", view.findViewById<TextView>(R.id.txt1).text.toString())
            assertEquals(View.VISIBLE, view.findViewById<View>(R.id.chk1).visibility)
            val smallSize = PlannerWidgetProvider.rowsForHeight(250)
            assertEquals(3, smallSize)
            assertEquals(5, PlannerWidgetProvider.rowsForHeight(320))
            assertEquals(7, PlannerWidgetProvider.rowsForHeight(412))
            assertEquals(2, PlannerWidgetProvider.rowsForHeight(250, 2f))
            val small = PlannerWidgetProvider.buildViews(ctx, smallSize).apply(ctx, FrameLayout(ctx))
            assertEquals(View.GONE, small.findViewById<View>(R.id.row5).visibility)
            assertEquals("1/4", small.findViewById<TextView>(R.id.page_label).text.toString())
        }
    }

    @Test fun accessibleRemoteViewsExposeDistinctActionsAndMinimumTouchTargets() {
        val state = fixture()
        task(state, 1).put("isDone", true)
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.runOnMainSync {
            val density = ctx.resources.displayMetrics.density
            val minimum = (48 * density + .5f).toInt()
            fun checkTarget(view: View, name: String) {
                assertTrue("$name width ${view.measuredWidth} < $minimum", view.measuredWidth >= minimum)
                assertTrue("$name height ${view.measuredHeight} < $minimum", view.measuredHeight >= minimum)
                assertTrue("$name is not focusable", view.isFocusable)
                assertFalse("$name has no accessible name", view.contentDescription.isNullOrBlank())
            }
            fun measure(view: View) {
                view.measure(View.MeasureSpec.makeMeasureSpec((340 * density).toInt(), View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
                view.layout(0, 0, view.measuredWidth, view.measuredHeight)
            }
            val widget = PlannerWidgetProvider.buildViews(ctx, 3, state).apply(ctx, FrameLayout(ctx))
            measure(widget)
            val first = widget.findViewById<View>(R.id.chk1)
            val second = widget.findViewById<View>(R.id.chk2)
            assertEquals("Mark complete: Sample task 0, row 2", first.contentDescription.toString())
            assertEquals("Mark incomplete: Sample task 1, row 3", second.contentDescription.toString())
            assertEquals(View.IMPORTANT_FOR_ACCESSIBILITY_NO, widget.findViewById<View>(R.id.txt1).importantForAccessibility)
            checkTarget(first, "widget task")
            checkTarget(second, "widget completed task")
            checkTarget(widget.findViewById(R.id.btn_up), "previous")
            checkTarget(widget.findViewById(R.id.btn_down), "next")
            checkTarget(widget.findViewById(R.id.title), "open Planner")
            assertFalse(widget.findViewById<View>(R.id.btn_up).isEnabled)
            assertEquals("Page 1 of 4", widget.findViewById<View>(R.id.page_label).contentDescription.toString())
            val lock = LockScreenCard.buildExpandedViews(ctx, state).apply(ctx, FrameLayout(ctx))
            measure(lock)
            checkTarget(lock.findViewById(R.id.lchk1), "lock task")
            checkTarget(lock.findViewById(R.id.lchk2), "lock completed task")
            checkTarget(lock.findViewById(R.id.lmanage), "manage")
            checkTarget(lock.findViewById(R.id.lnext), "lock next")
            assertEquals("Mark incomplete: Sample task 1, row 3",
                lock.findViewById<View>(R.id.lchk2).contentDescription.toString())
            assertTrue("Lock card exceeds 252dp", lock.measuredHeight / density <= 252f)
        }
    }

    @Test fun accessibleNamesRespectPrivacyAndLargerFontPagination() {
        val hidden = fixture(hidden = true)
        val large = android.content.res.Configuration(ctx.resources.configuration).apply { fontScale = 2f }
        val scaled = ctx.createConfigurationContext(large)
        assertEquals(2, LockScreenCard.pageSize(scaled))
        assertEquals(2, PlannerWidgetProvider.rowsForHeight(250, 2f))
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val widget = PlannerWidgetProvider.buildViews(scaled, 2, hidden).apply(scaled, FrameLayout(scaled))
            val lock = LockScreenCard.buildExpandedViews(scaled, hidden).apply(scaled, FrameLayout(scaled))
            for ((view, id) in listOf(widget to R.id.chk1, lock to R.id.lchk1)) {
                val description = view.findViewById<View>(id).contentDescription.toString()
                assertEquals("Mark complete: Task, row 2", description)
                assertFalse(description.contains("Sample task"))
            }
            assertEquals(View.GONE, lock.findViewById<View>(R.id.lrow2).visibility)
            assertEquals(View.GONE, widget.findViewById<View>(R.id.row2).visibility)
        }
    }

    @Test fun privateTitlesNeverAppearInWidgetRowsOrNotificationViews() {
        // The native guard masks the still-unredacted snapshot before any
        // new SQLite state or snapshot is committed.
        val visible = fixture().put("appTitle", "Old private heading")
        publish(visible)
        assertEquals("Old private heading", PlannerStorage.title(PlannerStorage.load(ctx)))
        PlannerStorage.guardPrivacy(ctx)
        assertTrue(PlannerStorage.load(ctx)!!.getBoolean("hideTaskTitles"))
        assertEquals("Planner", PlannerStorage.title(PlannerStorage.load(ctx)))
        assertTrue(PlannerStorage.rows(PlannerStorage.load(ctx)!!).filterNot { it.isHeader }.all { it.title == "Task" })
        assertEquals(visible.toString(), PlannerStorage.readSnapshot(ctx))
        PlannerStorage.publish(ctx, visible.put("nativeJournalVersion", 1).toString())
        assertFalse(PlannerStorage.load(ctx)!!.getBoolean("hideTaskTitles"))
        val hidden = fixture(hidden = true).put("appTitle", "Private app heading")
        hidden.getJSONArray("categories").getJSONObject(0).put("title", "Private list heading")
        hidden.getJSONArray("categories").put(JSONObject().put("id", "custom").put("title", "Private custom list"))
        publish(hidden)
        assertEquals("Planner", PlannerStorage.title(PlannerStorage.load(ctx)))
        assertEquals(setOf("Tasks", "List"),
            PlannerStorage.rows(PlannerStorage.load(ctx)!!).filter { it.isHeader }.map { it.title }.toSet())
        LockScreenCard.enable(ctx)
        eventually { notice(id = LockScreenCard.NOTIF_ID) != null }
        val n = notice(id = LockScreenCard.NOTIF_ID)!!.notification
        assertEquals(Notification.VISIBILITY_PUBLIC, n.visibility)
        assertTrue(n.flags and Notification.FLAG_ONGOING_EVENT != 0)
        assertTrue(PlannerStorage.rows(PlannerStorage.load(ctx)!!).filterNot { it.isHeader }.all { it.title == "Task" })
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val view = PlannerWidgetProvider.buildViews(ctx).apply(ctx, FrameLayout(ctx))
            assertEquals("Task", view.findViewById<TextView>(R.id.txt1).text.toString())
            val big = LockScreenCard.buildExpandedViews(ctx, PlannerStorage.load(ctx))
                .apply(ctx, FrameLayout(ctx))
            assertEquals("Task", big.findViewById<TextView>(R.id.ltxt1).text.toString())
            assertEquals(View.VISIBLE, big.findViewById<View>(R.id.ldiv1).visibility)
        }
        LockScreenCard.disable(ctx)
        eventually { notice(id = LockScreenCard.NOTIF_ID) == null }
    }

    @Test fun resetIsRecordedOnceAndDoesNotUndoLaterCompletion() {
        val state = fixture()
        state.getJSONArray("categories").getJSONObject(0)
            .put("resetHour", 0).put("lastResetDay", "2000-01-01").put("carryOver", true)
        task(state).put("isDone", true)
        publish(state)
        assertFalse(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        assertEquals("reset", actions().getJSONObject(0).getString("kind"))
        assertEquals(1, actions().length())
        PlannerStorage.toggle(ctx, "t0")
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        assertEquals(2, actions().length())
    }

    @Test fun nullResetMarkerIsInitializedOnce() {
        val state = fixture()
        state.getJSONArray("categories").getJSONObject(0)
            .put("resetHour", 0).put("lastResetDay", JSONObject.NULL)
        task(state).put("isDone", true)
        publish(state)
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        assertEquals("reset", actions().getJSONObject(0).getString("kind"))
        PlannerStorage.load(ctx)
        assertEquals(1, actions().length())
    }

    @Test fun unchangedScheduleKeepsTokenAndRemovedReminderCannotFire() {
        val at = System.currentTimeMillis() + 360000
        ReminderScheduler.schedule(ctx, "t0", at, "sample")
        val first = token("t0")
        ReminderScheduler.schedule(ctx, "t0", at, "sample")
        assertEquals(first, token("t0"))
        val state = fixture()
        task(state).put("hasReminder", false)
        publish(state)
        reminders.edit().putString("t0", JSONObject()
            .put("at", System.currentTimeMillis() - 1000)
            .put("token", "old").put("title", "sample").toString()).commit()
        ReminderScheduler.fire(ctx, "t0", "old")
        assertFalse(reminders.contains("t0"))
        assertNull(notice(tag = "t0"))
    }

    @Test fun reconcileRemovesPostedNoticeEvenAfterAlarmRecordConsumed() {
        val state = fixture()
        task(state).put("hasReminder", true)
        publish(state)
        reminders.edit().putString("t0", JSONObject()
            .put("at", System.currentTimeMillis() - 1000)
            .put("token", "due").put("title", "sample").toString()).commit()
        ReminderScheduler.fire(ctx, "t0", "due")
        eventually { notice(tag = "t0") != null }
        assertFalse(reminders.contains("t0"))
        assertTrue(posted.contains("t0"))
        ReminderScheduler.reconcile(ctx, emptyList())
        assertFalse(posted.contains("t0"))
        eventually { notice(tag = "t0") == null }
        Thread.sleep(1000)
        assertNull("Cancelled notice must not reappear after the OS enqueue", notice(tag = "t0"))
    }

    @Test fun privacyAndReconcileCancelTrackedEnqueuedNotices() {
        // Model the interval after a durable delivery record is written but
        // before Android exposes the enqueued notification as active.
        assertTrue(posted.edit().putBoolean("private_pending", true)
            .putBoolean("generic_pending", false).commit())
        ReminderScheduler.dismissAllPosted(ctx, privateOnly = true)
        assertFalse(posted.contains("private_pending"))
        assertTrue(posted.contains("generic_pending"))
        ReminderScheduler.reconcile(ctx, emptyList())
        assertTrue(posted.all.isEmpty())
    }

    @Test fun staleAndEarlyReminderCannotConsumeEditedReminder() {
        val future = System.currentTimeMillis() + 360000
        ReminderScheduler.schedule(ctx, "t0", future, "old")
        val old = token("t0")
        ReminderScheduler.schedule(ctx, "t0", future, "new")
        val fresh = token("t0")
        assertNotEquals(old, fresh)
        ReminderScheduler.fire(ctx, "t0", old)
        ReminderScheduler.fire(ctx, "t0", fresh)
        assertEquals(fresh, token("t0"))
        assertNull(notice(tag = "t0"))
        ReminderScheduler.cancel(ctx, "t0")
        ReminderScheduler.fire(ctx, "t0", fresh)
        assertFalse(reminders.contains("t0"))
        assertNull(notice(tag = "t0"))
    }

    @Test fun dueReminderRedactsTitleAndIsNotReplayed() {
        publish(fixture(hidden = true))
        // Install a due record directly so the test is not affected by OS alarm
        // batching; actual alarm delivery remains a separate physical-device test.
        val record = JSONObject().put("at", System.currentTimeMillis() - 5000)
            .put("token", "due").put("title", "private sample")
        reminders.edit().putString("t0", record.toString()).commit()
        ReminderScheduler.fire(ctx, "t0", "due")
        eventually { notice(tag = "t0") != null }
        val n = notice(tag = "t0")!!.notification
        assertEquals("Task reminder", n.extras.getCharSequence(Notification.EXTRA_TEXT).toString())
        assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility)
        assertFalse(reminders.contains("t0"))
        ReminderScheduler.cancel(ctx, "t0")
        eventually { notice(tag = "t0") == null }
        ReminderScheduler.fire(ctx, "t0", "due")
        assertNull(notice(tag = "t0"))
    }

    @Test fun completedDeletedAndExpiredRemindersAreSuppressed() {
        val state = fixture()
        task(state).put("isDone", true)
        publish(state)
        fun due(id: String, at: Long = System.currentTimeMillis() - 1000) {
            reminders.edit().putString(id, JSONObject().put("at", at)
                .put("token", "due").put("title", "sample").toString()).commit()
            ReminderScheduler.fire(ctx, id, "due")
            assertFalse(reminders.contains(id))
            assertNull(notice(tag = id))
        }
        due("t0")
        due("deleted")
        snapshot.edit().remove(key).commit()
        due("t1", 1)
    }

    @Test fun damagedSnapshotDoesNotConsumeRecentDueReminder() {
        val record = JSONObject().put("at", System.currentTimeMillis() - 1000)
            .put("token", "due").put("title", "sample")
        reminders.edit().putString("t0", record.toString()).commit()
        snapshot.edit().remove(key).commit()
        ReminderScheduler.fire(ctx, "t0", "due")
        assertTrue(reminders.contains("t0"))
        assertNull(notice(tag = "t0"))
        publish(JSONObject()) // Valid JSON, invalid Planner state.
        ReminderScheduler.fire(ctx, "t0", "due")
        assertTrue(reminders.contains("t0"))
        assertNull(notice(tag = "t0"))
        publish(fixture())
        ReminderScheduler.fire(ctx, "t0", "due")
        eventually { notice(tag = "t0") != null }
        assertFalse(reminders.contains("t0"))
    }

    @Test fun reconciliationRepairsMissingAlarmWithoutRearmingUnchangedOnes() {
        val at = System.currentTimeMillis() + 360000
        val plan = listOf(mapOf<String, Any>("id" to "t0", "at" to at, "title" to "sample"))
        ReminderScheduler.reconcile(ctx, plan)
        val first = token("t0")
        ReminderScheduler.reconcile(ctx, plan)
        assertEquals(first, token("t0"))
        ReminderScheduler.reconcile(ctx, emptyList())
        assertEquals(0, ReminderScheduler.count(ctx))
    }

    @Test fun interruptedArmIsRepairedWithSameTokenAndTrigger() {
        val at = System.currentTimeMillis() + 360000
        val record = JSONObject().put("at", at).put("title", "sample")
            .put("token", "interrupted").put("armed", false).put("triggerAt", at)
        assertTrue(reminders.edit().putString("t0", record.toString()).commit())
        val plan = listOf(mapOf<String, Any>("id" to "t0", "at" to at, "title" to "sample"))
        ReminderScheduler.reconcile(ctx, plan)
        val repaired = JSONObject(reminders.getString("t0", null)!!)
        assertTrue(repaired.getBoolean("armed"))
        assertEquals("interrupted", repaired.getString("token"))
        assertEquals(at, repaired.getLong("triggerAt"))
        ReminderScheduler.reconcile(ctx, plan)
        assertEquals(repaired.toString(), reminders.getString("t0", null))
    }

    @Test fun daylightSavingResetUsesNextLocalDayNotShiftedHour() {
        val zone = java.util.TimeZone.getTimeZone("America/New_York")
        val now = java.util.Calendar.getInstance(zone).apply {
            clear()
            set(2026, java.util.Calendar.MARCH, 8, 4, 0)
        }
        val next = java.util.Calendar.getInstance(zone).apply {
            timeInMillis = PlannerStorage.nextResetAt(now.timeInMillis, 2, zone)
        }
        assertEquals(9, next.get(java.util.Calendar.DAY_OF_MONTH))
        assertEquals(2, next.get(java.util.Calendar.HOUR_OF_DAY))
    }

    @Test fun wrongTypedPreferencesRecoverJournalAndRejectSnapshot() {
        PlannerStorage.toggle(ctx, "t0")
        assertTrue(journal.edit().putInt("actions", 123).commit())
        assertEquals(1, actions().length())
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
        assertTrue(snapshot.edit().putInt(key, 456).commit())
        assertNull(PlannerStorage.load(ctx))
        assertEquals(1, actions().length())
        publish(fixture())
        assertTrue(task(PlannerStorage.load(ctx)).getBoolean("isDone"))
    }

    @Test fun invalidSnapshotCannotReplaceLastKnownGoodState() {
        val good = fixture().put("nativeJournalVersion", 1)
        PlannerStorage.publish(ctx, good.toString())
        val bad = fixture().put("nativeJournalVersion", 1)
        task(bad, 1).put("id", "t0")
        try {
            PlannerStorage.publish(ctx, bad.toString())
            fail("Duplicate task ID was accepted")
        } catch (_: IllegalArgumentException) {}
        assertEquals(good.toString(), PlannerStorage.readSnapshot(ctx))
    }

    @Test fun hidingTitlesRemovesPreviouslyPostedPrivateReminder() {
        val record = JSONObject().put("at", System.currentTimeMillis() - 1000)
            .put("token", "due").put("title", "private sample")
        reminders.edit().putString("t0", record.toString()).commit()
        ReminderScheduler.fire(ctx, "t0", "due")
        eventually { notice(tag = "t0") != null }
        ReminderScheduler.dismissAllPosted(ctx, privateOnly = true)
        eventually { notice(tag = "t0") == null }
        assertFalse(reminders.contains("t0"))
    }

    @Test fun bootAndClockChangeRestoreFutureReminder() {
        ReminderScheduler.schedule(ctx, "t0", System.currentTimeMillis() + 360000, "sample")
        val old = token("t0")
        PlannerBootReceiver().onReceive(ctx, Intent(Intent.ACTION_BOOT_COMPLETED))
        val boot = token("t0")
        assertNotEquals(old, boot)
        PlannerBootReceiver().onReceive(ctx, Intent(Intent.ACTION_TIMEZONE_CHANGED))
        assertNotEquals(boot, token("t0"))
        assertEquals(1, ReminderScheduler.count(ctx))
    }

    @Test fun emptyTasksAndExtremePageCommandsDoNotInventRows() {
        publish(fixture(count = 0))
        assertNull(PlannerStorage.toggle(ctx, "missing"))
        PlannerStorage.changePage(ctx, Int.MAX_VALUE)
        PlannerStorage.changePage(ctx, Int.MIN_VALUE, wrap = true)
        assertEquals(0, actions().length())
        assertEquals(0, PlannerStorage.load(ctx)!!.getJSONArray("tasks").length())
        assertEquals(1, PlannerStorage.pageCount(emptyList()))
        publish(fixture(count = 100))
        PlannerStorage.changePage(ctx, Int.MAX_VALUE)
        val count = PlannerStorage.pageCount(PlannerStorage.rows(PlannerStorage.load(ctx)!!))
        assertEquals(count - 1, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        PlannerStorage.changePage(ctx, Int.MAX_VALUE)
        assertEquals(count - 1, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        PlannerStorage.changePage(ctx, Int.MIN_VALUE)
        assertEquals(0, PlannerStorage.load(ctx)!!.getInt("currentPage"))
    }

    @Test fun emptySurfacesExplainHowToAddATask() {
        val state = fixture(count = 0)
        publish(state)
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val widget = PlannerWidgetProvider.buildViews(ctx, state = state).apply(ctx, FrameLayout(ctx))
            assertEquals("No tasks yet. Open Planner to add one.", widget.findViewById<TextView>(R.id.hdr0).text.toString())
            assertEquals("1/1", widget.findViewById<TextView>(R.id.page_label).text.toString())
            assertEquals("No tasks yet. Open Planner to add one.", widget.findViewById<View>(R.id.title).contentDescription.toString())
            assertEquals(View.GONE, widget.findViewById<View>(R.id.chk0).visibility)
            val card = LockScreenCard.buildExpandedViews(ctx, state).apply(ctx, FrameLayout(ctx))
            assertEquals("No tasks yet. Open Planner to add one.", card.findViewById<TextView>(R.id.ltxt0).text.toString())
            assertEquals(View.GONE, card.findViewById<View>(R.id.lchk0).visibility)
            assertEquals("1/1", card.findViewById<TextView>(R.id.lpage).text.toString())
            assertEquals("No tasks yet. Open Planner to add one.", card.findViewById<View>(R.id.lmanage).contentDescription.toString())
        }
    }

    @Test fun hugeUnicodeTextIsBoundedOnlyForRemoteViewsAndKeepsTaskIdentity() {
        val original = "שלום 👩‍💻 é | \\ 小事 ".repeat(4000)
        val s = fixture(count = 3)
        task(s, 0).put("title", original)
        task(s, 1).put("title", original)
        task(s, 2).put("title", "Different")
        publish(s)
        val loaded = PlannerStorage.load(ctx)!!
        assertEquals(original, task(loaded, 0).getString("title"))
        assertEquals(original, task(loaded, 1).getString("title"))
        val rows = PlannerStorage.rows(loaded).filter { !it.isHeader }
        assertEquals(listOf("t0", "t1", "t2"), rows.map { it.taskId })
        assertTrue(rows[0].title.endsWith("…"))
        assertTrue(rows[0].title.codePointCount(0, rows[0].title.length) <= 512)
        assertEquals("Different", rows[2].title)
        val text = PlannerStorage.externalText("😀".repeat(1000))
        assertEquals("😀".repeat(511) + "…", text)
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val view = PlannerWidgetProvider.buildViews(ctx).apply(ctx, FrameLayout(ctx))
            assertEquals(rows[0].title, view.findViewById<TextView>(R.id.txt1).text.toString())
            val card = LockScreenCard.buildExpandedViews(ctx, loaded).apply(ctx, FrameLayout(ctx))
            assertEquals(rows[0].title, card.findViewById<TextView>(R.id.ltxt1).text.toString())
        }
        assertTrue(PlannerStorage.toggle(ctx, "t1")!!)
        assertFalse(task(PlannerStorage.load(ctx), 0).getBoolean("isDone"))
        assertTrue(task(PlannerStorage.load(ctx), 1).getBoolean("isDone"))
        assertEquals(original, task(PlannerStorage.load(ctx), 1).getString("title"))
    }

    @Test fun pendingCancellationIsRecoveredAndCannotCancelANewDelivery() {
        val id = "recovery-id"
        val state = fixture(count = 1)
        task(state).put("id", id).put("hasReminder", true).put("title", "Original")
        publish(state)
        fun due(token: String) {
            assertTrue(reminders.edit().putString(id, JSONObject()
                .put("at", System.currentTimeMillis() - 1000).put("token", token)
                .put("title", "test").toString()).commit())
            ReminderScheduler.fire(ctx, id, token)
        }
        due("first")
        eventually { notice(tag = id) != null }
        // Model a process interruption after persisting cancellation intent but
        // before retiring the delivery record or calling NotificationManager.
        assertTrue(cancellations.edit().putBoolean(id, true).commit())
        ReminderScheduler.retryPendingCancellations(ctx)
        assertFalse(posted.contains(id))
        eventually { notice(tag = id) == null }
        // The same task can legitimately deliver a new notification while the
        // old cancellation retries are queued. Those callbacks must do nothing.
        task(state).put("title", "New legitimate delivery")
        publish(state)
        due("second")
        eventually {
            notice(tag = id)?.notification?.extras
                ?.getCharSequence(Notification.EXTRA_TEXT)?.toString() == "New legitimate delivery"
        }
        assertFalse(cancellations.contains(id))
        Thread.sleep(4500)
        assertEquals("New legitimate delivery", notice(tag = id)?.notification?.extras
            ?.getCharSequence(Notification.EXTRA_TEXT)?.toString())
        ReminderScheduler.dismissPosted(ctx, id)
        eventually { notice(tag = id) == null }
        Thread.sleep(1000)
        assertNull(notice(tag = id))
    }

    @Test fun resetCalendarBoundariesUseLocalDayInOppositeTimeZones() {
        val now = java.time.Instant.parse("2026-12-25T12:00:00Z").toEpochMilli()
        val east = java.util.TimeZone.getTimeZone("Pacific/Kiritimati")
        val west = java.util.TimeZone.getTimeZone("America/Los_Angeles")
        val eastNext = PlannerStorage.nextResetAt(now, 6, east)
        val westNext = PlannerStorage.nextResetAt(now, 6, west)
        assertEquals(java.time.Instant.parse("2026-12-25T16:00:00Z").toEpochMilli(), eastNext)
        assertEquals(java.time.Instant.parse("2026-12-25T14:00:00Z").toEpochMilli(), westNext)
    }
}
