import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class PlannerDb {
  PlannerDb({this.path});

  /// Override for tests (e.g. inMemoryDatabasePath). Null = the app's default file.
  final String? path;
  Database? _db;

  /// Time source for task stamps. The store sets this to its own clock.
  DateTime Function() clock = DateTime.now;

  Future<PlannerTxn> get _ops async => PlannerTxn._(await _database, clock);

  /// Set when an unreadable database file was set aside and replaced by a fresh
  /// one. The damaged file and any sidecars still present after SQLite closes
  /// are saved next to it as `<name>.corrupt.<ms>` for manual recovery.
  /// SQLite itself may remove an invalid WAL during open/close.
  String? quarantinedAs;

  Future<Database>? _opening;

  Future<Database> get _database {
    final open = _db;
    if (open != null) return Future.value(open);
    return _opening ??= _openRecovering().then((d) {
      _db = d;
      _opening = null;
      return d;
    }, onError: (Object e, StackTrace st) {
      _opening = null; // a later call may try again (e.g. after a transient lock)
      Error.throwWithStackTrace(e, st);
    });
  }

  Future<Database> _openRecovering() async {
    final file = path ?? p.join(await getDatabasesPath(), 'planner.db');
    Database? d;
    try {
      d = await _open(file);
      await _checkIntegrity(d);
      return d;
    } catch (e) {
      // Only a damaged file is replaced. Anything else (locked, disk full,
      // permissions) is rethrown: the data may be fine and a retry can work.
      // Do not move a database while its handle is still open.
      await d?.close();
      if (!_looksCorrupt(e) || file == inMemoryDatabasePath) rethrow;
      await _quarantine(file);
      final recovered = await _open(file);
      try {
        await _checkIntegrity(recovered);
        return recovered;
      } catch (_) {
        await recovered.close();
        rethrow;
      }
    }
  }

  Future<void> _checkIntegrity(Database d) async {
    final rows = await d.rawQuery('PRAGMA quick_check(1)');
    final result = rows.isEmpty ? 'ok' : '${rows.first.values.first}';
    if (result != 'ok') {
      throw const FormatException('database disk image is malformed');
    }
  }

  /// Open-time errors only (no user data is involved yet), so matching on the
  /// text of SQLite's own corruption messages is safe.
  static bool _looksCorrupt(Object e) {
    if (e is! DatabaseException && e is! FormatException) return false;
    final m = e.toString().toLowerCase();
    return m.contains('not a database') ||
        m.contains('malformed') ||
        m.contains('database corrupt') ||
        m.contains('sqlite_corrupt') ||
        m.contains('sqlite_notadb');
  }

  Future<void> _quarantine(String file) async {
    // Move the main file last: if preserving a sidecar fails, leave the main
    // file in place. SQLite may already have removed invalid sidecars itself.
    const suffixes = ['-wal', '-shm', '-journal', ''];
    final base = '$file.corrupt.${clock().millisecondsSinceEpoch}';
    var target = base;
    var serial = 0;
    // A repeated recovery or a clock rollback must not overwrite a previous
    // quarantine (including a backup that consists of sidecars only).
    while (true) {
      var occupied = false;
      for (final suffix in suffixes) {
        if (await FileSystemEntity.type('$target$suffix', followLinks: false) !=
            FileSystemEntityType.notFound) {
          occupied = true;
          break;
        }
      }
      if (!occupied) break;
      target = '$base.${++serial}';
    }

    final moved = <String>[];
    try {
      for (final suffix in suffixes) {
        final source = File('$file$suffix');
        if (suffix.isNotEmpty && !await source.exists()) continue;
        await source.rename('$target$suffix');
        moved.add(suffix);
      }
    } catch (_) {
      // Never delete a file on quarantine failure. Restore any moved sidecars
      // if possible; if restoration also fails, keep the archived bytes.
      for (final suffix in moved.reversed) {
        try {
          await File('$target$suffix').rename('$file$suffix');
        } catch (_) {}
      }
      rethrow;
    }
    quarantinedAs = target;
  }

  Future<Database> _open(String dbPath) async {
    return openDatabase(
      dbPath,
      singleInstance: path == null,
      version: 4,
      onUpgrade: (d, oldV, newV) async {
        if (oldV < 2) {
          await d.execute('ALTER TABLE tasks ADD COLUMN dueAt TEXT');
          await d.execute('ALTER TABLE tasks ADD COLUMN reminderAt TEXT');
        }
        if (oldV < 4) {
          await d.execute('ALTER TABLE tasks ADD COLUMN revision INTEGER NOT NULL DEFAULT 0');
          await d.execute('ALTER TABLE tasks ADD COLUMN updatedAt INTEGER NOT NULL DEFAULT 0');
        }
        if (oldV < 3) {
          await d.execute('ALTER TABLE categories ADD COLUMN iconId TEXT');
          await d.execute('ALTER TABLE categories ADD COLUMN colorId TEXT');
          await d.execute('ALTER TABLE categories ADD COLUMN resetHour INTEGER');
          await d.execute('ALTER TABLE categories ADD COLUMN carryOver INTEGER NOT NULL DEFAULT 1');
          await d.execute("UPDATE categories SET iconId = CASE id WHEN 'important' THEN 'star' WHEN 'daily' THEN 'sun' WHEN 'tasks' THEN 'list' ELSE 'folder' END, resetHour = CASE id WHEN 'daily' THEN 6 ELSE NULL END");
        }
      },
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE categories('
            'id TEXT PRIMARY KEY, title TEXT NOT NULL, sortOrder INTEGER NOT NULL, '
            'isCollapsed INTEGER NOT NULL, isSystemDefault INTEGER NOT NULL, '
            'iconId TEXT, colorId TEXT, resetHour INTEGER, '
            'carryOver INTEGER NOT NULL DEFAULT 1)');
        await d.execute('CREATE TABLE tasks('
            'id TEXT PRIMARY KEY, title TEXT NOT NULL, categoryId TEXT NOT NULL, '
            'isDone INTEGER NOT NULL, isImportant INTEGER NOT NULL, '
            'hasReminder INTEGER NOT NULL, hasDate INTEGER NOT NULL, '
            'tagLabel TEXT, createdAt TEXT NOT NULL, dueAt TEXT, reminderAt TEXT, '
            'revision INTEGER NOT NULL DEFAULT 0, updatedAt INTEGER NOT NULL DEFAULT 0)');
        await d.execute(
            'CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)');
      },
    );
  }

  Future<List<Category>> categories() async =>
      (await _ops).categories();

  Future<List<Task>> tasks() async => (await _ops).tasks();

  Future<void> saveCategories(List<Category> list) async =>
      (await _ops).saveCategories(list);

  Future<void> saveTasks(List<Task> list, {bool keepStamps = false}) async =>
      (await _ops).saveTasks(list, keepStamps: keepStamps);

  Future<void> deleteTask(String id) async =>
      (await _ops).deleteTask(id);

  Future<void> deleteDoneTasks() async =>
      (await _ops).deleteDoneTasks();

  Future<void> deleteCategory(String id) async =>
      (await _ops).deleteCategory(id);

  Future<String?> getMeta(String key) async =>
      (await _ops).getMeta(key);

  Future<void> setMeta(String key, String value) async =>
      (await _ops).setMeta(key, value);

  /// Runs [action] atomically: if it throws, nothing it wrote is kept.
  ///
  /// Inside [action] use only the [PlannerTxn] it is given, never this object.
  /// sqflite holds the database for the whole transaction, so a call on `this`
  /// would wait for the transaction to finish and deadlock.
  Future<T> transaction<T>(Future<T> Function(PlannerTxn txn) action) async {
    final d = await _database;
    return d.transaction((t) => action(PlannerTxn._(t, clock)));
  }
}

