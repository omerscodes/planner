import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// An intact but unsupported schema/backup is not corruption. Never reset it.
class UnsupportedPlannerFormat implements Exception {
  const UnsupportedPlannerFormat(this.reason);
  final String reason;
  @override
  String toString() => 'UnsupportedPlannerFormat: $reason';
}

class PlannerDb {
  static const schemaVersion = 4;
  static const _categoryV1 = <String>{
    'id', 'title', 'sortOrder', 'isCollapsed', 'isSystemDefault',
  };
  static const _categoryV3 = <String>{
    'iconId', 'colorId', 'resetHour', 'carryOver',
  };
  static const _taskV1 = <String>{
    'id', 'title', 'categoryId', 'isDone', 'isImportant', 'hasReminder',
    'hasDate', 'tagLabel', 'createdAt',
  };
  static const _taskV2 = <String>{'dueAt', 'reminderAt'};
  static const _taskV4 = <String>{'revision', 'updatedAt'};

  static Set<String> _categoryColumns(int version) => {
    ..._categoryV1, if (version >= 3) ..._categoryV3,
  };
  static Set<String> _taskColumns(int version) => {
    ..._taskV1, if (version >= 2) ..._taskV2,
    if (version >= 4) ..._taskV4,
  };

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
  bool restoredFromBackup = false;
  String? _filePath;

