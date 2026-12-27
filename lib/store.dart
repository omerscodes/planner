import 'dart:convert';
import 'dart:math';

import 'package:characters/characters.dart';
import 'package:flutter/foundation.dart' hide Category;

import 'db.dart';
import 'lock_screen.dart';
import 'models.dart';
import 'palette.dart';
import 'reminders.dart';
import 'sync_bridge.dart';

/// Single source of truth for the UI. SQLite is canonical inside the app;
/// every mutation republishes `planner_state_json` for widgets/lock screen.
class PlannerStore extends ChangeNotifier {
  PlannerStore({
    PlannerDb? db,
    WidgetSyncBridge? bridge,
    ReminderBridge? reminders,
    DateTime Function()? now,
    void Function(String message)? log,
  })  : _db = db ?? PlannerDb(),
        _bridge = bridge ?? WidgetSyncBridge(),
        _reminders = reminders ?? ReminderBridge(),
        _log = log ?? ((String m) => debugPrint(m)),
        _now = now ?? DateTime.now {
    _db.clock = _now; // task stamps follow the app clock
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  final ReminderBridge _reminders;

  final DateTime Function() _now;
  final void Function(String) _log;

  final PlannerDb _db;
  final WidgetSyncBridge _bridge;
  final LockScreenBridge _lock = LockScreenBridge();

  List<Category> categories = [];
  List<Task> _tasks = [];
  final Set<String> _pendingDeletes = {};
  Map<String, List<Task>> _openByCategory = {};
  List<Task> _completed = [];

  List<Task> _visible(List<Task> source) => _pendingDeletes.isEmpty
      ? List.of(source)
      : source.where((t) => !_pendingDeletes.contains(t.id)).toList();
  List<Task> get tasks =>
      _visible(_tasks);
  String? operationError;
  final Set<String> _nativeAcks = {};
  bool _syncPending = false;
  final Map<String, Task> _deferredSchedules = {};
  bool _checkingNative = false;
  Future<void>? _initializing;
  final Random _random = Random.secure();
  String _uniqueId(String prefix, int stamp) => '${prefix}_${stamp}_' +
      List.generate(4, (_) => _random.nextInt(1 << 30).toRadixString(16).padLeft(8, '0')).join();

  void dismissOperationError() {
    operationError = null;
    notifyListeners();
  }
  int currentPage = 0;
  bool lockScreen = false;
  bool showStarterGuide = false;

  /// Privacy mode: task titles on the lock screen, in widgets and in
  /// notifications are replaced by a generic label. The app itself is unaffected.
  bool hideTaskTitles = false;
  String themeMode = 'system'; // system | light | dark
  String accentId = 'violet';

  // Customisable texts (defaults below; saved in the meta table as text_<key>).
  String appTitle = 'Planner';
  String completedLabel = 'Completed Tasks';
  String emptyText = 'All done here';
  String newTaskHint = 'New task';

  static const _textDefaults = {
    'appTitle': 'Planner',
    'completedLabel': 'Completed Tasks',
    'emptyText': 'All done here',
    'newTaskHint': 'New task',
  };

  void _applyText(String key, String v) {
    switch (key) {
      case 'appTitle':
        appTitle = v;
      case 'completedLabel':
        completedLabel = v;
      case 'emptyText':
        emptyText = v;
      case 'newTaskHint':
        newTaskHint = v;
    }
  }
  bool ready = false;

  List<Task> openIn(String categoryId) =>
      _visible(_openByCategory[categoryId] ?? const []);
  List<Task> get completed => _visible(_completed);

  // ---------------------------------------------------------------- lifecycle

  /// Set when startup fails (for example the database can't be opened), so the
  /// screen can show the error instead of spinning forever.
  String? initError;

  Future<void> init() {
    if (_disposed || ready) return Future.value();
    return _initializing ??= _initSafely().whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _initSafely() async {
    try {
      await _init();
    } catch (e, st) {
      initError = e is UnsupportedPlannerFormat || e is UnsupportedSnapshotFormat
          ? 'This data requires a compatible Planner version. Do not clear app storage.'
          : _describe(e, st);
      _log('[planner] startup failed: $initError');
      ready = false;
      notifyListeners();
    }
  }

  /// Recoveries that happened silently this run ('database', 'snapshot').
  final List<String> recoveries = [];

  /// Describes a failure without its message. Exception text can carry user
  /// content (database errors repeat the SQL arguments, i.e. task titles), so
  /// only the type and a few stack frames, which are our own code, are kept.
  String _describe(Object e, [StackTrace? st]) {
    final frames = st == null ? '' : '\n${st.toString().split('\n').take(4).join('\n')}';
    return '${e.runtimeType}$frames';
  }

  /// The one place recoverable problems are logged.
  void _report(String where, Object e, [StackTrace? st]) =>
      _log('[planner] $where failed: ${_describe(e, st)}');

  void _noteDbRecovery() {
    if ((_db.quarantinedAs == null && !_db.restoredFromBackup) ||
        recoveries.contains('database')) return;
    recoveries.add('database');
    operationError = _db.restoredFromBackup
        ? 'Recovered tasks and settings from a local backup.'
        : 'Database damaged. Original files were preserved; no valid backup was found.';
    _log('[planner] recovered: ${_db.restoredFromBackup ? 'backup restored' : 'unreadable database set aside'}');
  }

  /// Completes when every mutation queued so far has finished (for example
  /// before the app is suspended).
  Future<void> flush() => _pending;

  Future<void> retry() async {
    initError = null;
    notifyListeners();
    await init();
  }

  Future<String> diagnostics() async {
    String? raw;
    try {
      raw = await _bridge.read();
    } catch (e, st) {
      _report('diagnostics snapshot', e, st);
    }
    final snap = raw == null ? null : WidgetSyncBridge.parse(raw);
    final now = _now();
    final resets = categories
        .where((c) => c.resetHour != null)
        .map((c) => '${c.resetHour.toString().padLeft(2, '0')}:00${c.carryOver ? '' : ' (no carry over)'}')
        .join(', ');
    final pending = tasks
        .where((t) => !t.isDone && t.reminderAt != null && t.reminderAt!.isAfter(now))
        .length;
    final native = defaultTargetPlatform == TargetPlatform.android
        ? await _lock.diagnostics()
        : <String, String>{};
    return [
      'Tasks: ${tasks.length} (${completed.length} done)',
      'Categories: ${categories.length}',
      'Reminders pending: $pending',
      'Resets: ${resets.isEmpty ? 'none' : resets}',
      'Lock Screen card: ${lockScreen ? 'on' : 'off'}',
      'Shared snapshot: ${snap == null ? 'missing' : '${snap.tasks.length} tasks, updated ${snap.updatedAt}'}',
      'Page: $currentPage',
      'Widget sync: ${_syncPending ? 'retry pending' : 'no known pending error'}',
      'Local recovery: ${recoveries.isEmpty ? 'none this session' : recoveries.join(', ')}',
      if (defaultTargetPlatform == TargetPlatform.android && native.isEmpty)
        'Native diagnostics unavailable',
      for (final entry in native.entries) '${entry.key}: ${entry.value}',
    ].join('\n');
  }

  Future<AndroidSurfaceStatus> surfaceStatus() async =>
      AndroidSurfaceStatus(await _lock.diagnostics());
  Future<void> requestNotifications() => _lock.requestNotifications();
  Future<void> openNotificationSettings() => _lock.notificationSettings();
  Future<bool> requestWidgetPin() => _lock.requestWidgetPin();

  Future<void> _init() async {
    await _bridge.init();
    final existingSnapshot = await _bridge.read();
    if (existingSnapshot != null) {
      WidgetSyncBridge.requireSupportedFormat(existingSnapshot);
    }
    if (await _db.getMeta('seeded') == null) {
      // A lost first-run marker must never overwrite real tasks or custom
      // list names. Seed only a completely empty database.
      if ((await _db.categories()).isEmpty && (await _db.tasks()).isEmpty &&
          !await _db.hasAnyMetadata()) {
        await _seed();
      } else {
        await _db.setMeta('seeded', '1');
        if (!recoveries.contains('first-run marker')) recoveries.add('first-run marker');
      }
    }
    _noteDbRecovery();
    await _healOrphans();
    final preferences = await _db.getMetas([
      'lockScreen', 'hideTaskTitles', 'themeMode', 'accent', 'starterGuide',
      for (final k in _textDefaults.keys) 'text_$k',
    ]);
    lockScreen = (preferences['lockScreen'] ?? '0') == '1';
    showStarterGuide = preferences['starterGuide'] == '1';
    hideTaskTitles = (preferences['hideTaskTitles'] ?? '0') == '1';
    themeMode = preferences['themeMode'] ?? 'system';
    accentId = preferences['accent'] ?? 'violet';
    for (final k in _textDefaults.keys) {
      _applyText(k, preferences['text_$k'] ?? _textDefaults[k]!);
    }
    await _reconcile();
    await _reconcileNativeActions(pruneReceipts: true);
    await _dailyReset();
    await _reload();
    if (_db.restoredFromBackup) {
      for (final t in _tasks) {
        if (t.reminderAt != null) await _syncReminder(t);
      }
    }
    final backedUp = await _checkpoint();
    await _publish(backedUp: backedUp);
    if (lockScreen) await _lock.start(requestPermission: false);
    if (_bridge.usesNativeJournal) {
      await _reminders.restorePending();
    }
    ready = true;
    initError = null;
    notifyListeners();
  }

  /// Call when the app returns to the foreground.
  Future<void> onResume() async {
    if (_disposed) return;
    if (!ready) {
      // A start that failed (say the database was briefly locked) gets another
      // chance whenever the app comes back, with no loading screen.
      if (initError != null) await retry();
      return;
    }
    try {
      await _apply(() async {});
      if (lockScreen) await _lock.start(requestPermission: false);
    } catch (e, st) {
      _report('resume', e, st); // never let a lifecycle callback throw
    }
  }

  Future<void> _reload() async {
    final nextCategories = await _db.categories();
    final nextTasks = await _db.tasks();
    if (nextTasks.any((t) => t.hasUnreadableDates) &&
        !recoveries.contains('task dates')) {
      recoveries.add('task dates');
      operationError = 'Some task dates could not be read. Tasks and original date values were preserved.';
      _log('[planner] recovered: unreadable task date fields');
    }
    final nextPage = int.tryParse(await _db.getMeta('currentPage') ?? '') ?? 0;
    final open = <String, List<Task>>{};
    final completed = <Task>[];
    for (final task in nextTasks) {
      if (task.isDone) {
        completed.add(task);
      } else {
        (open[task.categoryId] ??= []).add(task);
      }
    }
    categories = nextCategories;
    _tasks = nextTasks;
    _openByCategory = open;
    _completed = completed;
    currentPage = nextPage;
  }

  // -------------------------------------------------------------------- sync

  void _noteBadSnapshot() {
    recoveries.add('snapshot');
    _log('[planner] recovered: unreadable shared snapshot replaced from the database');
  }

  Future<bool> _checkpoint() async {
    try {
      await _db.checkpoint();
      return true;
    } catch (e, st) {
      operationError = e is UnsupportedPlannerFormat
          ? 'Saved locally, but an incompatible backup was preserved.'
          : 'Saved locally, but the backup could not be updated.';
      _report('backup', e, st);
      notifyListeners();
      return false;
    }
  }

  Future<void> _publish({required bool backedUp}) async {
    try {
      final markers = await _db.getMetas(
          categories.map((c) => 'lastReset_${c.id}'));
      final resetDays = <String, String?>{
        for (final c in categories) c.id: markers['lastReset_${c.id}'],
      };
      final json = WidgetSyncBridge.encode(
        updatedAt: _now(),
        currentPage: currentPage,
        categories: categories,
        tasks: _tasks,
        resetDays: resetDays,
        appliedNativeActions: _nativeAcks.toList(),
        appTitle: appTitle,
        hideTaskTitles: hideTaskTitles,
        journalBacked: _bridge.usesNativeJournal,
        lockScreenEnabled: lockScreen,
      );
      await _bridge.write(json);
      await _db.setMeta('lastWrittenJson', json);
      if (_bridge.usesNativeJournal) {
        // A very short reminder must not fire against an older snapshot that
        // does not yet contain its task (or still marks it complete).
        final current = {for (final t in _tasks) t.id: t};
        for (final staged in _deferredSchedules.values.toList()) {
          final t = current[staged.id];
          if (t == null || t.isDone || t.reminderAt == null ||
              t.reminderAt != staged.reminderAt) {
            _deferredSchedules.remove(staged.id);
            continue;
          }
          final at = t.reminderAt!;
          if (_now().difference(at) <= const Duration(hours: 24)) {
            await _reminders.schedule(t.id, at,
                ReminderBridge.textFor(t.title, hide: hideTaskTitles));
          }
          _deferredSchedules.remove(t.id);
        }
        // Repair missing/stale native reminder records after interrupted writes.
        await _reminders.reconcilePending([
          for (final t in _tasks)
            if (!t.isDone && t.reminderAt != null)
              {'id': t.id, 'at': t.reminderAt!.millisecondsSinceEpoch,
               'title': ReminderBridge.textFor(t.title, hide: hideTaskTitles)},
        ]);
      }
      if (backedUp && _nativeAcks.isNotEmpty) {
        final ids = _nativeAcks.toList();
        await _bridge.acknowledgeNativeActions(ids);
        _nativeAcks.removeAll(ids);
        await _db.forgetNativeReceipts(ids);
      }
      if (lockScreen && !_bridge.usesNativeJournal) await _lock.refresh();
      _syncPending = !backedUp;
    } catch (e, st) {
      _syncPending = true;
      // The authoritative DB write is already committed. Keep receipts and
      // journal entries until the next successful publish; do not re-add tasks.
      operationError = 'Saved locally, but widget sync could not finish. It will retry.';
      _report('widget sync', e, st);
      notifyListeners();
    }
  }

  /// If the shared snapshot differs from what the app last wrote, a widget or
  /// lock-screen action changed it. Native layers only toggle `isDone` and
  /// `currentPage`, so only those are merged back into SQLite.
  Future<void> _reconcile() async {
    final raw = await _bridge.read();
    final last = await _db.getMeta('lastWrittenJson');
    if (raw == null) return;
    WidgetSyncBridge.requireSupportedFormat(raw);
    if (raw == last) return;
    final snap = WidgetSyncBridge.parse(raw);
    if (snap == null) {
      // Unreadable, e.g. cut short by a native write that was killed. SQLite is
      // the source of truth, so drop it and write a fresh snapshot right away.
      _noteBadSnapshot();
      return;
    }

    // On Android the snapshot is an output, not another writer. A crash
    // between native commit and updating lastWrittenJson must not restore an
    // older app copy over SQLite. Legacy pre-journal snapshots still migrate.
    if (_bridge.usesNativeJournal && snap.nativeJournalVersion > 0) return;

    final local = {for (final t in await _db.tasks()) t.id: t};
    final changed = <Task>[];
    for (final s in snap.tasks) {
      final l = local[s.id];
      if (l != null && WidgetSyncBridge.nativeWins(l, s)) {
        changed.add(l.copyWith(
            isDone: s.isDone, revision: s.revision, updatedAtMs: s.updatedAtMs));
      }
    }
    await _db.transaction((txn) async {
      if (changed.isNotEmpty) await txn.saveTasks(changed, keepStamps: true);
      await txn.setMeta('currentPage', '${snap.currentPage}');
      await txn.setMeta('lastWrittenJson', raw);
    });
    for (final t in changed) {
      await _syncReminder(t);
    }
  }

  /// Apply persisted Android actions in order, with a receipt committed in
  /// the same transaction as each change. A crash before acknowledgment
  /// cannot replay an old toggle over a newer app edit.
  Future<void> _reconcileNativeActions({bool pruneReceipts = false}) async {
    List<Map<String, dynamic>> actions;
    try {
      actions = await _bridge.readNativeActions();
    } catch (e, st) {
      operationError = 'Widget changes could not be read. They will retry.';
      _report('native journal read', e, st);
      notifyListeners();
      rethrow;
    }
    if (pruneReceipts && _bridge.usesNativeJournal) {
      // If the process died after a native acknowledgment but before removing
      // SQLite receipts, those IDs can never be replayed by the journal.
      await _db.pruneNativeReceipts({
        for (final action in actions) if (action['id'] is String) action['id'] as String,
      });
    }
    if (actions.isEmpty) return;
    final changed = <String, Task>{};
    final accepted = <String>{};
    await _db.transaction((txn) async {
      final receipts = await txn.getMetas([
        for (final a in actions) if (a['id'] is String) 'nativeAction_${a['id']}',
      ]);
      for (final a in actions) {
        final id = a['id'];
        if (id is! String || id.isEmpty || id.length > 100) {
          throw const FormatException('Invalid journal ID');
        }
        final key = 'nativeAction_$id';
        if (receipts[key] == null) {
          final kind = a['kind'];
          if (kind == 'done' && a['taskId'] is String && a['done'] is bool) {
            final t = await txn.task(a['taskId'] as String);
            if (t != null && t.isDone != a['done']) {
              final next = t.copyWith(isDone: a['done'] as bool);
              await txn.saveTasks([next]);
              changed[next.id] = next;
            }
          } else if (kind == 'page' && a['page'] is int) {
            await txn.setMeta('currentPage', '${max(0, a['page'] as int)}');
          } else if (kind == 'reset' && a['categoryId'] is String &&
              a['day'] is String && a['hour'] is int &&
              _validDayKey(a['day'] as String)) {
            for (final c in await txn.categories()) {
              if (c.id == a['categoryId'] && c.resetHour == a['hour']) {
                for (final t in await _resetCategory(txn, c, a['day'] as String)) {
                  changed[t.id] = t;
                }
                break;
              }
            }
          } else {
            throw const FormatException('Unknown journal action');
          }
          await txn.setMeta(key, '1');
          receipts[key] = '1';
        }
        accepted.add(id);
      }
    });
    _nativeAcks.addAll(accepted);
    for (final t in changed.values) {
      await _syncReminder(t);
    }
  }

  // ------------------------------------------------------------- daily reset

  bool _validDayKey(String key) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) return false;
    final parsed = DateTime.tryParse(key);
    if (parsed == null) return false;
    return _dayKey(parsed, 0) == key;
  }

