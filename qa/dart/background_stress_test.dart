import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:planner/db.dart';
import 'package:planner/models.dart';
import 'package:planner/store.dart';
import 'package:planner/sync_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'store_test.dart' show JournalBridge, FakeReminders;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('500 tasks, 600 journal actions, 24 queued app writes, interrupted ack and 3 real DB reopens', () async {
    final dir = await Directory.systemTemp.createTemp('planner_advanced_stress');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/planner.db';
    final bridge = JournalBridge();
    final clock = DateTime(2026, 12, 24, 10);
    PlannerDb db = PlannerDb(path: path);
    PlannerStore make() => PlannerStore(db: db, bridge: bridge,
        reminders: FakeReminders(), now: () => clock);
    var store = make();
    await store.init();
    await db.saveTasks(List.generate(500, (i) => Task(
        id: 'load_$i', title: 'Stress task $i', categoryId: 'tasks',
        createdAt: clock.add(Duration(seconds: i)))));
    await store.onResume();
    final expected = {for (var i = 0; i < 500; i++) 'load_$i': false};
    final random = Random(7419);
    for (var batch = 0; batch < 6; batch++) {
      for (var j = 0; j < 100; j++) {
        final id = 'load_${random.nextInt(500)}';
        final value = !expected[id]!;
        expected[id] = value;
        bridge.actions.add({'id': 'evt-$batch-$j', 'kind': 'done', 'taskId': id, 'done': value});
      }
      // First publication in each batch cannot clear the native journal.
      bridge.failAck = true;
      await Future.wait(List.generate(4, (i) =>
          store.addTask(title: 'User addition $batch-$i', categoryId: 'tasks')));
      expect(bridge.actions, isNotEmpty);
      expect({for (final t in store.tasks.where((t) => t.id.startsWith('load_')))
        t.id: t.isDone}, expected);
      bridge.failAck = false;
      await store.checkNativeChanges();
      expect(bridge.actions, isEmpty);
      if (batch.isOdd) {
        await db.close();
        db = PlannerDb(path: path);
        store = make();
        await store.init();
        expect(store.ready, isTrue);
        expect({for (final t in store.tasks.where((t) => t.id.startsWith('load_')))
          t.id: t.isDone}, expected);
      }
    }
    final ids = store.tasks.map((t) => t.id).toSet();
    expect(store.tasks, hasLength(535)); // 11 seeds + 500 + 24 additions
    expect(ids, hasLength(535));
    expect(store.tasks.where((t) => t.title.startsWith('User addition ')), hasLength(24));
    final snapshot = WidgetSyncBridge.parse(bridge.stored!)!;
    expect(snapshot.tasks, hasLength(535));
    expect({for (final t in snapshot.tasks.where((t) => t.id.startsWith('load_')))
      t.id: t.isDone}, expected);
    expect(jsonDecode(bridge.stored!)['nativeJournalVersion'], 1);
    await db.close();
    print('STRESS verified 600 native actions, 24 concurrent app writes, 3 on-disk DB reopens');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
