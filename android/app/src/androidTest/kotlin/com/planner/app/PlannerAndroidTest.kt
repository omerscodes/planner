package com.planner.app

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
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

/** Real framework tests on isolated CI-emulator data, NEVER on a personal device. */
@RunWith(AndroidJUnit4::class)
class PlannerAndroidTest {
    @get:Rule val permission = GrantPermissionRule.grant(Manifest.permission.POST_NOTIFICATIONS)
    private val ctx get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val snapshot get() = ctx.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
    private val journal get() = ctx.getSharedPreferences("planner_native_journal", Context.MODE_PRIVATE)
    private val reminders get() = ctx.getSharedPreferences("planner_reminders", Context.MODE_PRIVATE)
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

    @Test fun widgetActionSurvivesSnapshotPublicationAndAcknowledgment() {
        val raw = snapshot.getString(key, null)
        ctx.sendBroadcast(Intent(ctx, PlannerActionReceiver::class.java)
            .setAction(PlannerActionReceiver.ACTION_TOGGLE)
            .putExtra(PlannerActionReceiver.EXTRA_TASK_ID, "t0"))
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

    @Test fun pagesClampAndWrapAndWidgetActuallyInflates() {
        PlannerStorage.changePage(ctx, -1)
        assertEquals(0, actions().length())
        PlannerStorage.changePage(ctx, 99)
        assertEquals(1, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        PlannerStorage.changePage(ctx, 1, LockScreenCard.PAGE_SIZE, wrap = true)
        assertEquals(2, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        PlannerStorage.changePage(ctx, 1, LockScreenCard.PAGE_SIZE, wrap = true)
        assertEquals(0, PlannerStorage.load(ctx)!!.getInt("currentPage"))
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val view = PlannerWidgetProvider.buildViews(ctx).apply(ctx, FrameLayout(ctx))
            assertEquals("Planner", view.findViewById<TextView>(R.id.title).text.toString())
            assertEquals("Sample task 0", view.findViewById<TextView>(R.id.txt1).text.toString())
            assertEquals(View.VISIBLE, view.findViewById<View>(R.id.chk1).visibility)
            val smallSize = PlannerWidgetProvider.rowsForHeight(250)
            assertEquals(5, smallSize)
            assertEquals(7, PlannerWidgetProvider.rowsForHeight(320))
            val small = PlannerWidgetProvider.buildViews(ctx, smallSize).apply(ctx, FrameLayout(ctx))
            assertEquals(View.GONE, small.findViewById<View>(R.id.row5).visibility)
            assertEquals("1/3", small.findViewById<TextView>(R.id.page_label).text.toString())
        }
    }

    @Test fun privateTitlesNeverAppearInWidgetRowsOrNotificationViews() {
        publish(fixture(hidden = true))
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

    @Test fun completedDeletedAndMissingSnapshotSuppressReminders() {
        val state = fixture()
        task(state).put("isDone", true)
        publish(state)
        fun due(id: String) {
            reminders.edit().putString(id, JSONObject().put("at", 1)
                .put("token", "due").put("title", "sample").toString()).commit()
            ReminderScheduler.fire(ctx, id, "due")
            assertFalse(reminders.contains(id))
            assertNull(notice(tag = id))
        }
        due("t0")
        due("deleted")
        snapshot.edit().remove(key).commit()
        due("t1")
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
}