  String _dayKey(DateTime now, int hour) {
    // Wall-clock fields (the constructor normalises a negative hour), so a
    // daylight-saving change can't move the boundary by an hour.
    final s = DateTime.utc(now.year, now.month, now.day - (now.hour < hour ? 1 : 0));
    return '${s.year}-${s.month.toString().padLeft(2, '0')}-'
        '${s.day.toString().padLeft(2, '0')}';
  }

  /// Tasks whose list no longer exists (e.g. a partial restore) would be
  /// invisible everywhere, so they move back to Tasks.
  Future<void> _healOrphans() async {
    final existing = await _db.categories();
    final ids = {for (final c in existing) c.id};
    final missing = _defaultCategories.where((c) => !ids.contains(c.id)).toList();
    if (missing.isNotEmpty) {
      await _db.saveCategories(missing);
      ids.addAll(missing.map((c) => c.id));
      if (!recoveries.contains('categories')) recoveries.add('categories');
    }
    final fixed = [
      for (final t in await _db.tasks())
        if (!ids.contains(t.categoryId)) t.copyWith(categoryId: 'tasks'),
    ];
    if (fixed.isNotEmpty) await _db.saveTasks(fixed);
  }

  /// Every list can have its own reset hour. After that hour, finished tasks in
  /// the list become unfinished again. Unfinished tasks are never deleted: with
  /// the list's carry-over on they stay, with it off they move to Tasks.
  Future<void> _dailyReset() async {
    final now = _now();
    // Most taps occur nowhere near a reset boundary. Avoid acquiring a
    // write transaction on every tap when no category needs a reset.
    var due = false;
    final resettable = (await _db.categories()).where((c) => c.resetHour != null);
    final markers = await _db.getMetas(resettable.map((c) => 'lastReset_${c.id}'));
    for (final c in resettable) {
      final hour = c.resetHour!;
      final last = markers['lastReset_${c.id}'];
      if (last == null || !_validDayKey(last) || _dayKey(now, hour).compareTo(last) > 0) {
        due = true;
        break;
      }
    }
    if (!due) return;
    // One transaction: the "reset done" marker and the task changes it stands
    // for are saved together or not at all.
    final changed = <Task>[];
    await _db.transaction((txn) async {
      for (final c in await txn.categories()) {
        final hour = c.resetHour;
        if (hour != null) changed.addAll(await _resetCategory(txn, c, _dayKey(now, hour)));
      }
    });
    for (final t in changed) {
      if (t.reminderAt != null) await _syncReminder(t);
    }
  }

