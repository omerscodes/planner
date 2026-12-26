/// ISO-8601 UTC without milliseconds, e.g. 2026-11-22T15:42:00Z
String isoUtc(DateTime d) =>
    d.toUtc().toIso8601String().replaceFirst(RegExp(r'\.\d+Z$'), 'Z');

/// Reset hour must be 0-23; anything else (bad row or restore) means "never".
int? _validHour(int? h) => (h != null && h >= 0 && h <= 23) ? h : null;

class Category {
  const Category({
    required this.id,
    required this.title,
    required this.sortOrder,
    this.isCollapsed = false,
    this.isSystemDefault = false,
    this.iconId,
    this.colorId,
    this.resetHour,
    this.carryOver = true,
  }) : assert(resetHour == null || (resetHour >= 0 && resetHour <= 23));

  final String id;
  final String title;
  final int sortOrder;
  final bool isCollapsed;
  final bool isSystemDefault;

  /// App-only (SQLite); the shared snapshot carries just the five fields above.
  final String? iconId;
  final String? colorId;

  /// Hour (0-23) when finished tasks in this list become unfinished again; null = never.
  final int? resetHour;

  /// At a reset: unfinished tasks stay in this list (true) or move to Tasks (false).
  final bool carryOver;

  Category copyWith({
    String? title,
    int? sortOrder,
    bool? isCollapsed,
    String? iconId,
    String? colorId,
    bool clearColor = false,
    int? resetHour,
    bool clearReset = false,
    bool? carryOver,
  }) =>
      Category(
        id: id,
        title: title ?? this.title,
        sortOrder: sortOrder ?? this.sortOrder,
        isCollapsed: isCollapsed ?? this.isCollapsed,
        isSystemDefault: isSystemDefault,
        iconId: iconId ?? this.iconId,
        colorId: clearColor ? null : (colorId ?? this.colorId),
        resetHour: clearReset ? null : (resetHour ?? this.resetHour),
        carryOver: carryOver ?? this.carryOver,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'sortOrder': sortOrder,
        'isCollapsed': isCollapsed,
        'isSystemDefault': isSystemDefault,
      };

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as String,
        title: j['title'] as String,
        sortOrder: (j['sortOrder'] as num).toInt(),
        isCollapsed: j['isCollapsed'] as bool? ?? false,
        isSystemDefault: j['isSystemDefault'] as bool? ?? false,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'title': title,
        'sortOrder': sortOrder,
        'isCollapsed': isCollapsed ? 1 : 0,
        'isSystemDefault': isSystemDefault ? 1 : 0,
        'iconId': iconId,
        'colorId': colorId,
        'resetHour': resetHour,
        'carryOver': carryOver ? 1 : 0,
      };

  factory Category.fromRow(Map<String, Object?> r) => Category(
        id: r['id'] as String,
        title: r['title'] as String,
        sortOrder: r['sortOrder'] as int,
        isCollapsed: (r['isCollapsed'] as int) == 1,
        isSystemDefault: (r['isSystemDefault'] as int) == 1,
        iconId: r['iconId'] as String?,
        colorId: r['colorId'] as String?,
        resetHour: _validHour(r['resetHour'] as int?),
        carryOver: ((r['carryOver'] as int?) ?? 1) == 1,
      );
}

class Task {
  const Task({
    required this.id,
    required this.title,
    required this.categoryId,
    required this.createdAt,
    this.isDone = false,
    this.isImportant = false,
    this.hasReminder = false,
    this.hasDate = false,
    this.tagLabel,
    this.dueDate,
    this.reminderAt,
    this.revision = 0,
    this.updatedAtMs = 0,
    String? storedDue,
    String? storedReminder,
    String? storedCreated,
  }) : _storedDue = storedDue,
       _storedReminder = storedReminder,
       _storedCreated = storedCreated;

  // Keep original SQLite date strings when an unrelated edit saves this row.
  // Legacy due dates were instants and cannot be migrated to their original
  // calendar day without knowing the original zone. Damaged values are also
  // retained for recovery rather than being silently overwritten.
  final String? _storedDue, _storedReminder, _storedCreated;
  bool get hasUnreadableDates =>
      (_storedDue != null && dueDate == null) ||
      (_storedReminder != null && reminderAt == null) ||
      (_storedCreated != null && DateTime.tryParse(_storedCreated) == null);

  final String id;
  final String title;
  final String categoryId;
  final bool isDone;
  final bool isImportant;
  final bool hasReminder;
  final bool hasDate;
  final String? tagLabel;
  final DateTime createdAt;

  /// App-only (SQLite). The shared snapshot carries just the hasDate/hasReminder flags.
  final DateTime? dueDate;
  final DateTime? reminderAt;

