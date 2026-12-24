package com.planner.app

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.FrameLayout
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
import org.junit.rules.RuleChain
import org.junit.rules.TestRule
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** QA-only tests copied into the generated test APK, never the production APK. */
@RunWith(AndroidJUnit4::class)
class PlannerBackgroundStressTest {
    @get:Rule val permission: TestRule = if (Build.VERSION.SDK_INT >= 33)
        GrantPermissionRule.grant(Manifest.permission.POST_NOTIFICATIONS) else RuleChain.emptyRuleChain()
    private val ctx get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val journal get() = ctx.getSharedPreferences("planner_native_journal", Context.MODE_PRIVATE)
    private val reminders get() = ctx.getSharedPreferences("planner_reminders", Context.MODE_PRIVATE)
    private val snapshot get() = ctx.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
    private fun actions() = JSONArray(PlannerStorage.readJournal(ctx))
    private fun items(a: JSONArray) = (0 until a.length()).map { a.getJSONObject(it) }
    private fun state() = requireNotNull(PlannerStorage.load(ctx))
    private fun done(s: JSONObject, id: String) = items(s.getJSONArray("tasks"))
        .first { it.getString("id") == id }.getBoolean("isDone")
    private fun token(id: String) = JSONObject(reminders.getString(id, null)!!).getString("token")
    private fun fixture(count: Int) = JSONObject().put("nativeJournalVersion", 1)
        .put("currentPage", 0).put("appTitle", "Stress QA")
        .put("categories", JSONArray().put(JSONObject().put("id", "tasks").put("title", "Tasks")))
        .put("tasks", JSONArray().apply {
            repeat(count) { put(JSONObject().put("id", "t$it").put("categoryId", "tasks")
                .put("title", "Test task $it").put("createdAt", "%05d".format(it)).put("isDone", false)) }
        })
    private fun publish(s: JSONObject) = PlannerStorage.publish(ctx, s.toString())
    private fun clear() {
        reminders.all.keys.toList().forEach { ReminderScheduler.cancel(ctx, it) }
        LockScreenCard.disable(ctx)
        ctx.getSystemService(NotificationManager::class.java).cancelAll()
        assertTrue(journal.edit().clear().commit())
        assertTrue(snapshot.edit().clear().commit())
    }
    @Before fun setup() = clear()
    @After fun teardown() = clear()
    private fun parallel(workers: Int, run: (Int) -> Unit) {
        val pool = Executors.newFixedThreadPool(workers)
        val start = CountDownLatch(1)
        try {
            val jobs = (0 until workers).map { worker -> pool.submit {
                check(start.await(10, TimeUnit.SECONDS))
                run(worker)
            } }
            start.countDown()
            jobs.forEach { it.get(120, TimeUnit.SECONDS) }
        } finally {
            pool.shutdownNow()
            check(pool.awaitTermination(15, TimeUnit.SECONDS))
        }
    }

    @Test fun concurrent246TogglesAcross1000TasksRemainDurable() {
        publish(fixture(1000))
        parallel(6) { worker ->
            repeat(20) {
                assertNotNull(PlannerStorage.toggle(ctx, "t0"))
                assertNotNull(PlannerStorage.toggle(ctx, "t${worker + 1}"))
            }
            assertNotNull(PlannerStorage.toggle(ctx, "t${worker + 1}"))
        }
        val a = items(actions())
        assertEquals(246, a.size)
        assertEquals(246, a.map { it.getString("id") }.toSet().size)
        val s = state()
        assertFalse(done(s, "t0"))
        for (i in 1..6) assertTrue(done(s, "t$i"))
        assertEquals(6, items(s.getJSONArray("tasks")).count { it.getBoolean("isDone") })
        for (size in 2..7) assertEquals(1000,
            PlannerStorage.pages(PlannerStorage.rows(s), size).flatten().count { !it.isHeader })
        println("STRESS 246 concurrent toggles, 1000 tasks, 6 workers")
    }