  Future<List<Task>> _resetCategory(PlannerTxn txn, Category c, String day) async {
    final metaKey = 'lastReset_${c.id}';
    final raw = await txn.getMeta(metaKey);
    final last = raw != null && _validDayKey(raw) ? raw : null;
    if (last != null && day.compareTo(last) <= 0) return [];
    await txn.setMeta(metaKey, day);
    // Without a trustworthy prior day, initialize without changing tasks.
    if (last == null) return [];
    final changed = <Task>[];
    for (final t in await txn.tasksInCategory(c.id)) {
      if (t.isDone) {
        changed.add(t.copyWith(isDone: false));
      } else if (!c.carryOver && c.id != 'tasks') {
        changed.add(t.copyWith(categoryId: 'tasks'));
      }
    }
    if (changed.isNotEmpty) await txn.saveTasks(changed);
    return changed;
  }

  /// Called periodically only while foregrounded; avoid writing every tick.
  Future<void> checkDailyReset() async {
    if (_disposed || !ready) return;
    try {
      final now = _now();
      final resettable = categories.where((c) => c.resetHour != null);
      final markers = await _db.getMetas(resettable.map((c) => 'lastReset_${c.id}'));
      for (final c in resettable) {
        final hour = c.resetHour!;
        final last = markers['lastReset_${c.id}'];
        if (last == null || !_validDayKey(last) || _dayKey(now, hour).compareTo(last) > 0) {
          await onResume();
          return;
        }
      }
    } catch (e, st) {
      _report('foreground reset', e, st);
    }
  }