  /// Merge stamps. `revision` counts changes to this task (bumped by the
  /// database layer on every real change, and by native toggles); `updatedAtMs`
  /// is the epoch-ms time of the last change. Both are in the shared snapshot.
  final int revision;
  final int updatedAtMs;

  Task copyWith({
    String? title,
    String? categoryId,
    bool? isDone,
    bool? isImportant,
    bool? hasReminder,
    bool? hasDate,
    String? tagLabel,
    bool clearTag = false,
    DateTime? dueDate,
    bool clearDue = false,
    DateTime? reminderAt,
    bool clearReminder = false,
    int? revision,
    int? updatedAtMs,
  }) =>
      Task(
        id: id,
        title: title ?? this.title,
        categoryId: categoryId ?? this.categoryId,
        isDone: isDone ?? this.isDone,
        isImportant: isImportant ?? this.isImportant,
        hasReminder: clearReminder
            ? false
            : (reminderAt != null ? true : (hasReminder ?? this.hasReminder)),
        hasDate: clearDue
            ? false
            : (dueDate != null ? true : (hasDate ?? this.hasDate)),
        tagLabel: clearTag ? null : (tagLabel ?? this.tagLabel),
        createdAt: createdAt,
        dueDate: clearDue ? null : (dueDate ?? this.dueDate),
        reminderAt: clearReminder ? null : (reminderAt ?? this.reminderAt),
        revision: revision ?? this.revision,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        storedDue: clearDue || (dueDate != null && dueDate != this.dueDate)
            ? null : _storedDue,
        storedReminder: clearReminder ||
                (reminderAt != null && reminderAt != this.reminderAt)
            ? null : _storedReminder,
        storedCreated: _storedCreated,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'categoryId': categoryId,
        'isDone': isDone,
        'isImportant': isImportant,
        'hasReminder': hasReminder,
        'hasDate': hasDate,
        'tagLabel': tagLabel,
        'createdAt': isoUtc(createdAt),
        'revision': revision,
        'updatedAt': updatedAtMs,
      };

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        title: j['title'] as String,
        categoryId: j['categoryId'] as String,
        isDone: j['isDone'] as bool? ?? false,
        isImportant: j['isImportant'] as bool? ?? false,
        hasReminder: j['hasReminder'] as bool? ?? false,
        hasDate: j['hasDate'] as bool? ?? false,
        tagLabel: j['tagLabel'] as String?,
        createdAt: DateTime.parse(j['createdAt'] as String),
        revision: (j['revision'] as num?)?.toInt() ?? 0,
        updatedAtMs: (j['updatedAt'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'title': title,
        'categoryId': categoryId,
        'isDone': isDone ? 1 : 0,
        'isImportant': isImportant ? 1 : 0,
        'hasReminder': hasReminder ? 1 : 0,
        'hasDate': hasDate ? 1 : 0,
        'tagLabel': tagLabel,
        'createdAt': _storedCreated ?? isoUtc(createdAt),
        // Newly selected due dates are local calendar days, not UTC instants.
        // This uses the existing TEXT column and requires no database migration.
        'dueAt': _storedDue ?? (dueDate == null ? null : _calendarDay(dueDate!)),
        'reminderAt': _storedReminder ?? reminderAt?.toUtc().toIso8601String(),
        'revision': revision,
        'updatedAt': updatedAtMs,
      };

  static String _calendarDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parse(String? v, {bool dateOnly = false}) {
    if (v == null) return null;
    final parsed = DateTime.tryParse(v);
    if (parsed == null) return null;
    if (dateOnly && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) {
      // DateTime.parse normalizes e.g. February 30 rather than rejecting it.
      return _calendarDay(parsed) == v ? parsed : null;
    }
    return parsed.toLocal();
  }

  factory Task.fromRow(Map<String, Object?> r) {
    final rawDue = r['dueAt'] as String?;
    final rawReminder = r['reminderAt'] as String?;
    final rawCreated = r['createdAt'] as String;
    final due = _parse(rawDue, dateOnly: true);
    final reminder = _parse(rawReminder);
    return Task(
        id: r['id'] as String,
        title: r['title'] as String,
        categoryId: r['categoryId'] as String,
        isDone: (r['isDone'] as int) == 1,
        isImportant: (r['isImportant'] as int) == 1,
        hasReminder: (r['hasReminder'] as int) == 1 &&
            (rawReminder == null || reminder != null),
        hasDate: (r['hasDate'] as int) == 1 && (rawDue == null || due != null),
        tagLabel: r['tagLabel'] as String?,
        createdAt: DateTime.tryParse(rawCreated) ?? DateTime.utc(1970),
        dueDate: due,
        reminderAt: reminder,
        storedDue: rawDue,
        storedReminder: rawReminder,
        storedCreated: rawCreated,
        revision: (r['revision'] as int?) ?? 0,
        updatedAtMs: (r['updatedAt'] as int?) ?? 0,
      );
  }
}
