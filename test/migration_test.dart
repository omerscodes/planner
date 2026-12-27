import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:planner/db.dart';
import 'package:planner/store.dart';
import 'package:planner/sync_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'store_test.dart' show FakeBridge, FakeReminders, JournalBridge;

const title = 'Duplicate אבג 📝';
const reminder = '2027-02-03T08:45:00Z';
const due = '2027-02-03';

/// Historical schemas reconstructed from the application's additive DDL, not
/// claims that binaries for those versions are available.
Future<void> fixture(String path, int version) async {
  final db = await openDatabase(path, version: version, singleInstance: false,
      onCreate: (d, v) async {
    await d.execute('CREATE TABLE categories(id TEXT PRIMARY KEY, title TEXT NOT NULL, '
        'sortOrder INTEGER NOT NULL, isCollapsed INTEGER NOT NULL, isSystemDefault INTEGER NOT NULL'
        '${v >= 3 ? ', iconId TEXT, colorId TEXT, resetHour INTEGER, carryOver INTEGER NOT NULL DEFAULT 1' : ''})');
    await d.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY, title TEXT NOT NULL, '
        'categoryId TEXT NOT NULL, isDone INTEGER NOT NULL, isImportant INTEGER NOT NULL, '
        'hasReminder INTEGER NOT NULL, hasDate INTEGER NOT NULL, tagLabel TEXT, createdAt TEXT NOT NULL'
        '${v >= 2 ? ', dueAt TEXT, reminderAt TEXT' : ''}'
        '${v >= 4 ? ', revision INTEGER NOT NULL DEFAULT 0, updatedAt INTEGER NOT NULL DEFAULT 0' : ''})');
    await d.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
    for (final (i, id) in ['important', 'daily', 'tasks', 'custom'].indexed) {
      await d.insert('categories', {
        'id': id, 'title': 'Saved $id', 'sortOrder': i,
        'isCollapsed': i == 3 ? 1 : 0, 'isSystemDefault': i == 3 ? 0 : 1,
        if (v >= 3) ...{
          'iconId': 'folder', 'colorId': 'blue',
          'resetHour': id == 'daily' ? 4 : null, 'carryOver': 0,
        },
      });
    }
    for (var i = 0; i < 3; i++) {
      await d.insert('tasks', {
        'id': 'saved-$i', 'title': title, 'categoryId': 'custom',
        'isDone': i == 2 ? 1 : 0, 'isImportant': i == 0 ? 1 : 0,
        'hasReminder': i == 0 ? 1 : 0, 'hasDate': i == 0 ? 1 : 0,
        'tagLabel': 'עברית', 'createdAt': '2026-11-01T00:00:00Z',
        if (v >= 2) ...{'dueAt': i == 0 ? due : null, 'reminderAt': i == 0 ? reminder : null},
        if (v >= 4) ...{'revision': i + 8, 'updatedAt': 1793491200000 + i},
      });
    }
    for (final entry in {
      'seeded': '1', 'themeMode': 'dark', 'hideTaskTitles': '1',
      'accent': 'violet', 'lockScreen': '0', 'currentPage': '1',
      'text_appTitle': 'My planner', 'lastReset_daily': '2026-11-22',
      'extensionPreference': 'retain me',
    }.entries) {
      await d.insert('meta', {'key': entry.key, 'value': entry.value});
    }
  });
  await db.close();
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  late Directory dir;
  late String path;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('planner-migration-');
    path = '${dir.path}/planner.db';
  });
  tearDown(() async => dir.delete(recursive: true));
  Future<Database> raw() => openDatabase(path, singleInstance: false);

  for (final version in [1, 2, 3, 4]) {
    test('schema $version to 4 retains IDs, fields, settings and revisions after reopen', () async {
      await fixture(path, version);
      final db = PlannerDb(path: path);
      final saved = await db.tasks();
      expect(saved.map((t) => t.id), ['saved-0', 'saved-1', 'saved-2']);
      expect(saved.map((t) => t.title), everyElement(title));
      expect(saved.last.isDone, isTrue);
      expect(saved.first.toRow()['dueAt'], version >= 2 ? due : null);
      expect(saved.first.toRow()['reminderAt'], version >= 2 ? reminder : null);
      expect(saved.first.tagLabel, 'עברית');
      expect(saved.first.revision, version >= 4 ? 8 : 0);
      expect(saved.first.updatedAtMs, version >= 4 ? 1793491200000 : 0);
      final categories = await db.categories();
      expect(categories.map((c) => c.id), ['important', 'daily', 'tasks', 'custom']);
      expect(categories[1].resetHour, version >= 3 ? 4 : 6);
      expect(categories.last.isCollapsed, isTrue);
      expect(categories.last.carryOver, version < 3);
      expect(categories.last.colorId, version >= 3 ? 'blue' : null);
      expect(await db.getMeta('extensionPreference'), 'retain me');
      expect(await db.getMeta('hideTaskTitles'), '1');
      await db.checkpoint();
      await db.close();
      final reopened = PlannerDb(path: path);
      expect((await reopened.tasks()).map((t) => t.toRow()), saved.map((t) => t.toRow()));
      expect((await reopened.categories()).map((c) => c.toRow()), categories.map((c) => c.toRow()));
      await reopened.close();
      final disk = await raw();
      expect(await disk.getVersion(), 4);
      expect(await disk.query('meta', where: 'key = ?', whereArgs: ['themeMode']),
          [{'key': 'themeMode', 'value': 'dark'}]);
      await disk.close();
    });
  }

  test('interrupted DDL migration rolls back and can retry without losing tasks', () async {
    await fixture(path, 1);
    var disk = await raw();
    await disk.execute("CREATE TRIGGER migrate_abort BEFORE UPDATE ON categories "
        "BEGIN SELECT RAISE(ABORT, 'fixture interruption'); END");
    final before = await disk.query('tasks');
    await disk.close();
    final db = PlannerDb(path: path);
    await expectLater(db.tasks(), throwsA(anything));
    disk = await raw();
    expect(await disk.getVersion(), 1);
    expect(await disk.query('tasks'), before);
    expect((await disk.rawQuery('PRAGMA table_info(categories)')).map((r) => r['name']),
        isNot(contains('iconId')));
    expect((await disk.rawQuery('PRAGMA table_info(tasks)')).map((r) => r['name']),
        isNot(contains('dueAt')));
    await disk.execute('DROP TRIGGER migrate_abort');
    await disk.close();
    expect(await db.tasks(), hasLength(3));
    expect(db.quarantinedAs, isNull);
    await db.close();
  });

  for (final version in [4, 5]) {
    test('unexpected schema at version $version is not reset or downgraded', () async {
      await fixture(path, version);
      var disk = await raw();
      await disk.execute('ALTER TABLE tasks ADD COLUMN futureField TEXT');
      await disk.update('tasks', {'futureField': 'retain'}, where: 'id = ?', whereArgs: ['saved-0']);
      await disk.close();
      final db = PlannerDb(path: path);
      await expectLater(db.tasks(), throwsA(anything));
      expect(db.quarantinedAs, isNull);
      disk = await raw();
      expect(await disk.getVersion(), version);
      expect((await disk.query('tasks', where: 'id = ?', whereArgs: ['saved-0'])).single['futureField'], 'retain');
      expect(await disk.query('tasks'), hasLength(3));
      await disk.close();
    });
  }

  test('legacy backup gets historical migration defaults; future slot is preserved', () async {
    await fixture(path, 1);
    final disk = await raw();
    final legacy = jsonEncode({
      'format': 1, 'generation': 3,
      'categories': await disk.query('categories'), 'tasks': await disk.query('tasks'),
      'meta': await disk.query('meta'),
    });
    await disk.close();
    await File(path).delete();
    final old = File('$path.backup.1.json');
    final next = File('$path.backup.0.json');
    await old.writeAsString(legacy);
    const future = '{"format":3,"generation":4,"payload":"future data"}';
    await next.writeAsString(future);
    final db = PlannerDb(path: path);
    await expectLater(db.tasks(), throwsA(isA<UnsupportedPlannerFormat>()));
    expect(await next.readAsString(), future);
    expect(await old.readAsString(), legacy);
    // Simulate restoring the supported backup only, without deleting it.
    await next.rename('$path.future-preserved');
    expect(await db.tasks(), hasLength(3));
    expect(db.restoredFromBackup, isTrue);
    expect((await db.categories()).firstWhere((c) => c.id == 'daily').resetHour, 6);
    expect((await db.categories()).firstWhere((c) => c.id == 'custom').iconId, 'folder');
    await db.checkpoint();
    // A newer slot must not be replaced, even if it appears while SQLite is open.
    await next.writeAsString(future);
    await expectLater(db.checkpoint(), throwsA(isA<UnsupportedPlannerFormat>()));
    expect(await next.readAsString(), future);
    expect(await db.tasks(), hasLength(3));
    await db.close();
  });

  test('metadata-only database is not first-run seeded or replaced from backup', () async {
    await fixture(path, 4);
    final db = PlannerDb(path: path);
    await db.checkpoint();
    await db.close();
    final disk = await raw();
    await disk.delete('tasks');
    await disk.delete('categories');
    await disk.delete('meta', where: 'key = ?', whereArgs: ['seeded']);
    await disk.close();
    final store = PlannerStore(db: db, bridge: FakeBridge(), reminders: FakeReminders(),
        now: () => DateTime(2026, 11, 22, 10));
    await store.init();
    expect(store.ready, isTrue, reason: store.initError);
    expect(store.tasks, isEmpty);
    expect(store.hideTaskTitles, isTrue);
    expect(db.restoredFromBackup, isFalse);
    expect(await db.getMeta('extensionPreference'), 'retain me');
    store.dispose();
    await db.close();
  });

  for (final marker in ['schemaVersion', 'nativeJournalVersion']) {
    test('future $marker blocks startup without republishing or mutating tasks', () async {
      await fixture(path, 4);
      final db = PlannerDb(path: path);
      final before = (await db.tasks()).map((t) => t.toRow()).toList();
      final bridge = FakeBridge();
      final snapshot = jsonDecode(WidgetSyncBridge.encode(updatedAt: DateTime.utc(2026),
          currentPage: 0, categories: await db.categories(), tasks: await db.tasks()))
          as Map<String, dynamic>;
      snapshot[marker] = 99;
      final future = bridge.stored = jsonEncode(snapshot);
      final store = PlannerStore(db: db, bridge: bridge, reminders: FakeReminders());
      await store.init();
      expect(store.ready, isFalse);
      expect(store.initError, contains('compatible Planner version'));
      expect(bridge.stored, future);
      expect((await db.tasks()).map((t) => t.toRow()), before);
      expect(WidgetSyncBridge.parse(future), isNull);
      store.dispose();
      await db.close();
    });
  }

  test('legacy snapshot and journal actions survive migration and are applied once', () async {
    await fixture(path, 2);
    final db = PlannerDb(path: path);
    final bridge = JournalBridge();
    final tasks = await db.tasks();
    bridge.stored = WidgetSyncBridge.encode(updatedAt: DateTime.utc(2026),
        currentPage: 1, categories: await db.categories(),
        tasks: [for (final t in tasks) t.id == 'saved-1' ? t.copyWith(isDone: true) : t]);
    bridge.actions.add({'id': 'legacy-pending', 'kind': 'done', 'taskId': 'saved-2', 'done': false});
    PlannerStore open() => PlannerStore(db: db, bridge: bridge, reminders: FakeReminders(),
        now: () => DateTime(2026, 11, 22, 10));
    var store = open();
    await store.init();
    expect(store.ready, isTrue, reason: store.initError);
    expect(store.tasks.firstWhere((t) => t.id == 'saved-1').isDone, isTrue);
    expect(store.tasks.firstWhere((t) => t.id == 'saved-2').isDone, isFalse);
    expect(bridge.actions, isEmpty);
    final rows = (await db.tasks()).map((t) => t.toRow()).toList();
    store.dispose();
    await db.close();
    store = open();
    await store.init();
    expect(store.ready, isTrue, reason: store.initError);
    expect((await db.tasks()).map((t) => t.toRow()), rows);
    store.dispose();
    await db.close();
  });
}