  /// While foregrounded, receive external actions even without a lifecycle
  /// transition (split screen, notification shade, launcher overlays).
  Future<void> checkNativeChanges() async {
    if (_disposed || !ready || !_bridge.usesNativeJournal || _checkingNative) return;
    _checkingNative = true;
    try {
      if (_syncPending || (await _bridge.readNativeActions()).isNotEmpty) {
        await _apply(() async {});
      }
    } catch (e, st) {
      _report('foreground native sync', e, st);
    } finally {
      _checkingNative = false;
    }
  }

  // --------------------------------------------------------------- mutations

  /// Tail of the mutation queue. Every mutation runs through it, strictly one
  /// at a time, so two taps can never interleave at an `await`.
  Future<void> _pending = Future<void>.value();

  Future<void> _apply(Future<void> Function() work,
      {Future<void> Function()? beforeReconcile}) {
    final run = _pending.then((_) => _applyNow(work, beforeReconcile: beforeReconcile));
    // The tail never carries an error: one failed mutation must not block the
    // ones queued behind it. The caller still gets its own error through `run`.
    _pending = run.catchError((Object e, StackTrace st) {
      operationError = 'Could not save a change. Please try again.';
      _report('mutation', e, st);
      notifyListeners();
    });
    return run;
  }

  Future<void> _applyNow(Future<void> Function() work,
      {Future<void> Function()? beforeReconcile}) async {
    if (_initializing != null) await _initializing;
    if (!ready) throw StateError('Planner has not finished opening');
    if (beforeReconcile != null) await beforeReconcile();
    // A widget or lock-screen tap may have changed the shared snapshot since
    // the app last wrote it. Merge that first so this write can't undo it.
    await _reconcile();
    await _reconcileNativeActions();
    // A user action at the reset boundary belongs to the new day, even if the
    // foreground timer has not fired yet. Native actions carry their own
    // preceding reset marker and are reconciled before this check.
    await _dailyReset();
    await _reload();
    await work();
    // A native tap that landed while the work ran is merged before this
    // snapshot is written, so publishing can't overwrite it.
    try {
      await _reconcile();
      await _reconcileNativeActions();
      await _reload();
    } catch (e, st) {
      // Work above may already be committed. Do not tell the caller it failed
      // or replace native state with an un-reconciled snapshot.
      _syncPending = true;
      operationError = 'Saved locally. Widget sync will retry.';
      _report('post-mutation reconcile', e, st);
      try {
        await _reload();
      } catch (reloadError, reloadStack) {
        _report('post-commit reload', reloadError, reloadStack);
      }
      await _checkpoint();
      notifyListeners();
      return;
    }
    final backedUp = await _checkpoint();
    notifyListeners();
    await _publish(backedUp: backedUp);
  }

