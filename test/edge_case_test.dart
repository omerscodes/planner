import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:planner/db.dart';
import 'package:planner/models.dart';
import 'package:planner/store.dart';
import 'package:planner/sync_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'store_test.dart' show FakeBridge, FakeReminders, JournalBridge;

class ReloadFaultDb extends PlannerDb {
  ReloadFaultDb() : super(path: inMemoryDatabasePath);

  bool interruptAfterSave = false;
  int failedReads = 0;

  @override
  Future<void> saveTasks(List<Task> list, {bool keepStamps = false}) async {
    await super.saveTasks(list, keepStamps: keepStamps);
    if (interruptAfterSave) {
      interruptAfterSave = false;
      failedReads = 2;
    }
  }

  @override
  Future<List<Task>> tasks() async {
    if (failedReads > 0) {
      failedReads--;
      throw StateError('Injected reload interruption after SQLite commit');
    }
    return super.tasks();
  }
}

Map<String, dynamic> done(String id, String task, bool value) =>
    {'id': id, 'kind': 'done', 'taskId': task, 'done': value};

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late DateTime clock;
  setUp(() => clock = DateTime(2026, 12, 25, 10));

  Future<PlannerStore> opened(PlannerDb db, WidgetSyncBridge bridge) async {
    final store = PlannerStore(
      db: db, bridge: bridge, reminders: FakeReminders(), now: () => clock,
    );
    await store.init();
    expect(store.ready, isTrue, reason: store.initError);
    addTearDown(store.dispose);
    return store;
  }

  test('empty SQLite task lists stay empty, including after restart and clear', () async {
    final dir = await Directory.systemTemp.createTemp('planner_empty');
    addTearDown(() => dir.delete(recursive: true));
    var db = PlannerDb(path: '${dir.path}/planner.db');
    addTearDown(() => db.close());
    final bridge = JournalBridge();
    var store = await opened(db, bridge);
    await db.transaction((txn) async {
      for (final t in await txn.tasks()) {
        await txn.deleteTask(t.id);
      }
    });
    await store.onResume();
    await store.clearCompleted();
    expect(store.tasks, isEmpty);
    expect(store.openIn('tasks'), isEmpty);
    expect(store.completed, isEmpty);
    expect(WidgetSyncBridge.parse(bridge.stored!)!.tasks, isEmpty);
    await db.close();
    db = PlannerDb(path: '${dir.path}/planner.db');
    store = await opened(db, bridge);
    expect(store.tasks, isEmpty);
    expect(store.categories, hasLength(3));
    expect(await db.getMeta('seeded'), '1');
  });

  test('field delimiters, null versus text tags and duplicate names never collide', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    final store = await opened(db, JournalBridge());
    await Future.wait([
      store.addTask(title: 'a|false|null|null|x', categoryId: 'tasks', tag: 'y'),
      store.addTask(title: 'a', categoryId: 'tasks', tag: 'x|false|null|null|y'),
      store.addTask(title: 'Same name', categoryId: 'tasks'),
      store.addTask(title: 'Same name', categoryId: 'tasks', tag: 'null'),
    ]);
    expect(store.tasks, hasLength(15));
    expect(store.tasks.where((t) => t.title == 'Same name'), hasLength(2));
    clock = clock.add(const Duration(seconds: 2));
    await store.addTask(title: 'Same name', categoryId: 'tasks', tag: 'null');
    expect(store.tasks.where((t) => t.title == 'Same name'), hasLength(3));
    expect(store.tasks.map((t) => t.id).toSet(), hasLength(16));
  });

  test('invalid input rejects without changing tasks or poisoning queued writes', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    final bridge = JournalBridge();
    final store = await opened(db, bridge);
    final before = {for (final t in store.tasks) t.id: t.toRow()};
    final whitespace = store.addTask(title: ' \t\n ', categoryId: 'tasks');
    final badList = store.addTask(title: 'Invalid list', categoryId: 'does-not-exist');
    final after = store.addTask(title: 'Valid after error', categoryId: 'tasks');
    await Future.wait([
      expectLater(whitespace, throwsArgumentError),
      expectLater(badList, throwsArgumentError),
      after,
    ]);
    await expectLater(store.updateTask('t_seed_1', title: '', categoryId: 'tasks'),
        throwsArgumentError);
    expect(store.tasks, hasLength(12));
    expect({for (final t in store.tasks.where((t) => before.containsKey(t.id))) t.id: t.toRow()},
        before);
    expect(store.tasks.singleWhere((t) => t.title == 'Valid after error').categoryId, 'tasks');
    expect(WidgetSyncBridge.parse(bridge.stored!)!.tasks, hasLength(12));
  });

  test('edit and toggle queued before swipe survive delete and undo in order', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    final bridge = JournalBridge();
    final store = await opened(db, bridge);
    final edit = store.updateTask('t_seed_7',
        title: 'Edited before delete', categoryId: 'tasks', tag: 'Keep');
    final toggle = store.toggleTask('t_seed_7');
    final removal = store.deleteTask('t_seed_7');
    expect(store.tasks.any((t) => t.id == 't_seed_7'), isFalse);
    await edit;
    await toggle;
    final deleted = (await removal)!;
    expect(deleted.title, 'Edited before delete');
    expect(deleted.isDone, isTrue);
    expect(deleted.tagLabel, 'Keep');
    await store.restoreTask(deleted);
    await store.restoreTask(deleted);
    expect(store.tasks.where((t) => t.id == deleted.id), hasLength(1));
    expect(store.tasks.singleWhere((t) => t.id == deleted.id).isDone, isTrue);
  });

  test('invalid reset marker initializes without losing task state and resets next day', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    final store = await opened(db, JournalBridge());
    await store.toggleTask('t_seed_3');
    for (final invalid in ['null', '2026-02-30', 'zzzzzzzzzz']) {
      await db.setMeta('lastReset_daily', invalid);
      await store.checkDailyReset();
      expect(await db.getMeta('lastReset_daily'), '2026-12-25');
      expect(store.tasks.singleWhere((t) => t.id == 't_seed_3').isDone, isTrue);
    }
    clock = DateTime(2026, 12, 26, 5, 59);
    await store.checkDailyReset();
    expect(store.tasks.singleWhere((t) => t.id == 't_seed_3').isDone, isTrue);
    clock = DateTime(2026, 12, 26, 6);
    await store.checkDailyReset();
    expect(store.tasks.singleWhere((t) => t.id == 't_seed_3').isDone, isFalse);
    await store.toggleTask('t_seed_3');
    clock = DateTime(2026, 12, 25, 6); // rollback / westward date change
    await store.onResume();
    expect(store.tasks.singleWhere((t) => t.id == 't_seed_3').isDone, isTrue);
  });

  test('calendar due day and reminder instant round trip independently of local zone', () {
    // CI also runs this exact test in UTC+14 and a negative UTC offset.
    final zone = Platform.environment['TZ'];
    if (zone == 'Pacific/Kiritimati') expect(clock.timeZoneOffset.inHours, 14);
    if (zone == 'America/Los_Angeles') expect(clock.timeZoneOffset.inHours, -8);
    final instant = DateTime.utc(2026, 12, 1, 0, 15);
    final original = Task(id: 'date', title: 'Calendar not instant', categoryId: 'tasks',
        createdAt: instant, hasDate: true, hasReminder: true,
        dueDate: DateTime(2026, 12, 1), reminderAt: instant);
    final row = original.toRow();
    expect(row['dueAt'], '2026-12-01');
    expect(row['reminderAt'], instant.toIso8601String());
    final loaded = Task.fromRow(row);
    expect(loaded.dueDate, DateTime(2026, 12, 1));
    expect(loaded.reminderAt!.isAtSameMomentAs(instant), isTrue);
    final legacy = Task.fromRow({...row, 'dueAt': instant.toIso8601String()});
    expect(legacy.dueDate, instant.toLocal());
    expect(legacy.copyWith(isDone: true).toRow()['dueAt'], instant.toIso8601String());
    expect(legacy.copyWith(dueDate: DateTime(2026, 12, 2)).toRow()['dueAt'], '2026-12-02');
    print('EDGE date zone=${clock.timeZoneName} offset=${clock.timeZoneOffset}');
  });

  test('malformed dates preserve the row and raw values instead of blocking startup', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    final bridge = JournalBridge();
    final first = await opened(db, bridge);
    final row = Task(id: 'damaged-date', title: 'Do not lose Hebrew שלום 👩‍💻',
        categoryId: 'tasks', createdAt: DateTime.utc(2026), hasDate: true,
        hasReminder: true, storedCreated: 'unreadable created',
        storedDue: '2026-02-30', storedReminder: 'bad reminder');
    await db.saveTasks([row]);
    final second = await opened(db, bridge);
    expect(second.tasks, hasLength(first.tasks.length + 1));
    final recovered = second.tasks.singleWhere((t) => t.id == row.id);
    expect(recovered.title, row.title);
    expect(recovered.hasUnreadableDates, isTrue);
    expect(recovered.dueDate, isNull);
    expect(recovered.reminderAt, isNull);
    expect(recovered.hasReminder, isFalse);
    expect(second.recoveries, contains('task dates'));
    await second.toggleTask(row.id);
    final saved = (await db.tasks()).singleWhere((t) => t.id == row.id).toRow();
    expect(saved['createdAt'], 'unreadable created');
    expect(saved['dueAt'], '2026-02-30');
    expect(saved['reminderAt'], 'bad reminder');
    expect(saved['isDone'], 1);
  });

  test('duplicate IDs in legacy snapshot fail closed, canonical tasks unchanged', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    final bridge = FakeBridge();
    final store = await opened(db, bridge);
    final state = jsonDecode(bridge.stored!) as Map<String, dynamic>;
    final rows = state['tasks'] as List;
    rows.add({...rows.first as Map<String, dynamic>, 'isDone': true, 'revision': 999});
    bridge.stored = jsonEncode(state);
    expect(WidgetSyncBridge.parse(bridge.stored!), isNull);
    await store.onResume();
    expect(store.tasks, hasLength(11));
    expect(store.tasks.every((t) => !t.isDone), isTrue);
    expect(WidgetSyncBridge.parse(bridge.stored!)!.tasks, hasLength(11));
  });

  test('post-commit reload interruption does not tell caller to submit a duplicate', () async {
    final db = ReloadFaultDb();
    addTearDown(db.close);
    final bridge = JournalBridge();
    final store = await opened(db, bridge);
    db.interruptAfterSave = true;
    await store.addTask(title: 'Committed despite interruption', categoryId: 'tasks');
    expect(store.operationError, contains('Saved locally'));
    expect((await db.tasks()).where((t) => t.title == 'Committed despite interruption'), hasLength(1));
    await store.checkNativeChanges();
    expect(store.tasks.where((t) => t.title == 'Committed despite interruption'), hasLength(1));
    expect(WidgetSyncBridge.parse(bridge.stored!)!.tasks, hasLength(12));
  });

  test('on-disk transaction rollback and interrupted checkpoint preserve exact rows', () async {
    final dir = await Directory.systemTemp.createTemp('planner_rollback');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/planner.db';
    var db = PlannerDb(path: path);
    addTearDown(() => db.close());
    final bridge = JournalBridge();
    final store = await opened(db, bridge);
    final before = {for (final t in store.tasks) t.id: t.toRow()};
    await expectLater(db.transaction((txn) async {
      await txn.deleteTask('t_seed_1');
      await txn.saveTasks([Task(id: 'phantom', title: 'Interrupted', categoryId: 'tasks',
          createdAt: clock)]);
      throw StateError('Simulated transaction interruption');
    }), throwsStateError);
    await db.close();
    // An interrupted tempfile write must never replace a completed slot.
    await File('$path.backup.0.json.tmp').writeAsString('partial content', flush: true);
    db = PlannerDb(path: path);
    expect({for (final t in await db.tasks()) t.id: t.toRow()}, before);
    await db.checkpoint();
    expect({for (final t in await db.tasks()) t.id: t.toRow()}, before);
  });

  test('SIGKILL of a real SQLite writer rolls back an uncommitted on-disk transaction', () async {
    final dir = await Directory.systemTemp.createTemp('planner_sigkill');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/planner.db';
    var db = PlannerDb(path: path);
    addTearDown(() => db.close());
    final store = await opened(db, JournalBridge());
    final before = {for (final t in store.tasks) t.id: t.toRow()};
    await db.close();
    // Use an independent OS process on the actual Planner database format.
    // No production data, and no deliberate process kill on a personal device.
    final writer = await Process.start('python3', ['-u', '-c', '''
import sqlite3, sys, time
c = sqlite3.connect(sys.argv[1])
c.execute("PRAGMA journal_mode=WAL")
c.execute("PRAGMA cache_size=5")
c.execute("BEGIN IMMEDIATE")
c.execute("DELETE FROM tasks WHERE id='t_seed_1'")
c.execute("UPDATE tasks SET title=title || ? ", ("x" * 100000,))
print("transaction-open", flush=True)
time.sleep(60)
''', path]);
    final errors = writer.stderr.transform(utf8.decoder).join();
    try {
      final ready = await writer.stdout.transform(utf8.decoder)
          .transform(const LineSplitter()).first.timeout(const Duration(seconds: 15));
      expect(ready, 'transaction-open');
      expect(writer.kill(ProcessSignal.sigkill), isTrue);
      expect(await writer.exitCode.timeout(const Duration(seconds: 15)), isNot(0));
    } finally {
      writer.kill(ProcessSignal.sigkill);
      await writer.exitCode;
    }
    expect(await errors, isEmpty);
    db = PlannerDb(path: path);
    expect({for (final t in await db.tasks()) t.id: t.toRow()}, before);
    expect(db.quarantinedAs, isNull);
    expect(db.restoredFromBackup, isFalse);
    print('EDGE OS process SIGKILL with WAL transaction open: exact rows preserved');
  }, skip: !Platform.isLinux);

  test('5000 tasks, 1200 native actions, conflicting app changes, restart and backup recovery', () async {
    final dir = await Directory.systemTemp.createTemp('planner_extreme');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/planner.db';
    var db = PlannerDb(path: path);
    addTearDown(() => db.close());
    final bridge = JournalBridge();
    var store = await opened(db, bridge);
    final special = 'שלום 👩‍💻 é "quote" | \\ newline\n小事';
    final longTitle = List.filled(1500, special).join();
    await db.saveTasks(List.generate(5000, (i) => Task(
      id: 'edge_$i', title: i == 0 ? longTitle : 'Duplicate name #${i % 5}',
      tagLabel: i == 0 ? special : null, categoryId: 'tasks',
      createdAt: DateTime.utc(2026).add(Duration(seconds: i)),
    )));
    await store.onResume();
    final expected = {for (var i = 0; i < 5000; i++) 'edge_$i': false};
    final random = Random(20261225);
    for (var i = 0; i < 1200; i++) {
      final id = 'edge_${random.nextInt(5000)}';
      expected[id] = !expected[id]!;
      bridge.actions.add(done('edge-native-$i', id, expected[id]!));
    }
    bridge.failAck = true;
    await store.updateTask('edge_1', title: 'Edited by app', categoryId: 'tasks');
    expected['edge_1'] = !expected['edge_1']!;
    await store.toggleTask('edge_1');
    bridge.duringWrite = () => bridge.actions.addAll([
      done('late-delete', 'edge_2', true),
      done('late-completion', 'edge_1', true),
    ]);
    await store.deleteTask('edge_2');
    expected.remove('edge_2');
    expected['edge_1'] = true;
    bridge.failAck = false;
    await store.checkNativeChanges();
    expect(bridge.actions, isEmpty);
    expect(store.tasks, hasLength(5010));
    expect({for (final t in store.tasks.where((t) => t.id.startsWith('edge_'))) t.id: t.isDone}, expected);
    expect(store.tasks.singleWhere((t) => t.id == 'edge_0').title, longTitle);
    expect(store.tasks.singleWhere((t) => t.id == 'edge_0').tagLabel, special);
    expect(store.tasks.singleWhere((t) => t.id == 'edge_1').title, 'Edited by app');
    final before = {for (final t in store.tasks) t.id: t.toRow()};
    expect(WidgetSyncBridge.parse(bridge.stored!)!.tasks, hasLength(5010));
    await db.close();
    db = PlannerDb(path: path);
    store = await opened(db, bridge);
    expect({for (final t in store.tasks) t.id: t.toRow()}, before);
    await db.close();
    await File(path).writeAsBytes(List.generate(4096, (i) => (i * 7 + 3) % 251), flush: true);
    db = PlannerDb(path: path);
    store = await opened(db, bridge);
    expect(db.restoredFromBackup, isTrue);
    expect({for (final t in store.tasks) t.id: t.toRow()}, before);
    print('EDGE 5000 tasks; 1202 journal operations; 5010 exact rows recovered');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