  Future<Database>? _opening;
  int? _checkpointGeneration;
  final _slotStats = <String, FileStat>{};
  Future<void> _checkpointTail = Future.value();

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
    _filePath = file;
    Database? d;
    try {
      d = await _open(file);
      await _checkIntegrity(d);
      await _checkSchema(d, schemaVersion);
      await _restoreIfEmpty(d, file);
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
        await _checkSchema(recovered, schemaVersion);
        await _restoreIfEmpty(recovered, file);
        return recovered;
      } catch (_) {
        await recovered.close();
        rethrow;
      }
    }
  }

  Future<void> _checkIntegrity(Database d) async {
    final rows = await d.rawQuery('PRAGMA quick_check(1)');
    if (rows.isEmpty || rows.first.values.isEmpty) {
      throw StateError('SQLite integrity result unavailable');
    }
    final result = '${rows.first.values.first}';
    if (result != 'ok') {
      throw const FormatException('database disk image is malformed');
    }
  }

  // Check the known shape before any migration or mutation. An unexpected
  // column must not be silently erased by INSERT OR REPLACE during a downgrade
  // or an incorrectly versioned future schema. Unrelated SQLite system tables
  // and indexes are left alone.
  Future<void> _checkSchema(DatabaseExecutor d, int version) async {
    if (version < 1 || version > schemaVersion) {
      throw const UnsupportedPlannerFormat('database schema version');
    }
    final expected = <String, Set<String>>{
      'categories': _categoryColumns(version),
      'tasks': _taskColumns(version),
      'meta': {'key', 'value'},
    };
    for (final table in expected.entries) {
      final rows = await d.rawQuery('PRAGMA table_info(${table.key})');
      final names = rows.map((row) => row['name']).toSet();
      final pk = table.key == 'meta' ? 'key' : 'id';
      if (names.length != table.value.length ||
          !names.containsAll(table.value) ||
          rows.where((r) => r['name'] == pk && r['pk'] == 1).length != 1 ||
          rows.where((r) => (r['pk'] as int) > 0).length != 1) {
        throw UnsupportedPlannerFormat('unexpected ${table.key} schema');
      }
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

  /// Close a test or explicitly retired database before moving its files.
  Future<void> close() async {
    final opening = _opening;
    if (opening != null) await opening;
    await _checkpointTail;
    final current = _db;
    _db = null;
    _checkpointGeneration = null;
    _slotStats.clear();
    await current?.close();
  }

  /// Save a consistent local checkpoint to one of two independently replaced slots.
  Future<void> checkpoint() {
    // One private writer; serialize overlapping requests and only advance the
    // generation after a successful flushed, atomic replacement.
    final run = _checkpointTail.then((_) => _writeCheckpoint());
    _checkpointTail = run.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return run;
  }

  Future<void> _writeCheckpoint() async {
    final d = await _database;
    final file = _filePath;
    if (file == null || file == inMemoryDatabasePath) return;
    // Re-scan only if a slot has appeared or changed outside the private
    // checkpoint writer. A normal task edit avoids re-parsing full backups.
    var scan = _checkpointGeneration == null;
    for (var slot = 0; slot < 2; slot++) {
      final name = '$file.backup.$slot.json';
      final stat = await File(name).stat();
      final prior = _slotStats[name];
      if (prior == null || stat.type != prior.type || stat.size != prior.size ||
          stat.modified != prior.modified || stat.changed != prior.changed) {
        scan = true;
      }
    }
    if (scan) {
      final previous = await _readBackups(file);
      _checkpointGeneration = math.max(
          _checkpointGeneration ?? 0, previous.isEmpty ? 0 : previous.first.generation);
      for (var slot = 0; slot < 2; slot++) {
        final name = '$file.backup.$slot.json';
        _slotStats[name] = await File(name).stat();
      }
    }
    final generation = _checkpointGeneration! + 1;
    final data = await d.transaction((txn) async {
      return {
        'format': 1,
        'schemaVersion': schemaVersion,
        'generation': generation,
        'categories': await txn.query('categories'),
        'tasks': await txn.query('tasks'),
        'meta': await txn.query('meta'),
      };
    });
    // Never checkpoint a half-initialized database.
    if (_Backup.parse(data) == null) {
      throw const FormatException('Checkpoint validation failed');
    }
    final destination = '$file.backup.${generation % 2}.json';
    final temporary = File('$destination.tmp');
    final payload = jsonEncode(data);
    await temporary.writeAsString(jsonEncode({
      'format': 2,
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(payload)).toString(),
    }), flush: true);
    await temporary.rename(destination);
    _checkpointGeneration = generation;
    _slotStats[destination] = await File(destination).stat();
  }

  Future<_Backup?> _readBackupSlot(File candidate) async {
    if (!await candidate.exists()) return null;
    // I/O denial and unknown but readable formats are not evidence of damage.
    // Leave those files intact and report failure rather than overwriting.
    final raw = await candidate.readAsString();
    try {
      return _Backup.parse(jsonDecode(raw));
    } on FormatException {
      return null; // invalid JSON in a known slot
    }
  }

  Future<List<_Backup>> _readBackups(String file) async {
    if (file == inMemoryDatabasePath) return [];
    final valid = <_Backup>[];
    for (var slot = 0; slot < 2; slot++) {
      final backup = await _readBackupSlot(File('$file.backup.$slot.json'));
      if (backup != null) valid.add(backup);
    }
    valid.sort((a, b) => b.generation.compareTo(a.generation));
    return valid;
  }

  Future<void> _restoreIfEmpty(Database d, String file) async {
    if (file == inMemoryDatabasePath) return;
    // A normal existing database always wins over checkpoints.
    if ((await d.query('meta', limit: 1)).isNotEmpty ||
        (await d.query('tasks', limit: 1)).isNotEmpty ||
        (await d.query('categories', limit: 1)).isNotEmpty) return;
    final backups = await _readBackups(file);
    if (backups.isEmpty) return;
    final backup = backups.first;
    await d.transaction((txn) async {
      final batch = txn.batch();
      for (final row in backup.categories) {
        batch.insert('categories', row);
      }
      for (final row in backup.tasks) {
        batch.insert('tasks', row);
      }
      for (final row in backup.meta) {
        batch.insert('meta', row, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
    restoredFromBackup = true;
  }

  Future<Database> _open(String dbPath) async {
    return openDatabase(
      dbPath,
      singleInstance: path == null,
      version: schemaVersion,
      onDowngrade: (d, oldV, newV) async {
        throw const UnsupportedPlannerFormat('newer database; install a compatible version');
      },
      // sqflite runs version-change callbacks in its own transaction. Validate
      // pre/post shape inside that transaction; an exception rolls back DDL,
      // data updates and SQLite user_version together.
      onUpgrade: (d, oldV, newV) async {
        if (newV != schemaVersion || oldV < 1 || oldV >= newV) {
          throw const UnsupportedPlannerFormat('unknown migration path');
        }
        await _checkSchema(d, oldV);
        if (oldV < 2) {
          await d.execute('ALTER TABLE tasks ADD COLUMN dueAt TEXT');
          await d.execute('ALTER TABLE tasks ADD COLUMN reminderAt TEXT');
        }
        if (oldV < 3) {
          await d.execute('ALTER TABLE categories ADD COLUMN iconId TEXT');
          await d.execute('ALTER TABLE categories ADD COLUMN colorId TEXT');
          await d.execute('ALTER TABLE categories ADD COLUMN resetHour INTEGER');
          await d.execute('ALTER TABLE categories ADD COLUMN carryOver INTEGER NOT NULL DEFAULT 1');
          await d.execute("UPDATE categories SET iconId = CASE id WHEN 'important' THEN 'star' WHEN 'daily' THEN 'sun' WHEN 'tasks' THEN 'list' ELSE 'folder' END, resetHour = CASE id WHEN 'daily' THEN 6 ELSE NULL END");
        }
        if (oldV < 4) {
          await d.execute('ALTER TABLE tasks ADD COLUMN revision INTEGER NOT NULL DEFAULT 0');
          await d.execute('ALTER TABLE tasks ADD COLUMN updatedAt INTEGER NOT NULL DEFAULT 0');
        }
        await _checkSchema(d, newV);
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

  Future<void> saveTasks(List<Task> list, {bool keepStamps = false}) =>
      transaction((txn) => txn.saveTasks(list, keepStamps: keepStamps));

  Future<void> deleteTask(String id) async =>
      (await _ops).deleteTask(id);

  Future<void> deleteDoneTasks() async =>
      (await _ops).deleteDoneTasks();

  Future<void> deleteCategory(String id) async =>
      (await _ops).deleteCategory(id);

  Future<bool> hasAnyMetadata() async =>
      (await (await _database).query('meta', limit: 1)).isNotEmpty;

  Future<String?> getMeta(String key) async =>
      (await _ops).getMeta(key);

  Future<Map<String, String?>> getMetas(Iterable<String> keys) async =>
      (await _ops).getMetas(keys);

  Future<void> setMeta(String key, String value) async =>
      (await _ops).setMeta(key, value);

  Future<void> forgetNativeReceipts(List<String> ids) async {
    if (ids.isEmpty) return;
    await transaction((txn) async {
      for (final id in ids) {
        await txn.deleteMeta('nativeAction_$id');
      }
    });
  }

  /// Retire receipts left behind by a crash after native acknowledgment.
  /// Only call with a successfully read native journal; never guess on error.
  Future<void> pruneNativeReceipts(Set<String> activeIds) =>
      transaction((txn) => txn.pruneNativeReceipts(activeIds));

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

  Future<List<Task>> tasksInCategory(String categoryId) async {
    final rows = await _e.query('tasks', where: 'categoryId = ?',
        whereArgs: [categoryId], orderBy: 'createdAt ASC, id ASC');
    return rows.map(Task.fromRow).toList();
  }

  Future<Task?> task(String id) async {
    final rows = await _e.query('tasks', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Task.fromRow(rows.single);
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

  Future<void> deleteDoneTasks() => _e.delete('tasks',
      where: 'isDone = 1 AND categoryId NOT IN '
          '(SELECT id FROM categories WHERE resetHour IS NOT NULL)');

  Future<void> pruneNativeReceipts(Set<String> activeIds) async {
    const prefix = 'nativeAction_';
    final rows = await _e.query('meta', columns: ['key'],
        where: 'substr(key, 1, ?) = ?', whereArgs: [prefix.length, prefix]);
    final batch = _e.batch();
    for (final row in rows) {
      final key = row['key'] as String;
      if (!activeIds.contains(key.substring(prefix.length))) {
        batch.delete('meta', where: 'key = ?', whereArgs: [key]);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteMeta(String key) async =>
      _e.delete('meta', where: 'key = ?', whereArgs: [key]);

  Future<void> deleteCategory(String id) =>
      _e.delete('categories', where: 'id = ?', whereArgs: [id]);

  Future<String?> getMeta(String key) async {
    final rows = await _e.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<Map<String, String?>> getMetas(Iterable<String> keys) async {
    final ids = keys.toSet().toList();
    final result = <String, String?>{};
    // Keep comfortably below SQLite's minimum bind-variable limit.
    for (var start = 0; start < ids.length; start += 400) {
      final chunk = ids.skip(start).take(400).toList();
      final rows = await _e.query('meta',
          where: 'key IN (${List.filled(chunk.length, '?').join(',')})',
          whereArgs: chunk);
      for (final row in rows) {
        result[row['key'] as String] = row['value'] as String?;
      }
    }
    return result;
  }

  Future<void> setMeta(String key, String value) async {
    await _e.insert('meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// Versioned, validated internal backup. Re-encode rows through the models to
/// reject malformed data and avoid injecting unknown columns during restore.
class _Backup {
  _Backup(this.generation, this.categories, this.tasks, this.meta);
  final int generation;
  final List<Map<String, Object?>> categories, tasks, meta;

  static _Backup? parse(Object? raw) {
    try {
      var json = raw as Map;
      _checkFormat(json);
      if (json['format'] == 2) {
        final payload = json['payload'] as String;
        final digest = sha256.convert(utf8.encode(payload)).toString();
        if (json['sha256'] != digest) return null;
        json = jsonDecode(payload) as Map;
        _checkFormat(json);
      }
      if (json['format'] != 1 || json['generation'] is! int ||
          (json['generation'] as int) < 1) return null;
      final categories = (json['categories'] as List).map((r) {
        final row = Map<String, Object?>.from(r as Map);
        _checkColumns(row, PlannerDb._categoryColumns(PlannerDb.schemaVersion));
        // Before category settings were introduced, the v3 database
        // migration gave built-ins these exact defaults. Explicit null values
        // written by later versions are intentional and must not be replaced.
        if (!row.containsKey('iconId')) {
          row['iconId'] = switch (row['id']) {
            'important' => 'star', 'daily' => 'sun', 'tasks' => 'list',
            _ => 'folder',
          };
        }
        if (!row.containsKey('resetHour') && row['id'] == 'daily') {
          row['resetHour'] = 6;
        }
        return Category.fromRow(row).toRow();
      }).toList();
      final tasks = (json['tasks'] as List).map((r) {
        final row = Map<String, Object?>.from(r as Map);
        _checkColumns(row, PlannerDb._taskColumns(PlannerDb.schemaVersion));
        return Task.fromRow(row).toRow();
      }).toList();
      final meta = (json['meta'] as List).map((r) {
        final row = Map<String, Object?>.from(r as Map);
        _checkColumns(row, {'key', 'value'});
        return <String, Object?>{'key': row['key'] as String,
          'value': row['value'] as String?};
      }).toList();
      final catIds = categories.map((r) => r['id']).toSet();
      if (!catIds.containsAll(['important', 'daily', 'tasks']) ||
          catIds.length != categories.length ||
          tasks.map((r) => r['id']).toSet().length != tasks.length ||
          meta.map((r) => r['key']).toSet().length != meta.length ||
          !meta.any((r) => r['key'] == 'seeded' && r['value'] == '1')) {
        return null;
      }
      return _Backup(json['generation'] as int, categories, tasks, meta);
    } on UnsupportedPlannerFormat {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  static void _checkFormat(Map json) {
    final format = json['format'];
    if (format is int && format > 2) {
      throw const UnsupportedPlannerFormat('newer backup encoding');
    }
    if (json.containsKey('schemaVersion')) {
      final version = json['schemaVersion'];
      if (version is! int || version < 1 || version > PlannerDb.schemaVersion) {
        throw const UnsupportedPlannerFormat('newer or unknown backup schema');
      }
    }
  }

  static void _checkColumns(Map<String, Object?> row, Set<String> allowed) {
    if (!allowed.containsAll(row.keys)) {
      throw const UnsupportedPlannerFormat('unknown backup columns');
    }
  }
}