  int _lastStamp = 0;

  /// Strictly increasing microsecond stamp for ids and creation times, so two
  /// rows never share one even with a coarse or frozen clock.
  int _stamp() {
    var us = _now().microsecondsSinceEpoch;
    if (us <= _lastStamp) us = _lastStamp + 1;
    return _lastStamp = us;
  }

  /// Keeps the native alarm in step with the task: only open tasks with a
  /// future reminder are scheduled.
  Future<void> _syncReminder(Task t) async {
    final at = t.reminderAt;
    if (at != null && !t.isDone && at.isAfter(_now())) {
      if (_bridge.usesNativeJournal) {
        for (final previous in _tasks) {
          if (previous.id == t.id) {
            if (previous.reminderAt != null && previous.reminderAt != at) {
              await _cancelReminder(t.id);
            }
            break;
          }
        }
        _deferredSchedules[t.id] = t;
      } else {
        await _reminders.schedule(
            t.id, at, ReminderBridge.textFor(t.title, hide: hideTaskTitles));
      }
    } else if (!_bridge.usesNativeJournal || at == null || t.isDone) {
      // On Android an overdue open reminder may be in a bounded native retry.
      // Reconciliation can retain it if still valid or cancel if its date changed.
      _deferredSchedules.remove(t.id);
      await _cancelReminder(t.id);
    } else {
      // An overdue edit must not leave a stale, not-yet-published schedule.
      final queued = _deferredSchedules[t.id];
      if (queued != null && queued.reminderAt != at) {
        _deferredSchedules.remove(t.id);
      }
    }
  }