/// The database operations, bound either to the database itself or to one open
/// transaction. Instances are only created by [PlannerDb].
class PlannerTxn {
  PlannerTxn._(this._e, this._clock);
  final DatabaseExecutor _e;
  final DateTime Function() _clock;

  Future<List<Category>> categories() async {
    final rows = await _e.query('categories', orderBy: 'sortOrder ASC');
    return rows.map(Category.fromRow).toList();
  }

  Future<List<Task>> tasks() async {
    final rows = await _e.query('tasks', orderBy: 'createdAt ASC, id ASC');
    return rows.map(Task.fromRow).toList();
  }

  Future<void> saveCategories(List<Category> list) async {
    final b = _e.batch();
    for (final c in list) {
      b.insert('categories', c.toRow(),
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await b.commit(noResult: true);
  }

  /// Stamps every row so merges can tell which copy is newer: a new or changed
  /// task gets `revision + 1` and the current time, an unchanged one keeps the
  /// stamp it has. [keepStamps] stores the rows exactly as given, which is how
  /// a native edit (it carries its own revision) is imported.
  Future<void> saveTasks(List<Task> list, {bool keepStamps = false}) async {
    if (list.isEmpty) return;
    final rows = keepStamps ? list : await _stamped(list);
    final b = _e.batch();
    for (final t in rows) {
      b.insert('tasks', t.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await b.commit(noResult: true);
  }

  Future<List<Task>> _stamped(List<Task> list) async {
    final old = <String, Task>{};
    for (var i = 0; i < list.length; i += 400) {
      final ids = [for (final t in list.skip(i).take(400)) t.id];
      final found = await _e.query('tasks',
          where: 'id IN (${List.filled(ids.length, '?').join(',')})',
          whereArgs: ids);
      for (final r in found) {
        final t = Task.fromRow(r);
        old[t.id] = t;
      }
    }
    final nowMs = _clock().millisecondsSinceEpoch;
    return [
      for (final t in list)
        () {
          final o = old[t.id];
          if (o == null) {
            return t.copyWith(revision: t.revision + 1, updatedAtMs: nowMs);
          }
          return _sameContent(o, t)
              ? t.copyWith(revision: o.revision, updatedAtMs: o.updatedAtMs)
              : t.copyWith(
                  revision: math.max(o.revision, t.revision) + 1,
                  updatedAtMs: nowMs);
        }(),
    ];
  }

  static bool _sameContent(Task a, Task b) {
    final x = a.toRow()..remove('revision')..remove('updatedAt');
    final y = b.toRow()..remove('revision')..remove('updatedAt');
    return x.length == y.length && x.keys.every((k) => x[k] == y[k]);
  }

  Future<void> deleteTask(String id) =>
      _e.delete('tasks', where: 'id = ?', whereArgs: [id]);

  Future<void> deleteDoneTasks() => _e.delete('tasks', where: 'isDone = 1');

  Future<void> deleteCategory(String id) =>
      _e.delete('categories', where: 'id = ?', whereArgs: [id]);

  Future<String?> getMeta(String key) async {
    final rows = await _e.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) async {
    await _e.insert('meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
