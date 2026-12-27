import 'dart:convert';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';

import 'models.dart';

/// Parsed copy of the shared `planner_state_json` snapshot.
class Snapshot {
  const Snapshot({
    required this.updatedAt,
    required this.currentPage,
    required this.categories,
    required this.tasks,
    this.schemaVersion = 1,
    this.hideTaskTitles = false,
    this.nativeJournalVersion = 0,
  });

  /// Contract version of the payload; payloads written before versioning
  /// existed have no field and read as 1 (they differ only by missing optional keys).
  final int schemaVersion;
  final int nativeJournalVersion;

  /// When true the writer has already replaced task titles with a generic
  /// label; native code does the same for any title it still finds.
  final bool hideTaskTitles;
  final String updatedAt;
  final int currentPage;
  final List<Category> categories;
  final List<Task> tasks;
}

/// A readable newer payload is not corrupt and must never be overwritten.
class UnsupportedSnapshotFormat implements Exception {
  const UnsupportedSnapshotFormat();
}

/// Reads/writes the canonical snapshot in the shared store:
///  - iOS: UserDefaults(suiteName: group.com.planner.app)
///  - Android: SharedPreferences ("HomeWidgetPreferences" legacy file name retained for upgrades)
class WidgetSyncBridge {
  static const key = 'planner_state_json';
  static const appGroup = 'group.com.planner.app';
  static const _iosWidget = MethodChannel('com.planner.app/widget');
  static const _journal = MethodChannel('com.planner.app/journal');

  bool get usesNativeJournal => defaultTargetPlatform == TargetPlatform.android;