  Future<void> _cancelReminder(String id) async {
    try {
      await _reminders.cancel(id);
    } catch (e, st) {
      // The local edit is already committed. Reconciliation retries the
      // cancellation rather than misreporting the edit as a failed save.
      _syncPending = true;
      _report('reminder cancellation', e, st);
    }
  }

  Future<void> toggleTask(String id) => _apply(() async {
        // A later queued swipe may already hide this row from the UI.
        // Mutation order must use canonical data, not the optimistic view.
        final ti = _tasks.indexWhere((t) => t.id == id);
        if (ti < 0) return;
        final t = _tasks[ti];
        final updated = t.copyWith(isDone: !t.isDone);
        await _db.saveTasks([updated]);
        await _syncReminder(updated);
      });

  Future<void> addTask({
    required String title,
    required String categoryId,
    bool important = false,
    DateTime? due,
    DateTime? reminderAt,
    String? tag,
  }) {
    // Taken when the tap happens, not when the queue gets to it, so a slow
    // write can't stretch the window between two taps.
    final submitted = _now();
    // Encode separate fields, not a delimiter-joined string: user text and
    // tags can contain any delimiter (including the old pipe separator).
    final key = jsonEncode([
      categoryId,
      title.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase(),
      important,
      due?.millisecondsSinceEpoch,
      reminderAt?.millisecondsSinceEpoch,
      tag,
    ]);
    return _apply(() async {
        final prev = _lastAddAt;
        if (prev != null &&
            key == _lastAddKey &&
            submitted.difference(prev).abs() < _duplicateWindow) {
          return; // the same task submitted again by a double tap
        }
        if (title.trim().isEmpty || !categories.any((c) => c.id == categoryId)) {
          throw ArgumentError('Invalid task or list');
        }
        final stamp = _stamp();
        final now = DateTime.fromMicrosecondsSinceEpoch(stamp, isUtc: true);
        final task = Task(
          id: _uniqueId('t', stamp),
          title: title,
          categoryId: categoryId,
          createdAt: now,
          isImportant: important || categoryId == 'important',
          hasDate: due != null,
          hasReminder: reminderAt != null,
          tagLabel: tag,
          dueDate: due,
          reminderAt: reminderAt,
        );
        await _db.saveTasks([task]);
        _lastAddAt = submitted;
        _lastAddKey = key;
        await _syncReminder(task);
      });
  }

  DateTime? _lastAddAt;
  String? _lastAddKey;
  static const _duplicateWindow = Duration(seconds: 1);

  Future<void> updateTask(
    String id, {
    required String title,
    required String categoryId,
    bool important = false,
    DateTime? due,
    DateTime? reminderAt,
    String? tag,
  }) =>
      _apply(() async {
        // A later queued swipe may already hide this row from the UI.
        // Mutation order must use canonical data, not the optimistic view.
        final ti = _tasks.indexWhere((t) => t.id == id);
        if (ti < 0) return;
        final t = _tasks[ti];
        if (title.trim().isEmpty || !categories.any((c) => c.id == categoryId)) {
          throw ArgumentError('Invalid task or list');
        }
        final updated = t.copyWith(
          title: title,
          categoryId: categoryId,
          isImportant: important || categoryId == 'important',
          tagLabel: tag,
          clearTag: tag == null,
          dueDate: due,
          clearDue: due == null,
          reminderAt: reminderAt,
          clearReminder: reminderAt == null,
        );
        await _db.saveTasks([updated]);
        await _syncReminder(updated);
      });