    @Test fun publishAndAcknowledgeRaceWith248ConcurrentToggles() {
        val canonical = fixture(100)
        publish(canonical)
        val pool = Executors.newFixedThreadPool(4)
        val first = CountDownLatch(4)
        val continueWork = CountDownLatch(1)
        val late = CountDownLatch(4)
        val consumed = mutableSetOf<String>()
        fun commit(batch: List<JSONObject>) {
            val rows = items(canonical.getJSONArray("tasks")).associateBy { it.getString("id") }
            batch.forEach {
                val id = it.getString("id")
                assertTrue("Duplicate operation $id", consumed.add(id))
                rows.getValue(it.getString("taskId")).put("isDone", it.getBoolean("done"))
            }
            val ids = batch.map { it.getString("id") }
            canonical.put("appliedNativeActions", JSONArray(ids))
            publish(canonical)
            PlannerStorage.acknowledge(ctx, ids)
        }
        try {
            val workers = (1..4).map { w -> pool.submit {
                assertNotNull(PlannerStorage.toggle(ctx, "t$w"))
                first.countDown()
                check(continueWork.await(15, TimeUnit.SECONDS))
                assertNotNull(PlannerStorage.toggle(ctx, "t0"))
                late.countDown()
                repeat(30) {
                    assertNotNull(PlannerStorage.toggle(ctx, "t$w"))
                    assertNotNull(PlannerStorage.toggle(ctx, "t0"))
                }
            } }
            assertTrue(first.await(15, TimeUnit.SECONDS))
            val earlier = items(actions())
            assertEquals(4, earlier.size)
            continueWork.countDown()
            assertTrue(late.await(15, TimeUnit.SECONDS))
            // New actions already exist when the older batch is published/acked.
            commit(earlier)
            val deadline = SystemClock.elapsedRealtime() + 120000
            while (workers.any { !it.isDone } && SystemClock.elapsedRealtime() < deadline) {
                val batch = items(actions())
                if (batch.isNotEmpty()) commit(batch)
                Thread.sleep(10)
            }
            workers.forEach { it.get(20, TimeUnit.SECONDS) }
            val tail = items(actions())
            if (tail.isNotEmpty()) commit(tail)
            assertEquals(248, consumed.size)
            assertEquals(0, actions().length())
            val final = state()
            assertFalse(done(final, "t0"))
            for (i in 1..4) assertTrue(done(final, "t$i"))
            assertEquals(4, items(final.getJSONArray("tasks")).count { it.getBoolean("isDone") })
        } finally {
            continueWork.countDown()
            pool.shutdownNow()
            check(pool.awaitTermination(15, TimeUnit.SECONDS))
        }
        println("STRESS 248 toggles across concurrent publication/acknowledgment")
    }

    @Test fun bothDamagedJournalCopiesFailClosedWithoutLosingBackup() {
        publish(fixture(50))
        repeat(37) { assertNotNull(PlannerStorage.toggle(ctx, "t$it")) }
        val original = actions().toString()
        assertTrue(journal.edit().putString("actions", "[broken").commit())
        assertEquals(original, actions().toString())
        assertTrue(journal.edit().putString("actions", "[broken").putString("actionsBackup", "[also broken").commit())
        assertNull(PlannerStorage.load(ctx))
        assertNull(PlannerStorage.toggle(ctx, "t49"))
        assertEquals("[broken", journal.getString("actions", null))
        assertEquals("[also broken", journal.getString("actionsBackup", null))
        assertTrue(journal.edit().putString("actionsBackup", original).commit())
        assertEquals(37, actions().length())
        val recovered = state()
        for (i in 0..36) assertTrue(done(recovered, "t$i"))
        assertFalse(done(recovered, "t49"))
    }