  /// Native Android operations remain durable until SQLite and the published
  /// snapshot both reflect them. iOS retains its legacy snapshot reconciliation.
  Future<List<Map<String, dynamic>>> readNativeActions() async {
    if (!usesNativeJournal) return [];
    final raw = await _journal.invokeMethod<String>('read');
    if (raw == null) throw StateError('Native journal unavailable');
    return (jsonDecode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Mask stale Android surfaces before committing the privacy preference.
  /// An interrupted SQLite/snapshot publication cannot unmask the old card.
  Future<void> preparePrivateSurfaces() async {
    if (!usesNativeJournal) return;
    final ok = await _journal.invokeMethod<bool>('preparePrivacy');
    if (ok != true) throw StateError('Native privacy guard failed');
  }

  Future<void> acknowledgeNativeActions(List<String> ids) async {
    if (ids.isEmpty) return;
    final ok = await _journal.invokeMethod<bool>('ack', {'ids': ids});
    if (ok != true) throw StateError('Native journal acknowledgment failed');
  }

  /// Version of the shared JSON contract written by [encode].
  static const schemaVersion = 1;

  /// Title shown for every task while "hide task titles" is on.
  static const hiddenTaskTitle = 'Task';

  static String _privateCategoryTitle(String id) => switch (id) {
        'important' => 'Important Tasks',
        'daily' => 'Daily Tasks',
        'tasks' => 'Tasks',
        _ => 'List',
      };

  /// Decides one task that differs between the snapshot (edited natively) and
  /// the database. The native copy wins unless the app's copy is strictly newer:
  /// higher revision, or the same revision with a later change time. A native
  /// edit that carries no newer stamp (older widget code) still wins, because
  /// the snapshot only differs from the app's last write if something changed it.
  static bool nativeWins(Task local, Task native) {
    if (local.isDone == native.isDone) return false;
    if (native.revision != local.revision) return native.revision > local.revision;
    if (native.updatedAtMs != local.updatedAtMs) {
      return native.updatedAtMs > local.updatedAtMs;
    }
    return true;
  }

  // Both native bridges use fixed, upgrade-compatible storage locations.
  Future<void> init() async {}

  Future<void> write(String json) async {
    if (usesNativeJournal) {
      final ok = await _journal.invokeMethod<bool>('publish', {'json': json});
      if (ok != true) throw StateError('Native snapshot not committed');
      return;
    }
    try {
      final saved = await _iosWidget.invokeMethod<bool>('publish', {'json': json});
      if (saved != true) throw StateError('Widget snapshot was not saved');
    } on MissingPluginException {
      // Desktop and tests have no native widget channel.
    }
  }

  Future<String?> read() async {
    if (usesNativeJournal) {
      return _journal.invokeMethod<String>('readSnapshot');
    }
    try {
      return await _iosWidget.invokeMethod<String>('read');
    } catch (_) {
      return null;
    }
  }

  static String encode({
    required DateTime updatedAt,
    required int currentPage,
    required List<Category> categories,
    required List<Task> tasks,
    String appTitle = 'Planner',
    bool hideTaskTitles = false,
    Map<String, String?> resetDays = const {},
    List<String> appliedNativeActions = const [],
    bool journalBacked = false,
    bool lockScreenEnabled = false,
  }) =>
      jsonEncode({
        'schemaVersion': schemaVersion,
        if (journalBacked) 'nativeJournalVersion': 1,
        if (journalBacked) 'lockScreenEnabled': lockScreenEnabled,
        'appliedNativeActions': appliedNativeActions,
        'updatedAt': isoUtc(updatedAt),
        'currentPage': currentPage,
        'categories': [
          for (final c in categories) {
            ...c.toJson(),
            if (journalBacked && hideTaskTitles) 'title': _privateCategoryTitle(c.id),
            'resetHour': c.resetHour,
            'carryOver': c.carryOver,
            'lastResetDay': resetDays[c.id],
          },
        ],
        'tasks': [
          for (final t in tasks)
            {
              ...t.toJson(),
              if (hideTaskTitles) 'title': hiddenTaskTitle,
              if (journalBacked) 'tagLabel': null,
            },
        ],
        'appTitle': journalBacked && hideTaskTitles ? 'Planner' : appTitle,
        'hideTaskTitles': hideTaskTitles,
      });

  static void _validateVersions(Map<String, dynamic> m) {
    if (m.containsKey('schemaVersion') &&
        (m['schemaVersion'] is! int || m['schemaVersion'] != schemaVersion)) {
      throw const UnsupportedSnapshotFormat();
    }
    if (m.containsKey('nativeJournalVersion') &&
        (m['nativeJournalVersion'] is! int ||
            ![0, 1].contains(m['nativeJournalVersion']))) {
      throw const UnsupportedSnapshotFormat();
    }
  }

  /// Malformed JSON can be rebuilt from SQLite; an explicit unknown version
  /// must instead be preserved so a compatible application can read it.
  static void requireSupportedFormat(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is Map<String, dynamic>) _validateVersions(decoded);
  }

  static Snapshot? parse(String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _validateVersions(m);
      final categories = [
        for (final c in m['categories'] as List)
          Category.fromJson(c as Map<String, dynamic>)
      ];
      final tasks = [
        for (final t in m['tasks'] as List)
          Task.fromJson(t as Map<String, dynamic>)
      ];
      // Legacy snapshots are editable by native surfaces. Ambiguous IDs must
      // not be merged in list order over the authoritative SQLite task.
      final ids = tasks.map((t) => t.id).toSet();
      final catIds = categories.map((c) => c.id).toSet();
      if (ids.length != tasks.length || catIds.length != categories.length ||
          ids.any((id) => id.trim().isEmpty) ||
          catIds.any((id) => id.trim().isEmpty)) return null;
      return Snapshot(
        schemaVersion: (m['schemaVersion'] as num?)?.toInt() ?? 1,
        nativeJournalVersion: (m['nativeJournalVersion'] as num?)?.toInt() ?? 0,
        hideTaskTitles: m['hideTaskTitles'] as bool? ?? false,
        updatedAt: m['updatedAt'] as String,
        currentPage: (m['currentPage'] as num?)?.toInt() ?? 0,
        categories: categories,
        tasks: tasks,
      );
    } catch (_) {
      return null;
    }
  }
}