  /// Removes the row from memory first: a swiped Dismissible must leave the
  /// tree on the next frame, before the database round trip finishes.
  Future<Task?> deleteTask(String id) async {
    if (!_pendingDeletes.add(id)) return null;
    Task? deleted;
    notifyListeners();
    try {
      await _apply(() async {
        for (final t in _tasks) {
          if (t.id == id) { deleted = t; break; }
        }
        await _db.deleteTask(id);
        _deferredSchedules.remove(id);
        await _cancelReminder(id);
      });
      return deleted;
    } finally {
      _pendingDeletes.remove(id);
      notifyListeners();
    }
  }

  Future<void> restoreTask(Task deleted) => _apply(() async {
    if (_tasks.any((t) => t.id == deleted.id)) return;
    final restored = categories.any((c) => c.id == deleted.categoryId)
        ? deleted : deleted.copyWith(categoryId: 'tasks');
    await _db.saveTasks([restored]);
    await _syncReminder(restored);
  });

  /// Restrict a confirmed bulk deletion to the displayed task IDs, and
  /// recheck completion/recurrence after reconciling native actions.
  Future<void> clearCompleted({Set<String>? taskIds}) => _apply(() async {
    if (taskIds == null) {
      await _db.deleteDoneTasks();
      return;
    }
    final recurring = categories.where((c) => c.resetHour != null).map((c) => c.id).toSet();
    await _db.transaction((txn) async {
      for (final t in _tasks) {
        if (taskIds.contains(t.id) && t.isDone && !recurring.contains(t.categoryId)) {
          await txn.deleteTask(t.id);
        }
      }
    });
  });

  /// The introductory examples are optional. Only original, never-edited
  /// seed rows can be removed by this action; modified or new tasks survive.
  Future<void> finishStarterGuide({required bool removeExamples}) => _apply(() async {
    if (!showStarterGuide) return;
    await _db.transaction((txn) async {
      if (removeExamples) {
        for (final t in _tasks) {
          if (RegExp(r'^t_seed_([1-9]|1[01])$').hasMatch(t.id) &&
              t.revision == 1 && !t.isDone) {
            await txn.deleteTask(t.id);
          }
        }
      }
      await txn.setMeta('starterGuide', '0');
    });
    showStarterGuide = false;
  });

  Future<void> toggleCollapsed(String categoryId) => _apply(() async {
        final ci = categories.indexWhere((c) => c.id == categoryId);
        if (ci < 0) return;
        final c = categories[ci];
        await _db.saveCategories([c.copyWith(isCollapsed: !c.isCollapsed)]);
      });

  Future<void> addCategory(String title) => _apply(() async {
        final now = _stamp();
        await _db.saveCategories([
          Category(
            id: _uniqueId('c', now),
            title: title.trim().isEmpty ? 'New list' : title.trim().characters.take(30).toString(),
            sortOrder: categories.length,
            iconId: 'folder',
          ),
        ]);
      });

  Future<void> reorderCategories(int oldIndex, int newIndex) {
    // Capture the displayed identities at submission, not the indexes of a
    // potentially different list after earlier queued mutations have run.
    final displayed = [...categories];
    if (oldIndex < 0 || oldIndex >= displayed.length ||
        newIndex < 0 || newIndex > displayed.length) return Future.value();
    if (newIndex > oldIndex) newIndex--;
    if (newIndex == oldIndex) return Future.value();
    final moving = displayed.removeAt(oldIndex).id;
    final before = newIndex < displayed.length ? displayed[newIndex].id : null;
    final after = newIndex > 0 ? displayed[newIndex - 1].id : null;
    return _apply(() async {
      final list = [...categories];
      final from = list.indexWhere((c) => c.id == moving);
      if (from < 0) return;
      final item = list.removeAt(from);
      final next = list.indexWhere((c) => c.id == before);
      final previous = list.indexWhere((c) => c.id == after);
      if (before == null) {
        list.add(item);
      } else if (next >= 0) {
        list.insert(next, item);
      } else if (previous >= 0) {
        list.insert(previous + 1, item);
      } else {
        // Both target neighbors disappeared; retaining the current position
        // is safer than moving a different list or throwing a range error.
        return;
      }
      await _db.saveCategories([
        for (var i = 0; i < list.length; i++) list[i].copyWith(sortOrder: i),
      ]);
    });
  }

  /// Built-in categories are protected. Tasks of a deleted custom category move to Tasks.
  Future<void> deleteCategory(String id) => _apply(() async {
        final ci = categories.indexWhere((c) => c.id == id);
        if (ci < 0) return;
        final c = categories[ci];
        if (c.isSystemDefault) return;
        final moved = [
          for (final t in _tasks.where((t) => t.categoryId == id))
            t.copyWith(categoryId: 'tasks'),
        ];
        final rest = [...categories.where((x) => x.id != id)];
        // Move the tasks, drop the list and renumber the rest as one unit.
        await _db.transaction((txn) async {
          if (moved.isNotEmpty) await txn.saveTasks(moved);
          await txn.deleteCategory(id);
          await txn.saveCategories([
            for (var i = 0; i < rest.length; i++) rest[i].copyWith(sortOrder: i),
          ]);
        });
      });

