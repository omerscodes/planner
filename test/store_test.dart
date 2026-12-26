import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:planner/db.dart';
import 'package:planner/models.dart';
import 'package:planner/reminders.dart';
import 'package:planner/store.dart';
import 'package:planner/sync_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// In-memory stand-in for the App Group / SharedPreferences snapshot.
class FakeBridge extends WidgetSyncBridge {
  String? stored;

  @override
  bool get usesNativeJournal => false;

  @override
  Future<void> init() async {}

  @override
  Future<void> write(String json) async {
    stored = json;
  }

  @override
  Future<String?> read() async => stored;
}

/// Stand-in for Android's persistent journal (it never edits the snapshot).
class JournalBridge extends FakeBridge {
  @override
  bool get usesNativeJournal => true;
  bool failRead = false;
  final actions = <Map<String, dynamic>>[];
  bool failAck = false;
  bool failWrite = false;
  bool preparedPrivacy = false;
  bool failPrivacyGuard = false;

  @override
  Future<void> preparePrivateSurfaces() async {
    if (failPrivacyGuard) throw StateError('Privacy guard interrupted');
    preparedPrivacy = true;
  }
  void Function()? duringWrite;

  @override
  Future<List<Map<String, dynamic>>> readNativeActions() async {
    if (failRead) throw StateError('journal unavailable');
    return actions.map((a) => Map<String, dynamic>.from(a)).toList();
  }

  @override
  Future<void> acknowledgeNativeActions(List<String> ids) async {
    if (failAck) throw StateError('ack interrupted');
    actions.removeWhere((a) => ids.contains(a['id']));
  }

  @override
  Future<void> write(String json) async {
    if (failWrite) throw StateError('snapshot unavailable');
    final hook = duringWrite;
    duringWrite = null;
    hook?.call();
    await super.write(json);
  }
}

/// A database that always fails, to check the startup error path.
class BrokenDb extends PlannerDb {
  @override
  Future<String?> getMeta(String key) => throw StateError('boom');
}

/// Records native reminder calls instead of using the platform channel.
class FakeReminders extends ReminderBridge {
  final scheduled = <String>[];
  final cancelled = <String>[];
  final lastTitle = <String, String>{}; // text each reminder was last given
  void Function(String id)? onSchedule;
  bool failSchedule = false;

  @override
  Future<void> schedule(String id, DateTime at, String title) async {
    if (failSchedule) throw StateError('schedule unavailable');
    onSchedule?.call(id);
    scheduled.add(id);
    lastTitle[id] = title;
  }

  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
  }
}

/// Parks the next snapshot write until the test lets it go, so a mutation can
/// be held half-way through while another one is queued behind it.
class GateBridge extends FakeBridge {
  Completer<void>? gate;
  final parked = Completer<void>();

  @override
  Future<void> write(String json) async {
    final g = gate;
    if (g != null) {
      gate = null;
      if (!parked.isCompleted) parked.complete();
      await g.future;
    }
    stored = json;
  }
}

/// Lets a test change the shared snapshot at the moment the store reads it.
class HookBridge extends FakeBridge {
  int skip = 0;
  void Function()? beforeRead;

  @override
  Future<String?> read() async {
    if (skip > 0) {
      skip--;
    } else {
      final h = beforeRead;
      beforeRead = null;
      h?.call();
    }
    return stored;
  }
}

/// Runs the transaction body, then fails once on request, to check rollback.
class FailingDb extends PlannerDb {
  FailingDb() : super(path: inMemoryDatabasePath);
  bool failNext = false;
  String failMessage = 'boom';

  @override
  Future<T> transaction<T>(Future<T> Function(PlannerTxn txn) action) =>
      super.transaction((txn) async {
        final result = await action(txn);
        if (failNext) {
          failNext = false;
          throw StateError(failMessage);
        }
        return result;
      });
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late FakeBridge bridge;
  late FakeReminders reminders;
  late DateTime clock;

  Future<PlannerStore> newStore() async {
    bridge = FakeBridge();
    reminders = FakeReminders();
    clock = DateTime(2026, 11, 22, 10); // local time, after the 06:00 reset
    final store = PlannerStore(
      db: PlannerDb(path: inMemoryDatabasePath),
      bridge: bridge,
      reminders: reminders,
      now: () => clock,
    );
    await store.init();
    return store;
  }

  Task task(PlannerStore s, String id) => s.tasks.firstWhere((t) => t.id == id);

  group('first run and contract', () {
    test('seeds 3 built-in categories and sample tasks once', () async {
      final s = await newStore();
      expect(s.categories.map((c) => c.id), ['important', 'daily', 'tasks']);
      expect(s.openIn('important'), hasLength(2));
      expect(s.openIn('daily'), hasLength(4));
      expect(s.openIn('tasks'), hasLength(5));
    });

    test('core task operations and lock-card preference do not request notification permission', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('com.planner.app/lockscreen');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'requestNotifications' ? false : true;
      });
      try {
        final s = await newStore();
        await s.finishStarterGuide(removeExamples: true);
        await s.setLockScreen(true);
        await s.addTask(title: 'Offline task', categoryId: 'tasks',
            reminderAt: clock.add(const Duration(hours: 1)));
        final id = s.tasks.single.id;
        await s.toggleTask(id);
        await s.toggleTask(id);
        expect(s.tasks.single.title, 'Offline task');
        expect(s.tasks.single.reminderAt, isNotNull);
        final startCalls = calls.where((c) => c.method == 'start');
        expect(startCalls, isNotEmpty);
        expect(startCalls.every((c) => c.arguments['requestPermission'] == false), isTrue);
        expect(calls.where((c) => c.method == 'requestNotifications'), isEmpty);
        await s.requestNotifications();
        expect(calls.where((c) => c.method == 'requestNotifications'), hasLength(1));
        expect(s.tasks.single.id, id);
        await s.setLockScreen(false);
        expect(s.lockScreen, isFalse);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    test('starter cleanup preserves edited, completed and personally added tasks', () async {
      final s = await newStore();
      expect(s.showStarterGuide, isTrue);
      await s.updateTask('t_seed_1', title: 'My own project', categoryId: 'important');
      await s.toggleTask('t_seed_2');
      await s.addTask(title: 'My real task', categoryId: 'tasks');
      await s.finishStarterGuide(removeExamples: true);
      expect(s.showStarterGuide, isFalse);
      expect(s.tasks.map((t) => t.title), unorderedEquals([
        'My own project', 'Call the dentist', 'My real task',
      ]));
      await s.finishStarterGuide(removeExamples: true);
      expect(s.tasks, hasLength(3));
    });

    test('keeping examples only dismisses guidance, not tasks', () async {
      final s = await newStore();
      await s.finishStarterGuide(removeExamples: false);
      expect(s.showStarterGuide, isFalse);
      expect(s.tasks, hasLength(11));
    });

    test('bulk clear affects only confirmed IDs still completed and non-recurring', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_1');
      await s.toggleTask('t_seed_3');
      await s.toggleTask('t_seed_7');
      final confirmed = {'t_seed_1', 't_seed_3', 't_seed_7'};
      await s.toggleTask('t_seed_7'); // restored while confirmation open
      await s.toggleTask('t_seed_2'); // completed after confirmation opened
      await s.clearCompleted(taskIds: confirmed);
      expect(s.tasks.any((t) => t.id == 't_seed_1'), isFalse);
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(task(s, 't_seed_7').isDone, isFalse);
      expect(task(s, 't_seed_2').isDone, isTrue);
    });

    test('published snapshot follows the canonical JSON contract', () async {
      final s = await newStore();
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      expect(m.keys, containsAll(['updatedAt', 'currentPage', 'categories', 'tasks']));
      expect(m['updatedAt'], matches(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$')));
      expect((m['tasks'] as List), hasLength(s.tasks.length));
      final t = (m['tasks'] as List).first as Map<String, dynamic>;
      expect(t.keys, containsAll([
        'id', 'title', 'categoryId', 'isDone', 'isImportant',
        'hasReminder', 'hasDate', 'tagLabel', 'createdAt',
      ]));
    });

    test('parses the example snapshot from the spec', () {
      const raw = '''
{"updatedAt":"2026-11-22T15:42:00Z","currentPage":0,
 "categories":[{"id":"important","title":"Important Tasks","sortOrder":0,"isCollapsed":false,"isSystemDefault":true}],
 "tasks":[{"id":"t_1","title":"Submit project proposal","categoryId":"important","isDone":false,
  "isImportant":true,"hasReminder":false,"hasDate":true,"tagLabel":null,"createdAt":"2026-11-22T08:00:00Z"}]}''';
      final snap = WidgetSyncBridge.parse(raw)!;
      expect(snap.tasks.single.tagLabel, isNull);
      expect(snap.categories.single.isSystemDefault, isTrue);
      expect(WidgetSyncBridge.parse('not json'), isNull);
    });

    test('Task JSON round trip is lossless', () async {
      final s = await newStore();
      final t = task(s, 't_seed_7'); // has a tag
      final back = Task.fromJson(t.toJson());
      expect(back.toJson(), t.toJson());
      expect(back.tagLabel, 'Home');
    });
  });

  group('toggle and sync', () {
    test('toggling moves a task to completed and republishes', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_1');
      expect(task(s, 't_seed_1').isDone, isTrue);
      expect(s.completed.map((t) => t.id), ['t_seed_1']);
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      final t1 = (m['tasks'] as List).firstWhere((t) => t['id'] == 't_seed_1');
      expect(t1['isDone'], isTrue);
    });

    test('merges a widget toggle and page change back on resume', () async {
      final s = await newStore();
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      (m['tasks'] as List).firstWhere((t) => t['id'] == 't_seed_2')['isDone'] = true;
      m['currentPage'] = 2;
      m['updatedAt'] = '2026-11-22T11:00:00Z';
      bridge.stored = jsonEncode(m); // what the widget would write

      await s.onResume();

      expect(task(s, 't_seed_2').isDone, isTrue);
      expect(s.currentPage, 2);
      // A second resume keeps the merged state (no flip-flop).
      await s.onResume();
      expect(task(s, 't_seed_2').isDone, isTrue);
      expect(s.currentPage, 2);
    });

    test('ignores unknown task ids from the snapshot', () async {
      final s = await newStore();
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      (m['tasks'] as List).add({
        'id': 'ghost', 'title': 'x', 'categoryId': 'tasks', 'isDone': true,
        'isImportant': false, 'hasReminder': false, 'hasDate': false,
        'tagLabel': null, 'createdAt': '2026-11-22T08:00:00Z',
      });
      bridge.stored = jsonEncode(m);
      final count = s.tasks.length;
      await s.onResume();
      expect(s.tasks, hasLength(count));
    });
  });