    @Test fun churn48RemindersAndReject96SupersededOrCancelledDeliveries() {
        publish(fixture(48))
        val future = System.currentTimeMillis() + 30 * 60 * 1000
        parallel(4) { worker ->
            for (i in worker until 48 step 4) {
                val id = "t$i"
                ReminderScheduler.schedule(ctx, id, future, "previous")
                val old = token(id)
                ReminderScheduler.schedule(ctx, id, future + 1000, "updated $i")
                val fresh = token(id)
                assertNotEquals(old, fresh)
                ReminderScheduler.fire(ctx, id, old)
                assertEquals(fresh, token(id))
                if (i % 2 == 0) {
                    ReminderScheduler.cancel(ctx, id)
                    ReminderScheduler.fire(ctx, id, fresh)
                    assertFalse(reminders.contains(id))
                } else {
                    ReminderScheduler.fire(ctx, id, fresh) // early, not due
                    assertEquals(fresh, token(id))
                }
            }
        }
        assertEquals(24, ReminderScheduler.count(ctx))
        val oldTokens = reminders.all.keys.associateWith { token(it) }
        ReminderScheduler.rescheduleAll(ctx)
        for ((id, old) in oldTokens) {
            assertNotEquals(old, token(id))
            ReminderScheduler.fire(ctx, id, old)
            assertTrue(reminders.contains(id))
        }
        assertEquals(24, ReminderScheduler.count(ctx))
        assertTrue(ctx.getSystemService(NotificationManager::class.java)
            .activeNotifications.none { it.tag != null })
        println("STRESS 48 reminder edits, 24 cancellations, 96 stale/early callbacks, 24 restore callbacks")
    }
}

/** Stages deliberately preserve state across instrumentation process exits.
 * Run individually on a fresh debug app whose actual Flutter UI was opened. */
@RunWith(AndroidJUnit4::class)
class PlannerBackgroundStages {
    private val instrumentation get() = InstrumentationRegistry.getInstrumentation()
    private val ctx get() = instrumentation.targetContext
    private val reminders get() = ctx.getSharedPreferences("planner_reminders", Context.MODE_PRIVATE)
    private fun actions() = JSONArray(PlannerStorage.readJournal(ctx))
    private fun state() = requireNotNull(PlannerStorage.load(ctx))
    private fun done(s: JSONObject, id: String): Boolean {
        val tasks = s.getJSONArray("tasks")
        return (0 until tasks.length()).map { tasks.getJSONObject(it) }
            .first { it.getString("id") == id }.getBoolean("isDone")
    }
    @Test fun queueExternalActions() {
        val initial = state()
        assertEquals(0, actions().length())
        assertTrue("Enable the card from the actual Flutter app before testing", LockScreenCard.isEnabled(ctx))
        assertEquals(0, initial.optInt("currentPage"))
        val a = done(initial, "t_seed_1")
        val b = done(initial, "t_seed_2")
        // Use the actual immutable PendingIntents wired to the two RemoteViews.
        instrumentation.runOnMainSync {
            val widget = PlannerWidgetProvider.buildViews(ctx, state = initial).apply(ctx, FrameLayout(ctx))
            val lock = LockScreenCard.buildExpandedViews(ctx, initial).apply(ctx, FrameLayout(ctx))
            repeat(11) { assertTrue(widget.findViewById<View>(R.id.chk1).performClick()) }
            repeat(9) { assertTrue(lock.findViewById<View>(R.id.lchk2).performClick()) }
        }
        val deadline = SystemClock.elapsedRealtime() + 30000
        while (actions().length() < 20 && SystemClock.elapsedRealtime() < deadline) Thread.sleep(100)
        assertEquals(20, actions().length())
        assertEquals(!a, done(state(), "t_seed_1"))
        assertEquals(!b, done(state(), "t_seed_2"))
        println("STRESS 20 actual widget/card PendingIntent clicks, no Flutter activity")
    }

    @Test fun scheduleRebootReminder() {
        assertFalse(done(state(), "t_seed_7"))
        ReminderScheduler.schedule(ctx, "t_seed_7", System.currentTimeMillis() + 600000, "Boot recovery QA")
        assertTrue(reminders.contains("t_seed_7"))
    }

    @Test fun scheduleDozeReminder() {
        assertFalse(done(state(), "t_seed_8"))
        ReminderScheduler.schedule(ctx, "t_seed_8", System.currentTimeMillis() + 25000, "Idle delivery QA")
        assertTrue(reminders.contains("t_seed_8"))
    }
}