  /// Saves everything the list editor can change. `resetHour == null` turns the
  /// reset off; `colorId == null` clears the colour.
  Future<void> updateList(
    String id, {
    required String title,
    String? iconId,
    String? colorId,
    int? resetHour,
    bool carryOver = true,
  }) =>
      _apply(() async {
        if (resetHour != null && (resetHour < 0 || resetHour > 23)) return;
        final ci = categories.indexWhere((c) => c.id == id);
        if (ci < 0) return;
        final c = categories[ci];
        final name = title.trim().isEmpty ? c.title : title.trim();
        await _db.transaction((txn) async {
        await txn.saveCategories([
          Category(
            id: c.id,
            title: name.characters.take(30).toString(),
            sortOrder: c.sortOrder,
            isCollapsed: c.isCollapsed,
            isSystemDefault: c.isSystemDefault,
            iconId: listIcons.containsKey(iconId) ? iconId : c.iconId,
            colorId: swatches.any((s) => s.id == colorId) ? colorId : null,
            resetHour: resetHour,
            carryOver: carryOver,
          ),
        ]);
        if (resetHour != null && resetHour != c.resetHour) {
          // Count from now, so enabling or moving a reset can't fire one immediately.
          final day = _dayKey(_now(), resetHour);
          final previous = await txn.getMeta('lastReset_$id');
          await txn.setMeta('lastReset_$id',
              previous != null && _validDayKey(previous) && previous.compareTo(day) > 0 ? previous : day);
        }
        });
      });

  Future<void> setAccent(String id) => _apply(() async {
    if (!swatches.any((s) => s.id == id)) return;
    await _db.setMeta('accent', id);
    accentId = id;
  });

  Future<void> setText(String key, String value) => _apply(() async {
    final def = _textDefaults[key];
    if (def == null) return;
    var v = value.trim();
    if (v.isEmpty) v = def;
    v = v.characters.take(40).toString();
    await _db.setMeta('text_$key', v);
    _applyText(key, v);
  });

  Future<void> resetTexts() => _apply(() async {
    await _db.transaction((txn) async {
      for (final e in _textDefaults.entries) {
        await txn.setMeta('text_${e.key}', e.value);
      }
    });
    for (final e in _textDefaults.entries) {
      _applyText(e.key, e.value);
    }
  });

  Future<void> setThemeMode(String mode) => _apply(() async {
    if (mode != 'system' && mode != 'light' && mode != 'dark') return;
    await _db.setMeta('themeMode', mode);
    themeMode = mode;
  });

  Future<void> setHideTaskTitles(bool value) => _apply(() async {
    if (value == hideTaskTitles) return;
    await _db.setMeta('hideTaskTitles', value ? '1' : '0');
    hideTaskTitles = value;
    for (final t in _tasks) {
      if (t.reminderAt != null) await _syncReminder(t);
    }
  }, beforeReconcile: () async {
    if (value && !hideTaskTitles) await _bridge.preparePrivateSurfaces();
  });

  Future<void> setLockScreen(bool value) => _apply(() async {
    await _db.setMeta('lockScreen', value ? '1' : '0');
    lockScreen = value;
    if (value) {
      await _lock.start(requestPermission: false);
    } else {
      await _lock.stop();
    }
  });

  // -------------------------------------------------------------------- seed

  static const _defaultCategories = [
      Category(
          id: 'important',
          title: 'Important Tasks',
          sortOrder: 0,
          isSystemDefault: true,
          iconId: 'star'),
      Category(
          id: 'daily',
          title: 'Daily Tasks',
          sortOrder: 1,
          isSystemDefault: true,
          iconId: 'sun',
          resetHour: 6),
      Category(
          id: 'tasks',
          title: 'Tasks',
          sortOrder: 2,
          isSystemDefault: true,
          iconId: 'list'),
    ];

  Future<void> _seed() => _db.transaction((txn) async {
    await txn.saveCategories(_defaultCategories);
    final base = _now().toUtc();
    var n = 0;
    Task t(String title, String cat,
        {bool important = false, DateTime? due, String? tag}) {
      n++;
      return Task(
        id: 't_seed_$n',
        title: title,
        categoryId: cat,
        createdAt: base.add(Duration(seconds: n)),
        isImportant: important,
        hasDate: due != null,
        dueDate: due,
        tagLabel: tag,
      );
    }

    await txn.saveTasks([
      t('Submit project proposal', 'important',
          important: true, due: base.add(const Duration(days: 1))),
      t('Call the dentist', 'important', important: true),
      t('Drink 2 liters of water', 'daily'),
      t('Morning stretch', 'daily'),
      t('Read 20 pages', 'daily'),
      t("Review tomorrow's plan", 'daily'),
      t('Buy groceries', 'tasks', tag: 'Home'),
      t('Reply to pending emails', 'tasks'),
      t('Book flight tickets', 'tasks', due: base.add(const Duration(days: 3))),
      t('Pay electricity bill', 'tasks'),
      t('Clean the desk', 'tasks', tag: 'Home'),
    ]);
    await txn.setMeta('seeded', '1');
    await txn.setMeta('starterGuide', '1');
  });
}