  group('daily reset', () {
    test('does not reset before the reset hour', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_3');
      clock = DateTime(2026, 11, 23, 5); // still "yesterday" for a 06:00 reset
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
    });

    test('resets finished Daily tasks after the reset hour', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_3');
      await s.toggleTask('t_seed_7'); // non-daily stays done
      clock = DateTime(2026, 11, 23, 7);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isFalse);
      expect(task(s, 't_seed_7').isDone, isTrue);
    });

    test('carry over ON keeps unfinished Daily tasks in Daily', () async {
      final s = await newStore();
      clock = DateTime(2026, 11, 23, 7);
      await s.onResume();
      expect(task(s, 't_seed_4').categoryId, 'daily');
    });

    test('carry over OFF moves unfinished Daily tasks to Tasks, never deletes', () async {
      final s = await newStore();
      await s.updateList('daily', title: 'Daily Tasks', resetHour: 6, carryOver: false);
      await s.toggleTask('t_seed_3');
      final total = s.tasks.length;
      clock = DateTime(2026, 11, 23, 7);
      await s.onResume();
      expect(task(s, 't_seed_4').categoryId, 'tasks');
      expect(task(s, 't_seed_3').categoryId, 'daily');
      expect(task(s, 't_seed_3').isDone, isFalse);
      expect(s.tasks, hasLength(total));
    });

    test('changing the reset hour does not trigger a reset by itself', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_3');
      await s.updateList('daily', title: 'Daily Tasks', resetHour: 11); // 10:00 is now "before" the boundary
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
    });
  });

  group('categories and tasks', () {
    test('built-in lists can be renamed and restyled but not deleted', () async {
      final s = await newStore();
      await s.deleteCategory('daily');
      expect(s.categories.map((c) => c.id), contains('daily'));
      await s.updateList('daily',
          title: 'Morning', iconId: 'heart', colorId: 'teal', resetHour: 6);
      final c = s.categories.firstWhere((c) => c.id == 'daily');
      expect(c.title, 'Morning');
      expect(c.iconId, 'heart');
      expect(c.colorId, 'teal');
      expect(c.isSystemDefault, isTrue);
    });

    test('deleting a custom category moves its tasks to Tasks', () async {
      final s = await newStore();
      await s.addCategory('Gym');
      final gym = s.categories.last.id;
      clock = clock.add(const Duration(seconds: 1));
      await s.addTask(title: 'Leg day', categoryId: gym);
      final id = s.tasks.firstWhere((t) => t.title == 'Leg day').id;
      await s.deleteCategory(gym);
      expect(s.categories.any((c) => c.id == gym), isFalse);
      expect(task(s, id).categoryId, 'tasks');
      expect(s.categories.map((c) => c.sortOrder), [0, 1, 2]);
    });

    test('reorder persists sortOrder', () async {
      final s = await newStore();
      await s.reorderCategories(0, 3); // move first to the end
      expect(s.categories.map((c) => c.id), ['daily', 'tasks', 'important']);
    });

    test('editing a task changes title, tag, category and flags', () async {
      final s = await newStore();
      final at = DateTime(2030, 1, 1, 9);
      await s.updateTask('t_seed_7',
          title: 'Buy oat milk', categoryId: 'important', reminderAt: at, tag: null);
      final t = task(s, 't_seed_7');
      expect(t.title, 'Buy oat milk');
      expect(t.categoryId, 'important');
      expect(t.isImportant, isTrue);
      expect(t.hasReminder, isTrue);
      expect(t.reminderAt!.isAtSameMomentAs(at), isTrue);
      expect(t.tagLabel, isNull);
      expect(t.createdAt, task(s, 't_seed_7').createdAt);
    });

    test('collapse toggles and is published', () async {
      final s = await newStore();
      await s.toggleCollapsed('tasks');
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      final c = (m['categories'] as List).firstWhere((c) => c['id'] == 'tasks');
      expect(c['isCollapsed'], isTrue);
    });

    test('delete removes the task immediately and clearCompleted empties the drawer', () async {
      final s = await newStore();
      final f = s.deleteTask('t_seed_11');
      expect(s.tasks.any((t) => t.id == 't_seed_11'), isFalse); // before DB finishes
      await f;
      await s.toggleTask('t_seed_1');
      await s.clearCompleted();
      expect(s.completed, isEmpty);
    });
  });

  group('dates and reminders', () {
    test('due date and reminder persist, but stay out of the shared snapshot', () async {
      final s = await newStore();
      final due = DateTime(2026, 11, 30);
      final at = clock.add(const Duration(days: 1));
      await s.addTask(title: 'Pay rent', categoryId: 'tasks', due: due, reminderAt: at);
      await s.onResume(); // reload everything from SQLite
      final t = s.tasks.firstWhere((t) => t.title == 'Pay rent');
      expect(t.hasDate, isTrue);
      expect(t.hasReminder, isTrue);
      expect(t.dueDate!.isAtSameMomentAs(due), isTrue);
      expect(t.reminderAt!.isAtSameMomentAs(at), isTrue);
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      final j = (m['tasks'] as List).firstWhere((x) => x['title'] == 'Pay rent');
      expect(j.containsKey('dueAt'), isFalse);
      expect(j['hasReminder'], isTrue);
    });

    test('a future reminder is scheduled; a past one is not', () async {
      final s = await newStore();
      await s.addTask(title: 'Later', categoryId: 'tasks', reminderAt: clock.add(const Duration(hours: 2)));
      final later = s.tasks.firstWhere((t) => t.title == 'Later').id;
      expect(reminders.scheduled, contains(later));
      clock = clock.add(const Duration(seconds: 1)); // ids come from the clock
      await s.addTask(title: 'Missed', categoryId: 'tasks', reminderAt: clock.subtract(const Duration(hours: 2)));
      final missed = s.tasks.firstWhere((t) => t.title == 'Missed').id;
      expect(reminders.scheduled, isNot(contains(missed)));
    });

    test('completing cancels the reminder and un-completing restores it', () async {
      final s = await newStore();
      await s.addTask(title: 'Call mum', categoryId: 'tasks', reminderAt: clock.add(const Duration(hours: 3)));
      final id = s.tasks.firstWhere((t) => t.title == 'Call mum').id;
      reminders.scheduled.clear();
      await s.toggleTask(id);
      expect(reminders.cancelled, contains(id));
      expect(reminders.scheduled, isNot(contains(id)));
      await s.toggleTask(id);
      expect(reminders.scheduled, contains(id));
    });

    test('deleting a task cancels its reminder', () async {
      final s = await newStore();
      await s.addTask(title: 'Gone', categoryId: 'tasks', reminderAt: clock.add(const Duration(hours: 1)));
      final id = s.tasks.firstWhere((t) => t.title == 'Gone').id;
      await s.deleteTask(id);
      expect(reminders.cancelled, contains(id));
    });

    test('removing the reminder in the editor cancels it', () async {
      final s = await newStore();
      await s.addTask(title: 'Edit me', categoryId: 'tasks', reminderAt: clock.add(const Duration(hours: 1)));
      final id = s.tasks.firstWhere((t) => t.title == 'Edit me').id;
      await s.updateTask(id, title: 'Edit me', categoryId: 'tasks');
      final t = s.tasks.firstWhere((t) => t.id == id);
      expect(t.reminderAt, isNull);
      expect(t.hasReminder, isFalse);
      expect(reminders.cancelled, contains(id));
    });

    test('a widget-side completion cancels the reminder on resume', () async {
      final s = await newStore();
      await s.addTask(title: 'From widget', categoryId: 'tasks', reminderAt: clock.add(const Duration(hours: 1)));
      final id = s.tasks.firstWhere((t) => t.title == 'From widget').id;
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      (m['tasks'] as List).firstWhere((t) => t['id'] == id)['isDone'] = true;
      bridge.stored = jsonEncode(m);
      await s.onResume();
      expect(s.tasks.firstWhere((t) => t.id == id).isDone, isTrue);
      expect(reminders.cancelled, contains(id));
    });
  });

  group('robustness', () {
    test('a widget completion is not undone by an app edit made before resume', () async {
      final s = await newStore();
      final m = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      (m['tasks'] as List).firstWhere((t) => t['id'] == 't_seed_3')['isDone'] = true;
      bridge.stored = jsonEncode(m); // widget tap while the app was in the background

      clock = clock.add(const Duration(seconds: 1));
      await s.addTask(title: 'Added before resume', categoryId: 'tasks');

      expect(task(s, 't_seed_3').isDone, isTrue);
      final out = jsonDecode(bridge.stored!) as Map<String, dynamic>;
      final republished = (out['tasks'] as List).firstWhere((t) => t['id'] == 't_seed_3');
      expect(republished['isDone'], isTrue);
    });

    test('actions on ids that no longer exist are ignored', () async {
      final s = await newStore();
      final before = s.tasks.length;
      await s.toggleTask('nope');
      await s.updateTask('nope', title: 'x', categoryId: 'tasks');
      await s.toggleCollapsed('nope');
      await s.updateList('nope', title: 'x');
      await s.deleteCategory('nope');
      expect(s.tasks, hasLength(before));
      expect(s.categories, hasLength(3));
    });
  });

  group('settings', () {
    test('theme mode accepts only system, light or dark', () async {
      final s = await newStore();
      expect(s.themeMode, 'system');
      await s.setThemeMode('dark');
      expect(s.themeMode, 'dark');
      await s.setThemeMode('neon');
      expect(s.themeMode, 'dark');
    });
  });

  group('troubleshooting', () {
    test('a startup failure is captured instead of hanging', () async {
      final s = PlannerStore(
        db: BrokenDb(),
        bridge: FakeBridge(),
        reminders: FakeReminders(),
        now: () => DateTime(2026, 11, 22, 10),
      );
      await s.init();
      expect(s.ready, isFalse);
      expect(s.initError, contains('StateError')); // the type, never the message
      expect(s.initError, isNot(contains('boom')));
    });

    test('diagnostics reports counts and the shared snapshot', () async {
      final s = await newStore();
      final text = await s.diagnostics();
      expect(text, contains('Tasks: 11 (0 done)'));
      expect(text, contains('Categories: 3'));
      expect(text, contains('Shared snapshot: 11 tasks'));
      expect(text, contains('Resets: 06:00'));
      expect(text, isNot(contains('Daily Tasks')));
    });
  });

  group('customisation', () {
    test('a custom list resets at its own hour; a list without a reset never does', () async {
      final s = await newStore();
      await s.addCategory('Gym');
      final gym = s.categories.last.id;
      await s.updateList(gym,
          title: 'Gym', iconId: 'fitness', colorId: 'teal', resetHour: 5);
      clock = clock.add(const Duration(seconds: 1));
      await s.addTask(title: 'Run', categoryId: gym);
      final run = s.tasks.firstWhere((t) => t.title == 'Run').id;
      await s.toggleTask(run);
      await s.toggleTask('t_seed_7'); // in Tasks, which has no reset
      clock = DateTime(2026, 11, 23, 6);
      await s.onResume();
      expect(task(s, run).isDone, isFalse);
      expect(task(s, 't_seed_7').isDone, isTrue);
    });

    test('a list reset does not fire before its hour', () async {
      final s = await newStore();
      await s.updateList('tasks', title: 'Tasks', resetHour: 9);
      await s.toggleTask('t_seed_7');
      clock = DateTime(2026, 11, 23, 8); // before 09:00
      await s.onResume();
      expect(task(s, 't_seed_7').isDone, isTrue);
      clock = DateTime(2026, 11, 23, 9, 1);
      await s.onResume();
      expect(task(s, 't_seed_7').isDone, isFalse);
    });

    test('list icon, colour and reset settings persist and can be cleared', () async {
      final s = await newStore();
      await s.updateList('important',
          title: 'Must do', iconId: 'work', colorId: 'orange', resetHour: 4, carryOver: false);
      var c = s.categories.firstWhere((c) => c.id == 'important');
      expect([c.title, c.iconId, c.colorId, c.resetHour, c.carryOver], ['Must do', 'work', 'orange', 4, false]);
      await s.updateList('important', title: 'Must do');
      c = s.categories.firstWhere((c) => c.id == 'important');
      expect(c.colorId, isNull);
      expect(c.resetHour, isNull);
    });

    test('a list name can be changed and is limited to 30 characters', () async {
      final s = await newStore();
      await s.updateList('tasks', title: 'x' * 50);
      expect(s.categories.firstWhere((c) => c.id == 'tasks').title.length, 30);
      await s.updateList('tasks', title: '   ');
      expect(s.categories.firstWhere((c) => c.id == 'tasks').title.length, 30); // blank keeps the old name
    });

    test('custom texts are trimmed, limited, and the title reaches the shared snapshot', () async {
      final s = await newStore();
      await s.setText('appTitle', '  My day  ');
      expect(s.appTitle, 'My day');
      expect((jsonDecode(bridge.stored!) as Map)['appTitle'], 'My day');
      await s.setText('appTitle', '   ');
      expect(s.appTitle, 'Planner');
      await s.setText('emptyText', 'x' * 80);
      expect(s.emptyText.length, 40);
      await s.setText('nonsense', 'x'); // unknown key is ignored
      expect(s.newTaskHint, 'New task');
    });

    test('resetting texts restores every default', () async {
      final s = await newStore();
      await s.setText('appTitle', 'A');
      await s.setText('completedLabel', 'B');
      await s.setText('emptyText', 'C');
      await s.setText('newTaskHint', 'D');
      await s.resetTexts();
      expect([s.appTitle, s.completedLabel, s.emptyText, s.newTaskHint],
          ['Planner', 'Completed Tasks', 'All done here', 'New task']);
      expect((jsonDecode(bridge.stored!) as Map)['appTitle'], 'Planner');
    });

    test('accent colour accepts only palette ids', () async {
      final s = await newStore();
      expect(s.accentId, 'violet');
      await s.setAccent('teal');
      expect(s.accentId, 'teal');
      await s.setAccent('neon');
      expect(s.accentId, 'teal');
    });
  });

  group('validation and healing', () {
    test('resetHour outside 0-23 reads back as "never" and cannot be saved', () async {
      Category row(int? h) => Category.fromRow({
            'id': 'x',
            'title': 'X',
            'sortOrder': 0,
            'isCollapsed': 0,
            'isSystemDefault': 0,
            'resetHour': h,
          });
      expect(row(24).resetHour, isNull);
      expect(row(-1).resetHour, isNull);
      expect(row(0).resetHour, 0);
      expect(row(23).resetHour, 23);
      var tooLate = 24; // not const, so the analyzer can't suggest `const`
      expect(
          () => Category(id: 'x', title: 'X', sortOrder: 0, resetHour: tooLate),
          throwsA(isA<AssertionError>()));

      final s = await newStore();
      await s.updateList('daily', title: 'Daily Tasks', resetHour: 24);
      await s.updateList('daily', title: 'Daily Tasks', resetHour: -1);
      expect(s.categories.firstWhere((c) => c.id == 'daily').resetHour, 6); // unchanged
    });

    test('moving the clock backward never resets a list a second time', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_3');
      clock = DateTime(2026, 11, 23, 7);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isFalse); // the real reset
      await s.toggleTask('t_seed_3');
      clock = DateTime(2026, 11, 22, 12); // clock or timezone moved back a day
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue); // no second reset
      clock = DateTime(2026, 11, 23, 8); // same day as the last real reset
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
      clock = DateTime(2026, 11, 24, 7); // the next real day
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isFalse);
    });

    test('unknown colour and icon ids are rejected, valid ones kept', () async {
      final s = await newStore();
      await s.updateList('tasks', title: 'Tasks', iconId: 'work', colorId: 'teal');
      await s.updateList('tasks', title: 'Tasks', iconId: 'bogus', colorId: 'neon');
      final c = s.categories.firstWhere((c) => c.id == 'tasks');
      expect(c.iconId, 'work'); // unknown icon keeps the previous one
      expect(c.colorId, isNull); // unknown colour clears to "no colour"
    });

    test('list names are cut at 30 characters without splitting an emoji', () async {
      final s = await newStore();
      await s.updateList('tasks', title: '😀' * 40);
      expect(s.categories.firstWhere((c) => c.id == 'tasks').title, '😀' * 30);
      await s.addCategory('😀' * 40);
      expect(s.categories.last.title, '😀' * 30);
      await s.setText('emptyText', '😀' * 60);
      expect(s.emptyText.characters.length, 40);
      expect(s.emptyText, '😀' * 40);
    });

    test('addCategory trims the name and gives a blank one a default', () async {
      final s = await newStore();
      await s.addCategory('  Gym  ');
      expect(s.categories.last.title, 'Gym');
      await s.addCategory('   ');
      expect(s.categories.last.title, 'New list');
    });

    test('tasks whose list is missing move back to Tasks on startup', () async {
      clock = DateTime(2026, 11, 22, 10);
      final db = PlannerDb(path: inMemoryDatabasePath);
      PlannerStore make() => PlannerStore(
          db: db, bridge: FakeBridge(), reminders: FakeReminders(), now: () => clock);
      final first = make();
      await first.init();
      final total = first.tasks.length;
      final victim = first.tasks.firstWhere((t) => t.id == 't_seed_7');
      await db.saveTasks([victim.copyWith(categoryId: 'ghost')]); // orphan
      final second = make();
      await second.init();
      expect(second.tasks.firstWhere((t) => t.id == 't_seed_7').categoryId, 'tasks');
      expect(second.tasks, hasLength(total));
      expect(second.tasks.firstWhere((t) => t.id == 't_seed_3').categoryId, 'daily');
    });
  });

  group('store integrity', () {
    PlannerStore make(WidgetSyncBridge b, {PlannerDb? db}) {
      clock = DateTime(2026, 11, 22, 10);
      return PlannerStore(
          db: db ?? PlannerDb(path: inMemoryDatabasePath),
          bridge: b,
          reminders: FakeReminders(),
          now: () => clock);
    }

    test('a queued mutation waits for the one in flight', () async {
      final gate = GateBridge();
      final s = make(gate);
      await s.init();
      final release = Completer<void>();
      gate.gate = release;
      final first = s.toggleTask('t_seed_3');
      final second = s.toggleTask('t_seed_4');
      await gate.parked.future; // the first is parked inside its publish
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(task(s, 't_seed_4').isDone, isFalse); // not started yet
      release.complete();
      await Future.wait([first, second]);
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(task(s, 't_seed_4').isDone, isTrue);
    });

    test('simultaneous mutations all land', () async {
      final s = await newStore();
      await Future.wait([
        s.toggleTask('t_seed_3'),
        s.toggleTask('t_seed_4'),
        s.addTask(title: 'A', categoryId: 'tasks'),
        s.addTask(title: 'B', categoryId: 'tasks'),
        s.addCategory('Gym'),
        s.updateList('tasks', title: 'Errands'),
      ]);
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(task(s, 't_seed_4').isDone, isTrue);
      final ids = s.tasks.map((t) => t.id).toList();
      expect(ids.toSet(), hasLength(ids.length)); // even on a frozen clock
      expect(s.tasks.where((t) => t.title == 'A' || t.title == 'B'), hasLength(2));
      expect(s.categories.any((c) => c.title == 'Gym'), isTrue);
      expect(s.categories.firstWhere((c) => c.id == 'tasks').title, 'Errands');
    });

    test('a double tap creates one task, a later or different one is allowed',
        () async {
      final s = await newStore();
      int milk() =>
          s.tasks.where((t) => t.title.trim().toLowerCase() == 'milk').length;
      await Future.wait([
        s.addTask(title: 'Milk', categoryId: 'tasks'),
        s.addTask(title: '  milk ', categoryId: 'tasks'),
      ]);
      expect(milk(), 1);
      clock = clock.add(const Duration(seconds: 2));
      await s.addTask(title: 'Milk', categoryId: 'tasks'); // window has passed
      expect(milk(), 2);
      await s.addTask(title: 'Milk', categoryId: 'daily'); // other list
      expect(milk(), 3);
    });

    test('a failed multi-step write rolls back and the queue keeps working',
        () async {
      final db = FailingDb();
      final s = make(FakeBridge(), db: db);
      await s.init();
      await s.addCategory('Gym');
      final gym = s.categories.last;
      await s.addTask(title: 'Squats', categoryId: gym.id);
      db.failNext = true;
      await expectLater(s.deleteCategory(gym.id), throwsStateError);
      final cats = await db.categories();
      final tasks = await db.tasks();
      expect(cats.any((c) => c.id == gym.id), isTrue); // list still there
      expect(tasks.firstWhere((t) => t.title == 'Squats').categoryId, gym.id);
      await s.addTask(title: 'After', categoryId: 'tasks'); // queue not stuck
      expect(s.tasks.any((t) => t.title == 'After'), isTrue);
      await s.deleteCategory(gym.id);
      expect(s.categories.any((c) => c.id == gym.id), isFalse);
      expect(task(s, tasks.firstWhere((t) => t.title == 'Squats').id).categoryId,
          'tasks');
    });

    test('a failed first-run seed leaves nothing behind and can be retried',
        () async {
      final db = FailingDb()..failNext = true;
      final s = make(FakeBridge(), db: db);
      await s.init();
      expect(s.initError, isNotNull);
      expect(s.ready, isFalse);
      expect(await db.getMeta('seeded'), isNull);
      expect(await db.categories(), isEmpty);
      expect(await db.tasks(), isEmpty);
      await s.retry();
      expect(s.ready, isTrue);
      expect(s.tasks, hasLength(11));
    });

    test('a transaction that throws keeps none of its writes', () async {
      final db = PlannerDb(path: inMemoryDatabasePath);
      await db.setMeta('k', '1');
      await expectLater(
          db.transaction((txn) async {
            await txn.setMeta('k', '2');
            await txn.setMeta('j', 'x');
            throw StateError('boom');
          }),
          throwsStateError);
      expect(await db.getMeta('k'), '1');
      expect(await db.getMeta('j'), isNull);
    });
  });

  group('snapshot versioning and merge', () {
    PlannerStore mk(FakeBridge b, PlannerDb db) {
      clock = DateTime(2026, 11, 22, 10);
      return PlannerStore(
          db: db, bridge: b, reminders: FakeReminders(), now: () => clock);
    }

    // Plays the part of a widget or lock-screen tap on the shared snapshot.
    void nativeEdit(FakeBridge b, String id,
        {required bool isDone, int? revision, int? updatedAt}) {
      final m = jsonDecode(b.stored!) as Map<String, dynamic>;
      for (final t in m['tasks'] as List) {
        final j = t as Map<String, dynamic>;
        if (j['id'] == id) {
          j['isDone'] = isDone;
          if (revision != null) j['revision'] = revision;
          if (updatedAt != null) j['updatedAt'] = updatedAt;
        }
      }
      b.stored = jsonEncode(m);
    }

    test('legacy snapshots decode and the new fields round-trip', () {
      const legacy = '{"updatedAt":"2026-11-01T00:00:00Z","currentPage":0,'
          '"categories":[{"id":"tasks","title":"Tasks","sortOrder":0}],'
          '"tasks":[{"id":"a","title":"A","categoryId":"tasks","isDone":true,'
          '"createdAt":"2026-11-01T00:00:00Z"}]}';
      final old = WidgetSyncBridge.parse(legacy)!;
      expect(old.schemaVersion, 1);
      expect(old.tasks.single.revision, 0);
      expect(old.tasks.single.updatedAtMs, 0);

      final json = WidgetSyncBridge.encode(
        updatedAt: DateTime.utc(2026),
        currentPage: 0,
        categories: const [],
        tasks: [
          Task(
              id: 'a',
              title: 'A',
              categoryId: 'tasks',
              createdAt: DateTime.utc(2026),
              revision: 3,
              updatedAtMs: 1700000000000),
        ],
      );
      final back = WidgetSyncBridge.parse(json)!;
      expect(back.schemaVersion, WidgetSyncBridge.schemaVersion);
      expect(back.tasks.single.revision, 3);
      expect(back.tasks.single.updatedAtMs, 1700000000000);
    });

    test('a newer native tap wins and keeps its stamps', () async {
      final b = FakeBridge();
      final s = mk(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      final before = task(s, 't_seed_3');
      nativeEdit(b, 't_seed_3',
          isDone: true,
          revision: before.revision + 1,
          updatedAt: clock.millisecondsSinceEpoch + 1000);
      await s.onResume();
      final after = task(s, 't_seed_3');
      expect(after.isDone, isTrue);
      expect(after.revision, before.revision + 1);
    });

    test('newer app state is not reverted by a stale snapshot copy', () async {
      final b = FakeBridge();
      final db = PlannerDb(path: inMemoryDatabasePath);
      final s = mk(b, db);
      await s.init();
      // An app write the snapshot never received (e.g. a crash before publish).
      await db.saveTasks([task(s, 't_seed_3').copyWith(isDone: true)]);
      // A tap on another task makes the snapshot differ from the last write.
      nativeEdit(b, 't_seed_4',
          isDone: true, revision: task(s, 't_seed_4').revision + 1);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue); // app copy was newer
      expect(task(s, 't_seed_4').isDone, isTrue); // native tap still applied
    });

    test('a native edit without stamps (older widget code) still applies',
        () async {
      final b = FakeBridge();
      final s = mk(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      nativeEdit(b, 't_seed_5', isDone: true);
      await s.onResume();
      expect(task(s, 't_seed_5').isDone, isTrue);
    });

    test('a native tap that lands during a mutation survives the publish',
        () async {
      final hook = HookBridge();
      final s = mk(hook, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      final r4 = task(s, 't_seed_4').revision;
      hook.skip = 1; // read 1 is the merge at the start; the tap lands before read 2
      hook.beforeRead = () => nativeEdit(hook, 't_seed_4',
          isDone: true,
          revision: r4 + 1,
          updatedAt: clock.millisecondsSinceEpoch + 500);
      await s.addTask(title: 'X', categoryId: 'tasks');
      expect(task(s, 't_seed_4').isDone, isTrue);
      final snap = WidgetSyncBridge.parse(hook.stored!)!;
      expect(snap.tasks.firstWhere((t) => t.id == 't_seed_4').isDone, isTrue);
      expect(snap.tasks.any((t) => t.title == 'X'), isTrue);
    });
  });

  group('recovery', () {
    PlannerStore mk(FakeBridge b, PlannerDb db, {List<String>? logs}) {
      clock = DateTime(2026, 11, 22, 10);
      return PlannerStore(
          db: db,
          bridge: b,
          reminders: FakeReminders(),
          now: () => clock,
          log: logs == null ? null : logs.add);
    }

    test('a corrupt database file is set aside and replaced without throwing',
        () async {
      final dir = await Directory.systemTemp.createTemp('planner_db');
      addTearDown(() => dir.delete(recursive: true));
      final file = '${dir.path}/planner.db';
      final damaged = List<int>.generate(4096, (i) => (i * 7 + 3) % 251);
      await File(file).writeAsBytes(damaged);
      await File('$file-wal').writeAsBytes([1, 2, 3]);
      final logs = <String>[];
      final db = PlannerDb(path: file);
      final s = mk(FakeBridge(), db, logs: logs);
      await s.init();
      expect(s.initError, isNull);
      expect(s.ready, isTrue);
      expect(s.tasks, isNotEmpty); // a fresh database was created and seeded
      final names = [for (final e in dir.listSync()) e.uri.pathSegments.last];
      expect(names, contains('planner.db'));
      expect(
          names.where(
              (n) => n.startsWith('planner.db.corrupt.') && !n.endsWith('-wal')),
          hasLength(1));
      // An invalid WAL can be removed by SQLite itself before open fails.
      // Do not require SQLite to leave it behind; any surviving WAL must
      // still be preserved, and the damaged main database must be intact.
      final archived = db.quarantinedAs;
      expect(archived, isNotNull);
      expect(await File(archived!).readAsBytes(), damaged);
      final wal = File('$archived-wal');
      if (await wal.exists()) {
        expect(await wal.readAsBytes(), [1, 2, 3]);
      }
      expect(s.recoveries, contains('database'));
      expect(logs.join(), contains('recovered'));
    });

    test('quarantine does not overwrite an earlier backup with the same time',
        () async {
      final dir = await Directory.systemTemp.createTemp('planner_db');
      addTearDown(() => dir.delete(recursive: true));
      final file = '${dir.path}/planner.db';
      final db = PlannerDb(path: file);
      final s = mk(FakeBridge(), db);
      final previous = '$file.corrupt.${clock.millisecondsSinceEpoch}';
      final previousBytes = [11, 22, 33, 44];
      final damaged = List<int>.generate(4096, (i) => (i * 7 + 3) % 251);
      await File(previous).writeAsBytes(previousBytes);
      await File(file).writeAsBytes(damaged);
      await s.init();
      expect(s.ready, isTrue);
      expect(db.quarantinedAs, isNotNull);
      expect(db.quarantinedAs, isNot(previous));
      expect(await File(previous).readAsBytes(), previousBytes);
      expect(await File(db.quarantinedAs!).readAsBytes(), damaged);
    });

    test('a non-corruption open failure leaves the original path untouched',
        () async {
      final dir = await Directory.systemTemp.createTemp('planner_db');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/planner.db';
      await Directory(path).create();
      final marker = File('$path/keep.txt');
      await marker.writeAsString('keep');
      final db = PlannerDb(path: path);
      final s = mk(FakeBridge(), db);
      await s.init();
      expect(s.ready, isFalse);
      expect(s.initError, isNotNull);
      expect(db.quarantinedAs, isNull);
      expect(await marker.readAsString(), 'keep');
      expect(dir.listSync().where((e) => e.path.contains('.corrupt.')), isEmpty);
    });

    test('a healthy database file is never touched', () async {
      final dir = await Directory.systemTemp.createTemp('planner_db');
      addTearDown(() => dir.delete(recursive: true));
      final file = '${dir.path}/planner.db';
      final a = mk(FakeBridge(), PlannerDb(path: file));
      await a.init();
      await a.addTask(title: 'Keep me', categoryId: 'tasks');
      final db2 = PlannerDb(path: file);
      final b = mk(FakeBridge(), db2);
      await b.init();
      expect(b.tasks.any((t) => t.title == 'Keep me'), isTrue);
      expect(db2.quarantinedAs, isNull);
      expect(dir.listSync().where((e) => e.path.contains('.corrupt.')), isEmpty);
    });

    test('a corrupt snapshot is replaced from SQLite on startup and on resume',
        () async {
      final db = PlannerDb(path: inMemoryDatabasePath);
      final b = FakeBridge();
      await mk(b, db).init();
      b.stored = '{"tasks": [oops'; // cut short by a killed native write
      final s = mk(b, db);
      await s.init();
      var snap = WidgetSyncBridge.parse(b.stored!);
      expect(s.ready, isTrue);
      expect(s.tasks, isNotEmpty);
      expect(snap, isNotNull);
      expect(snap!.tasks, hasLength(s.tasks.length));
      expect(s.recoveries, contains('snapshot'));

      b.stored = 'not json at all';
      await s.onResume();
      snap = WidgetSyncBridge.parse(b.stored!);
      expect(snap!.tasks, hasLength(s.tasks.length));
    });

    test('resume retries a failed start and survives a failed mutation; logs '
        'carry no task text', () async {
      final logs = <String>[];
      final db = FailingDb()
        ..failNext = true
        ..failMessage = 'INSERT args [Secret dentist visit]';
      final s = mk(FakeBridge(), db, logs: logs);
      await s.init(); // the first-run seed fails
      expect(s.ready, isFalse);
      expect(s.initError, contains('StateError'));
      expect(s.initError, isNot(contains('Secret')));

      await s.onResume(); // a failed start gets another chance
      expect(s.ready, isTrue);
      expect(s.initError, isNull);

      db
        ..failNext = true
        ..failMessage = 'UPDATE args [Secret dentist visit]';
      // Cross a real reset boundary so the injected transaction failure is
      // exercised here, rather than being accidentally saved for a later tap.
      clock = DateTime(2026, 11, 23, 7);
      await s.onResume(); // the daily reset fails: logged, never thrown
      expect(s.ready, isTrue);

      await s.addTask(title: 'Secret groceries', categoryId: 'tasks');
      expect(s.tasks.any((t) => t.title == 'Secret groceries'), isTrue);
      final log = logs.join('\n');
      expect(log, contains('StateError'));
      expect(log, isNot(contains('Secret')));
    });
  });

  group('hide task titles', () {
    PlannerStore mk(FakeBridge b, PlannerDb db, [FakeReminders? r]) {
      clock = DateTime(2026, 11, 22, 10);
      return PlannerStore(
          db: db, bridge: b, reminders: r ?? FakeReminders(), now: () => clock);
    }

    Snapshot snapOf(FakeBridge b) => WidgetSyncBridge.parse(b.stored!)!;
    const generic = WidgetSyncBridge.hiddenTaskTitle;

    test('off by default, on and off again republish the snapshot', () async {
      final b = FakeBridge();
      final s = mk(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      expect(snapOf(b).hideTaskTitles, isFalse);
      expect(snapOf(b).tasks.any((t) => t.title == 'Buy groceries'), isTrue);
      final before = snapOf(b).tasks;

      await s.setHideTaskTitles(true);
      final hidden = snapOf(b);
      expect(hidden.hideTaskTitles, isTrue);
      expect(hidden.tasks.map((t) => t.title).toSet(), {generic});
      expect(hidden.tasks.map((t) => t.id), before.map((t) => t.id));
      expect(hidden.tasks.map((t) => t.isDone), before.map((t) => t.isDone));
      expect(s.tasks.any((t) => t.title == 'Buy groceries'), isTrue); // app unchanged

      await s.setHideTaskTitles(false);
      expect(snapOf(b).hideTaskTitles, isFalse);
      expect(snapOf(b).tasks.any((t) => t.title == 'Buy groceries'), isTrue);
    });

    test('Android redacts labels in the shared copy, without altering the DB', () async {
      final b = JournalBridge();
      final s = mk(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      await s.setText('appTitle', 'Sensitive heading');
      await s.addCategory('Sensitive list');
      await s.setHideTaskTitles(true);
      final raw = b.stored!;
      expect(b.preparedPrivacy, isTrue);
      expect(raw, isNot(contains('Sensitive heading')));
      expect(raw, isNot(contains('Sensitive list')));
      expect(raw, isNot(contains('Buy groceries')));
      expect(snapOf(b).categories.any((c) => c.title == 'List'), isTrue);
      expect(snapOf(b).tasks.every((t) => t.tagLabel == null), isTrue);
      expect(s.appTitle, 'Sensitive heading');
      expect(s.categories.any((c) => c.title == 'Sensitive list'), isTrue);
      expect(task(s, 't_seed_7').tagLabel, 'Home');
      await s.setHideTaskTitles(false);
      expect(jsonDecode(b.stored!)['appTitle'], 'Sensitive heading');
      expect(snapOf(b).categories.any((c) => c.title == 'Sensitive list'), isTrue);
      expect(snapOf(b).tasks.any((t) => t.title == 'Buy groceries'), isTrue);
    });

    test('privacy guard failure does not falsely commit setting', () async {
      final b = JournalBridge()..failPrivacyGuard = true;
      final s = mk(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      await expectLater(s.setHideTaskTitles(true), throwsStateError);
      expect(s.hideTaskTitles, isFalse);
      expect(snapOf(b).hideTaskTitles, isFalse);
      b.failPrivacyGuard = false;
      await s.setHideTaskTitles(true);
      expect(s.hideTaskTitles, isTrue);
      expect(b.preparedPrivacy, isTrue);
    });

    test('the setting survives a restart', () async {
      final db = PlannerDb(path: inMemoryDatabasePath);
      final b = FakeBridge();
      final s = mk(b, db);
      await s.init();
      await s.setHideTaskTitles(true);
      final again = mk(b, db);
      await again.init();
      expect(again.hideTaskTitles, isTrue);
      expect(snapOf(b).tasks.every((t) => t.title == generic), isTrue);
    });

    test('a completion tap still merges while titles are hidden', () async {
      final b = FakeBridge();
      final s = mk(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      await s.setHideTaskTitles(true);
      final m = jsonDecode(b.stored!) as Map<String, dynamic>;
      for (final t in m['tasks'] as List) {
        final j = t as Map<String, dynamic>;
        if (j['id'] == 't_seed_3') {
          j['isDone'] = true;
          j['revision'] = (j['revision'] as int) + 1;
        }
      }
      b.stored = jsonEncode(m);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(task(s, 't_seed_3').title, isNot(generic)); // real title not overwritten
      expect(snapOf(b).hideTaskTitles, isTrue);
    });

    test('pending and new reminders follow the setting', () async {
      final r = FakeReminders();
      final s = mk(FakeBridge(), PlannerDb(path: inMemoryDatabasePath), r);
      await s.init();
      final soon = clock.add(const Duration(hours: 2));
      await s.addTask(title: 'Secret dentist', categoryId: 'tasks', reminderAt: soon);
      final dentist = s.tasks.firstWhere((t) => t.title == 'Secret dentist').id;
      expect(r.lastTitle[dentist], 'Secret dentist');

      final withReminder = s.tasks
          .where((t) =>
              t.reminderAt != null && !t.isDone && t.reminderAt!.isAfter(clock))
          .length;
      final calls = r.scheduled.length;
      await s.setHideTaskTitles(true);
      expect(r.lastTitle[dentist], ReminderBridge.hiddenTitle);
      expect(r.scheduled.length, calls + withReminder); // only tasks with a reminder

      await s.addTask(title: 'Secret bank', categoryId: 'tasks', reminderAt: soon);
      final bank = s.tasks.firstWhere((t) => t.title == 'Secret bank').id;
      expect(r.lastTitle[bank], ReminderBridge.hiddenTitle);

      await s.setHideTaskTitles(false);
      expect(r.lastTitle[dentist], 'Secret dentist');
      expect(r.lastTitle[bank], 'Secret bank');
    });
  });

  group('phase 2 Android reliability', () {
    PlannerStore make(FakeBridge bridge, PlannerDb db) {
      clock = DateTime(2026, 11, 22, 10);
      return PlannerStore(db: db, bridge: bridge, reminders: FakeReminders(),
          now: () => clock);
    }
    Map<String, dynamic> done(String id, String taskId, bool value) =>
        {'id': id, 'kind': 'done', 'taskId': taskId, 'done': value};

    test('new Android alarm is armed only after canonical snapshot commits', () async {
      final b = JournalBridge();
      final r = FakeReminders();
      final db = PlannerDb(path: inMemoryDatabasePath);
      clock = DateTime(2026, 11, 22, 10);
      final s = PlannerStore(db: db, bridge: b, reminders: r, now: () => clock);
      await s.init();
      r.onSchedule = (id) {
        final published = WidgetSyncBridge.parse(b.stored!)!.tasks
            .firstWhere((t) => t.id == id);
        expect(published.hasReminder, isTrue);
        expect(published.isDone, isFalse);
      };
      b.failWrite = true;
      await s.addTask(title: 'Soon', categoryId: 'tasks',
          reminderAt: clock.add(const Duration(minutes: 1)));
      expect(r.scheduled, isEmpty);
      expect(s.operationError, contains('Saved locally'));
      final id = s.tasks.firstWhere((t) => t.title == 'Soon').id;
      expect((await db.tasks()).any((t) => t.id == id), isTrue);
      b.failWrite = false;
      r.failSchedule = true;
      await s.checkNativeChanges();
      expect(r.scheduled, isEmpty);
      r.failSchedule = false;
      await s.checkNativeChanges();
      expect(r.scheduled, [id]);
      await s.checkNativeChanges();
      expect(r.scheduled, [id]);
    });

    test('startup prunes acknowledged receipts, not pending native actions', () async {
      final db = PlannerDb(path: inMemoryDatabasePath);
      final b = JournalBridge();
      final first = make(b, db);
      await first.init();
      await db.setMeta('nativeAction_retired', '1');
      await db.setMeta('nativeAction_pending', '1');
      await db.setMeta('nativeActionXunrelated', 'keep');
      b.actions.add(done('pending', 't_seed_3', true));
      b.failAck = true;
      final restarted = make(b, db);
      await restarted.init();
      expect(await db.getMeta('nativeAction_retired'), isNull);
      expect(await db.getMeta('nativeAction_pending'), '1');
      expect(await db.getMeta('nativeActionXunrelated'), 'keep');
      expect(task(restarted, 't_seed_3').isDone, isFalse);
      expect(b.actions, hasLength(1));
    });

    test('queued reorders use displayed IDs after an earlier deletion', () async {
      final s = make(FakeBridge(), PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      await s.addCategory('First custom');
      await s.addCategory('Second custom');
      final first = s.categories[3].id;
      final second = s.categories[4].id;
      final delete = s.deleteCategory(first);
      final reorder = s.reorderCategories(4, 0);
      await Future.wait([delete, reorder]);
      expect(s.categories.first.id, second);
      expect(s.categories.any((c) => c.id == first), isFalse);
      expect(s.categories.map((c) => c.sortOrder), [0, 1, 2, 3]);
      await s.reorderCategories(99, 0);
      expect(s.categories.first.id, second);
    });

    test('disposed store does not notify after a queued write completes', () async {
      final b = GateBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      final gate = Completer<void>();
      b.gate = gate;
      final save = s.addTask(title: 'Persist even on disposal', categoryId: 'tasks');
      await b.parked.future;
      s.dispose();
      gate.completeError(StateError('late snapshot failure'));
      await save;
      await s.flush();
      // A late lifecycle callback must not start new work.
      await s.onResume();
    });

    test('foreground sync drains native actions without a lifecycle transition', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      for (var i = 0; i < 20; i++) {
        b.actions.add(done('rapid-$i', 't_seed_3', i.isEven));
      }
      b.actions.add(done('other', 't_seed_7', true));
      await s.checkNativeChanges();
      expect(task(s, 't_seed_3').isDone, isFalse);
      expect(task(s, 't_seed_7').isDone, isTrue);
      expect(b.actions, isEmpty);
      expect(jsonDecode(b.stored!)['nativeJournalVersion'], 1);
    });

    test('journal read failure blocks stale writes; retry preserves all actions', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      final original = b.stored;
      b.actions.add(done('pending', 't_seed_3', true));
      b.failRead = true;
      await expectLater(s.addTask(title: 'Must not save', categoryId: 'tasks'),
          throwsStateError);
      await s.flush();
      expect(b.stored, original);
      expect(s.tasks.any((t) => t.title == 'Must not save'), isFalse);
      expect(b.actions, hasLength(1));
      b.failRead = false;
      await s.checkNativeChanges();
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(b.actions, isEmpty);
    });

    test('journal-backed snapshot never imports a stale published state', () async {
      final b = JournalBridge();
      final db = PlannerDb(path: inMemoryDatabasePath);
      final s = make(b, db);
      await s.init();
      final old = jsonDecode(b.stored!) as Map<String, dynamic>;
      await s.toggleTask('t_seed_3');
      // Simulate an interrupted publication whose lastWritten receipt differs.
      final tasks = old['tasks'] as List;
      final stale = tasks.firstWhere((t) => t['id'] == 't_seed_3') as Map;
      stale['revision'] = 9999;
      stale['isDone'] = false;
      b.stored = jsonEncode(old);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(WidgetSyncBridge.parse(b.stored!)!.tasks
          .firstWhere((t) => t.id == 't_seed_3').isDone, isTrue);
    });

    test('concurrent initialization requests share one operation', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await Future.wait([s.init(), s.init(), s.init()]);
      expect(s.ready, isTrue);
      expect(s.tasks, hasLength(11));
      expect(s.tasks.map((t) => t.id).toSet(), hasLength(11));
    });

    test('tap during publish remains durable until the next reconcile', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      b.duringWrite = () => b.actions.add(done('during-write', 't_seed_3', true));
      await s.addTask(title: 'Concurrent addition', categoryId: 'tasks');
      expect(b.actions, hasLength(1));
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(b.actions, isEmpty);
      expect(s.tasks.any((t) => t.title == 'Concurrent addition'), isTrue);
    });

    test('failed acknowledgment and restart cannot replay a stale completion', () async {
      final b = JournalBridge();
      final db = PlannerDb(path: inMemoryDatabasePath);
      final first = make(b, db);
      await first.init();
      b.failAck = true;
      b.actions.add(done('once', 't_seed_3', true));
      await first.onResume();
      expect(task(first, 't_seed_3').isDone, isTrue);
      expect(b.actions, hasLength(1));
      await first.toggleTask('t_seed_3'); // later app action wins
      final restarted = make(b, db);
      b.failAck = false;
      await restarted.init();
      expect(task(restarted, 't_seed_3').isDone, isFalse);
      expect(b.actions, isEmpty);
    });

    test('native reset followed by completion survives app resume', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      await s.toggleTask('t_seed_3');
      clock = DateTime(2026, 11, 23, 7);
      b.actions.addAll([
        {'id':'reset-1', 'kind':'reset','categoryId':'daily','hour':6,'day':'2026-11-23'},
        done('post-reset', 't_seed_3', true),
      ]);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(b.actions, isEmpty);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
    });

    test('foreground reset and clear completed preserve repeating tasks', () async {
      final s = await newStore();
      await s.toggleTask('t_seed_3');
      await s.toggleTask('t_seed_7');
      await s.clearCompleted();
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(s.tasks.any((t) => t.id == 't_seed_7'), isFalse);
      clock = DateTime(2026, 11, 23, 7);
      await s.checkDailyReset();
      expect(task(s, 't_seed_3').isDone, isFalse);
    });

    test('undo restores a deleted task without overwriting a later task', () async {
      final s = await newStore();
      final previous = task(s, 't_seed_7');
      final deleted = await s.deleteTask(previous.id);
      expect(deleted, isNotNull);
      await s.restoreTask(deleted!);
      await s.restoreTask(deleted);
      expect(s.tasks.where((t) => t.id == previous.id), hasLength(1));
      expect(task(s, previous.id).title, previous.title);
      expect(task(s, previous.id).tagLabel, previous.tagLabel);
    });

    test('task ids remain unique across restarts on a frozen clock', () async {
      final db = PlannerDb(path: inMemoryDatabasePath);
      final first = make(FakeBridge(), db);
      await first.init();
      await first.addTask(title: 'First', categoryId: 'tasks');
      final second = make(FakeBridge(), db);
      await second.init();
      await second.addTask(title: 'Second', categoryId: 'tasks');
      expect(second.tasks.any((t) => t.title == 'First'), isTrue);
      expect(second.tasks.any((t) => t.title == 'Second'), isTrue);
      expect(second.tasks.map((t) => t.id).toSet(), hasLength(second.tasks.length));
    });

    test('queued title edit cannot overwrite a pending native completion', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      b.actions.add(done('first', 't_seed_3', true));
      await s.setText('appTitle', 'My planner');
      expect(task(s, 't_seed_3').isDone, isTrue);
      expect(b.actions, isEmpty);
      expect(jsonDecode(b.stored!)['appTitle'], 'My planner');
    });

    test('app completion at reset boundary belongs to new day', () async {
      final b = JournalBridge();
      final s = make(b, PlannerDb(path: inMemoryDatabasePath));
      await s.init();
      await s.toggleTask('t_seed_3');
      clock = DateTime(2026, 11, 23, 6);
      // The timer has not run yet. A completion must happen after the reset.
      await s.toggleTask('t_seed_3');
      expect(task(s, 't_seed_3').isDone, isTrue);
      await s.checkDailyReset();
      expect(task(s, 't_seed_3').isDone, isTrue);
      clock = DateTime(2026, 11, 22, 5);
      await s.onResume();
      expect(task(s, 't_seed_3').isDone, isTrue);
    });

    test('missing first-run marker never reseeds or overwrites user content', () async {
      final b = JournalBridge();
      final db = PlannerDb(path: inMemoryDatabasePath);
      final first = make(b, db);
      await first.init();
      await first.updateList('tasks', title: 'My personal list');
      await first.toggleTask('t_seed_1');
      await first.addTask(title: 'Keep this', categoryId: 'tasks');
      await db.transaction((txn) => txn.deleteMeta('seeded'));
      final restarted = make(b, db);
      await restarted.init();
      expect(restarted.ready, isTrue);
      expect(restarted.tasks, hasLength(12));
      expect(task(restarted, 't_seed_1').isDone, isTrue);
      expect(restarted.categories.firstWhere((c) => c.id == 'tasks').title, 'My personal list');
      expect(restarted.tasks.any((t) => t.title == 'Keep this'), isTrue);
    });

    test('a missing built-in category is recovered without losing tasks', () async {
      final b = JournalBridge();
      final db = PlannerDb(path: inMemoryDatabasePath);
      final first = make(b, db);
      await first.init();
      final count = first.tasks.length;
      await db.deleteCategory('tasks');
      final restarted = make(b, db);
      await restarted.init();
      expect(restarted.ready, isTrue);
      expect(restarted.categories.any((c) => c.id == 'tasks' && c.isSystemDefault), isTrue);
      expect(restarted.tasks, hasLength(count));
      expect(restarted.recoveries, contains('categories'));
    });

    test('editing or hiding titles preserves an overdue Android reminder retry', () async {
      final b = JournalBridge();
      final r = FakeReminders();
      final s = PlannerStore(db: PlannerDb(path: inMemoryDatabasePath), bridge: b,
          reminders: r, now: () => clock);
      clock = DateTime(2026, 11, 22, 10);
      await s.init();
      final at = clock.add(const Duration(minutes: 1));
      await s.addTask(title: 'Due soon', categoryId: 'tasks', reminderAt: at);
      final id = s.tasks.firstWhere((t) => t.title == 'Due soon').id;
      clock = clock.add(const Duration(minutes: 2));
      await s.setHideTaskTitles(true);
      await s.updateTask(id, title: 'Changed title', categoryId: 'tasks', reminderAt: at);
      expect(r.cancelled, isNot(contains(id)));
      await s.toggleTask(id);
      expect(r.cancelled, contains(id));
    });

    test('large task set, mixed app edits and native actions persist across restart', () async {
      final dir = await Directory.systemTemp.createTemp('planner_stress');
      addTearDown(() => dir.delete(recursive: true));
      final db = PlannerDb(path: '${dir.path}/planner.db');
      final b = JournalBridge();
      final s = make(b, db);
      await s.init();
      final stopwatch = Stopwatch()..start();
      await db.saveTasks(List.generate(200, (i) => Task(
          id: 'stress_$i', title: 'Task $i', categoryId: 'tasks',
          createdAt: clock.add(Duration(seconds: i)))));
      await s.onResume();
      for (var i = 0; i < 100; i++) {
        b.actions.add(done('stress-action-$i', 'stress_$i', true));
      }
      b.duringWrite = () => b.actions.add(done('late-stress', 'stress_199', true));
      await Future.wait([
        s.setText('appTitle', 'Stress planner'),
        s.addTask(title: 'App addition while syncing', categoryId: 'tasks'),
        s.setAccent('violet'),
      ]);
      await s.checkNativeChanges();
      expect(b.actions, isEmpty);
      await db.close();
      final reopenedDb = PlannerDb(path: '${dir.path}/planner.db');
      final restored = make(b, reopenedDb);
      await restored.init();
      expect(restored.ready, isTrue);
      expect(restored.tasks, hasLength(212));
      expect(restored.tasks.where((t) => t.id.startsWith('stress_') && t.isDone), hasLength(101));
      expect(restored.appTitle, 'Stress planner');
      expect(restored.tasks.any((t) => t.title == 'App addition while syncing'), isTrue);
      await reopenedDb.close();
      // Observation, not a flaky duration threshold on shared CI hardware.
      print('Planner stress scenario: ${stopwatch.elapsedMilliseconds} ms');
    });

    test('corrupt database restores full private task data and settings', () async {
      final dir = await Directory.systemTemp.createTemp('planner_backup');
      addTearDown(() => dir.delete(recursive: true));
      final file = '${dir.path}/planner.db';
      final db = PlannerDb(path: file);
      final a = make(FakeBridge(), db);
      await a.init();
      await a.addCategory('Private list');
      final category = a.categories.last.id;
      await a.addTask(title: 'Private title', categoryId: category, tag: 'Personal',
        due: DateTime(2026, 12, 1), reminderAt: DateTime(2026, 11, 25, 10));
      await a.setHideTaskTitles(true);
      await a.setText('appTitle', 'My app');
      await db.close();
      await File(file).writeAsBytes(List<int>.generate(4096, (i) => (i * 7 + 3) % 251));
      final recovered = PlannerDb(path: file);
      final b = make(FakeBridge(), recovered);
      await b.init();
      expect(b.ready, isTrue);
      expect(recovered.restoredFromBackup, isTrue);
      expect(b.hideTaskTitles, isTrue);
      expect(b.appTitle, 'My app');
      final t = b.tasks.singleWhere((t) => t.title == 'Private title');
      expect(t.categoryId, category);
      expect(t.tagLabel, 'Personal');
      expect(t.dueDate, DateTime(2026, 12, 1));
      expect(t.reminderAt, DateTime(2026, 11, 25, 10));
      await recovered.close();
    });

    test('valid JSON with a modified checkpoint payload is rejected', () async {
      final dir = await Directory.systemTemp.createTemp('planner_checksum');
      addTearDown(() => dir.delete(recursive: true));
      final file = '${dir.path}/planner.db';
      final db = PlannerDb(path: file);
      final a = make(FakeBridge(), db);
      await a.init();
      await a.addTask(title: 'Keep this', categoryId: 'tasks');
      await a.addTask(title: 'Latest change', categoryId: 'tasks');
      await db.close();
      final newest = File('$file.backup.1.json');
      final envelope = jsonDecode(await newest.readAsString()) as Map;
      expect(envelope['format'], 2);
      envelope['payload'] = (envelope['payload'] as String)
          .replaceFirst('Latest change', 'Unexpected alteration');
      await newest.writeAsString(jsonEncode(envelope));
      await File(file).writeAsBytes(List<int>.generate(4096, (i) => (i * 7 + 3) % 251));
      final recovered = PlannerDb(path: file);
      final b = make(FakeBridge(), recovered);
      await b.init();
      expect(recovered.restoredFromBackup, isTrue);
      expect(b.tasks.any((t) => t.title == 'Keep this'), isTrue);
      expect(b.tasks.any((t) => t.title == 'Unexpected alteration'), isFalse);
      expect(b.tasks.any((t) => t.title == 'Latest change'), isFalse);
      await recovered.close();
    });

    test('invalid newest checkpoint falls back to previous valid slot', () async {
      final dir = await Directory.systemTemp.createTemp('planner_backup');
      addTearDown(() => dir.delete(recursive: true));
      final file = '${dir.path}/planner.db';
      final db = PlannerDb(path: file);
      final a = make(FakeBridge(), db);
      await a.init(); // generation 1
      await a.addTask(title: 'Keep this', categoryId: 'tasks'); // generation 2
      await a.addTask(title: 'Latest change', categoryId: 'tasks'); // generation 3
      await db.close();
      await File('$file.backup.1.json').writeAsString('corrupt backup');
      await File(file).writeAsBytes(List<int>.generate(4096, (i) => (i * 7 + 3) % 251));
      final restored = PlannerDb(path: file);
      final b = make(FakeBridge(), restored);
      await b.init();
      expect(b.ready, isTrue);
      expect(restored.restoredFromBackup, isTrue);
      expect(b.tasks.any((t) => t.title == 'Keep this'), isTrue);
      expect(b.tasks.any((t) => t.title == 'Latest change'), isFalse);
      await restored.close();
    });
  });
}
