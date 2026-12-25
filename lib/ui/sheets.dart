import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

import '../format.dart';
import '../legal.dart';
import '../models.dart';
import '../palette.dart';
import '../store.dart';
import '../theme.dart';
import 'home_page.dart';
import 'privacy_policy.dart';

Future<String?> promptText(BuildContext context,
    {required String title, String initial = ''}) async {
  final r = await showDialog<String>(
    context: context,
    builder: (_) => _TextPrompt(title: title, initial: initial),
  );
  final v = r?.trim();
  return (v == null || v.isEmpty) ? null : v;
}

class _TextPrompt extends StatefulWidget {
  const _TextPrompt({required this.title, required this.initial});
  final String title;
  final String initial;

  @override
  State<_TextPrompt> createState() => _TextPromptState();
}

class _TextPromptState extends State<_TextPrompt> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: MergeSemantics(
      child: Semantics(
        label: widget.title,
        child: TextField(
          controller: _controller,
          autofocus: true,
          decoration: InputDecoration(label: ExcludeSemantics(child: Text(widget.title))),
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Save')),
    ],
  );
}

// ------------------------------------------------------- quick add / edit

Future<void> showQuickAddSheet(BuildContext context, PlannerStore store) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TaskSheet(store: store),
    );

Future<void> showEditTaskSheet(
        BuildContext context, PlannerStore store, Task task) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TaskSheet(store: store, editing: task),
    );

class _TaskSheet extends StatefulWidget {
  const _TaskSheet({required this.store, this.editing});
  final PlannerStore store;
  final Task? editing;

  @override
  State<_TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<_TaskSheet> {
  late final TextEditingController _title;
  late final TextEditingController _tag;
  late String _categoryId;
  late bool _important;
  DateTime? _due;
  DateTime? _rem;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _title = TextEditingController(text: e?.title ?? '');
    _tag = TextEditingController(text: e?.tagLabel ?? '');
    _categoryId = e?.categoryId ?? 'tasks';
    _important = e?.isImportant ?? false;
    _due = e?.dueDate;
    _rem = e?.reminderAt;
  }

  @override
  void dispose() {
    _title.dispose();
    _tag.dispose();
    super.dispose();
  }

  // Existing dates may fall outside the picker range after a clock change
  // or an import. Keep the saved value until the user actually picks a date.
  DateTime _pickerInitial(DateTime? saved, DateTime fallback,
      DateTime first, DateTime last) {
    final date = DateUtils.dateOnly(saved ?? fallback);
    if (date.isBefore(first) || date.isAfter(last)) return fallback;
    return date;
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final first = DateTime(now.year - 1);
    final last = DateTime(now.year + 6);
    final d = await showDatePicker(
      context: context,
      initialDate: _pickerInitial(_due, now, first, last),
      firstDate: first,
      lastDate: last,
    );
    if (d != null && mounted) setState(() => _due = d);
  }

  Future<void> _pickReminder() async {
    final now = DateTime.now();
    final first = DateUtils.dateOnly(now);
    final last = DateTime(now.year + 6);
    final d = await showDatePicker(
      context: context,
      initialDate: _pickerInitial(_rem, now, first, last),
      firstDate: first,
      lastDate: last,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
          (_rem != null && _rem!.isAfter(now)) ? _rem! : now.add(const Duration(hours: 1))),
    );
    if (t == null || !mounted) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (!at.isAfter(DateTime.now())) {
      setState(() => _error = 'Pick a time in the future');
      return;
    }
    setState(() {
      _rem = at;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    final title = _title.text.trim();
    if (title.isEmpty) { setState(() => _error = "Enter a task title"); return; }
    final rem = _rem;
    final e = widget.editing;
    if (rem != null && !rem.isAfter(DateTime.now()) && rem != e?.reminderAt) {
      setState(() => _error = 'Pick a time in the future');
      return;
    }
    final tag = _tag.text.trim().isEmpty ? null : _tag.text.trim();
    setState(() { _saving = true; _error = null; });
    try {
    if (e == null) {
      await widget.store.addTask(
        title: title,
        categoryId: _categoryId,
        important: _important,
        due: _due,
        reminderAt: rem,
        tag: tag,
      );
    } else {
      await widget.store.updateTask(
        e.id,
        title: title,
        categoryId: _categoryId,
        important: _important,
        due: _due,
        reminderAt: rem,
        tag: tag,
      );
    }
    if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save task. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    final editing = widget.editing != null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 4, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Semantics(
              label: 'Task title',
              child: TextField(
                controller: _title,
                autofocus: true,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _submit(),
                style: TextStyle(fontSize: 18, color: t.text),
                decoration: InputDecoration(
                  label: const ExcludeSemantics(child: Text('Task title')),
                  floatingLabelBehavior: FloatingLabelBehavior.auto,
                  hintText: editing ? 'Task' : widget.store.newTaskHint,
                  hintStyle: TextStyle(color: t.subtext),
                  border: InputBorder.none,
                  counterText: '',
                ),
              ),
            ),
          ),
          MergeSemantics(
            child: Semantics(
              label: 'Tag (optional)',
              child: TextField(
                controller: _tag,
                maxLength: 20,
                style: TextStyle(fontSize: 14, color: t.text),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.sell_outlined, size: 18, color: t.subtext),
                  label: const ExcludeSemantics(child: Text('Tag (optional)')),
                  hintStyle: TextStyle(color: t.subtext),
                  border: InputBorder.none,
                  counterText: '',
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in widget.store.categories)
                ChoiceChip(
                  label: Text(c.title),
                  selected: _categoryId == c.id,
                  onSelected: (_) => setState(() => _categoryId = c.id),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilterChip(
                avatar: const Icon(Icons.priority_high, size: 16),
                label: const Text('Priority'),
                selected: _important,
                onSelected: (v) => setState(() => _important = v),
              ),
              InputChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(_due == null ? 'Date' : fmtDate(_due!),
                    semanticsLabel: _due == null ? 'Set due date' : 'Due date: ${fmtDate(_due!)}'),
                tooltip: 'Set due date',
                deleteButtonTooltipMessage: 'Remove due date',
                selected: _due != null,
                onPressed: _pickDue,
                onDeleted: _due == null ? null : () => setState(() => _due = null),
              ),
              InputChip(
                avatar: const Icon(Icons.schedule, size: 16),
                label: Text(_rem == null
                    ? 'Reminder'
                    : '${fmtDate(_rem!)}, ${fmtTime(_rem!)}',
                    semanticsLabel: _rem == null ? 'Set reminder' :
                        'Reminder: ${fmtDate(_rem!)}, ${fmtTime(_rem!)}'),
                tooltip: 'Set reminder',
                deleteButtonTooltipMessage: 'Remove reminder',
                selected: _rem != null,
                onPressed: _pickReminder,
                onDeleted: _rem == null ? null : () => setState(() => _rem = null),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(liveRegion: true, child: Text(_error!,
                  style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.error))),
            ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 12, runSpacing: 8, alignment: WrapAlignment.end,
              children: [
                if (editing) TextButton(
                  onPressed: _saving ? null : () async {
                    setState(() => _saving = true);
                    await deleteWithUndo(context, widget.store, widget.editing!.id);
                    if (mounted) Navigator.pop(context);
                  },
                  child: Text('Delete task', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: Text(_saving ? 'Saving…' : (editing ? 'Save' : 'Add task')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- completed

Future<void> showCompletedSheet(BuildContext context, PlannerStore store) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CompletedSheet(store: store),
    );

class _CompletedSheet extends StatelessWidget {
  const _CompletedSheet({required this.store});
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final done = store.completed;
        return ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
                child: LayoutBuilder(builder: (context, constraints) {
                  final heading = Semantics(header: true, child: Text(store.completedLabel,
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.text)));
                  final clear = TextButton(onPressed: store.clearCompleted,
                      child: const Text('Clear non-recurring'));
                  if (MediaQuery.textScalerOf(context).scale(16) > 20 || constraints.maxWidth < 300) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      heading, if (done.isNotEmpty) clear,
                    ]);
                  }
                  return Row(children: [Expanded(child: heading), if (done.isNotEmpty) clear]);
                }),
              ),
              if (done.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text('Nothing completed yet',
                      style: TextStyle(color: t.subtext)),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    children: [
                      for (final task in done)
                        Row(
                          children: [
                            CheckCircle(
                                done: true,
                                title: task.title,
                                onTap: () => store.toggleTask(task.id)),
                            Expanded(
                              child: Text(task.title,
                                  maxLines: MediaQuery.textScalerOf(context).scale(16) > 20 ? null : 2,
                                  overflow: MediaQuery.textScalerOf(context).scale(16) > 20 ? null : TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: t.subtext,
                                      decoration: TextDecoration.lineThrough)),
                            ),
                            IconButton(
                              tooltip: 'Delete task: ${task.title}',
                              icon: Icon(Icons.delete_outline, color: t.subtext),
                              onPressed: () => deleteWithUndo(context, store, task.id),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ----------------------------------------------------------------- settings

Future<void> showSettingsSheet(BuildContext context, PlannerStore store) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SettingsSheet(store: store),
    );

Widget _section(BuildContext context, String text) {
  final t = PTokens.of(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Semantics(header: true, child: Text(text,
        style: TextStyle(
            fontSize: 13, fontWeight: FontWeight.w700, color: t.subtext))),
  );
}

String _hourLabel(int h) => '${h.toString().padLeft(2, '0')}:00';

class _SwatchRow extends StatelessWidget {
  const _SwatchRow({required this.selected, required this.onPick, this.allowNone = false});
  final String? selected;
  final ValueChanged<String?> onPick;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    Widget dot({required Color? fill, required bool on, required String label, required VoidCallback tap}) =>
        Semantics(
          button: true,
          selected: on,
          label: label,
          child: Tooltip(
            message: label, excludeFromSemantics: true,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: tap,
              child: SizedBox(width: 48, height: 48, child: Center(
                child: Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                    color: fill, shape: BoxShape.circle,
                    border: Border.all(color: on ? t.text : t.ring, width: on ? 2.5 : 1),
                  ),
                  child: on
                      ? Icon(Icons.check, size: 18, color: fill == null ? t.text : contrastingForeground(fill))
                      : (fill == null ? Icon(Icons.block, size: 16, color: t.subtext) : null),
                ),
              )),
            ),
          ),
        );
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        if (allowNone)
          dot(fill: null, on: selected == null, label: 'No colour', tap: () => onPick(null)),
        for (final sw in swatches)
          dot(fill: sw.color, on: selected == sw.id, label: sw.name, tap: () => onPick(sw.id)),
      ],
    );
  }
}

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet({required this.store});
  final PlannerStore store;

  String _resetSummary(Category c) => c.resetHour == null
      ? 'No daily reset'
      : 'Resets daily at ${_hourLabel(c.resetHour!)}'
          '${c.id != 'tasks' && !c.carryOver ? ', unfinished move to Tasks' : ''}';

  Widget _textTile(BuildContext context, String label, String key, String value) =>
      ListTile(
        title: Text(label),
        subtitle: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.edit_outlined, size: 20),
        onTap: () async {
          final v = await promptText(context, title: label, initial: value);
          if (v != null) store.setText(key, v);
        },
      );

  Future<void> _showAndroidSetup(BuildContext context) => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Widget and lock-screen setup'),
          content: const SingleChildScrollView(
            child: Text(
              'Home screen: tap Add home widget and accept the Android prompt. '
              'If no prompt appears, long-press an empty home screen, select Widgets, '
              'find Planner and drag it onto the screen. Resize it to show more tasks.\n\n'
              'Lock screen: enable Lock Screen card in Planner, allow notifications '
              'and allow notification content on the lock screen in Android settings. '
              'Expand the card to view and check tasks. Your phone may require unlocking.\n\n'
              'For privacy, enable Hide task titles. If reminders or the card disappear, '
              'check notification and battery settings; reopen Planner after a force stop.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final requested = await store.requestWidgetPin();
                if (!dialogContext.mounted) return;
                if (requested) {
                  Navigator.pop(dialogContext);
                } else {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(content: Text('Use the manual Widgets instructions above.')),
                  );
                }
              },
              child: const Text('Add home widget'),
            ),
            TextButton(
              onPressed: store.openNotificationSettings,
              child: const Text('Notification settings'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
            child: Semantics(header: true, child: Text('Settings',
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w700, color: t.text))),
          ),
          _section(context, 'APPEARANCE'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: LayoutBuilder(builder: (context, constraints) {
              const modes = {'system': 'Auto', 'light': 'Light', 'dark': 'Dark'};
              if (MediaQuery.textScalerOf(context).scale(16) > 20 || constraints.maxWidth < 320) {
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Theme'),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final mode in modes.entries) ChoiceChip(
                      label: Text(mode.value), selected: store.themeMode == mode.key,
                      onSelected: (_) => store.setThemeMode(mode.key)),
                  ]),
                ]);
              }
              return Row(children: [
                const Expanded(child: Text('Theme')),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [for (final mode in modes.entries)
                    ButtonSegment(value: mode.key, label: Text(mode.value))],
                  selected: {store.themeMode},
                  onSelectionChanged: (s) => store.setThemeMode(s.first),
                ),
              ]);
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Accent colour'),
                const SizedBox(height: 10),
                _SwatchRow(
                  selected: store.accentId,
                  onPick: (id) {
                    if (id != null) store.setAccent(id);
                  },
                ),
              ],
            ),
          ),
          _section(context, 'TEXTS'),
          _textTile(context, 'App title', 'appTitle', store.appTitle),
          _textTile(context, 'Completed bar', 'completedLabel', store.completedLabel),
          _textTile(context, 'Empty list message', 'emptyText', store.emptyText),
          _textTile(context, 'New task placeholder', 'newTaskHint', store.newTaskHint),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: store.resetTexts,
              child: const Text('Reset texts to default'),
            ),
          ),
          _section(context, 'LISTS (hold or use list actions to reorder)'),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            onReorder: store.reorderCategories,
            children: [
              for (final c in store.categories)
                ListTile(
                  key: ValueKey('cat_${c.id}'),
                  leading: Icon(listIcon(c.iconId),
                      color: c.colorId == null ? t.subtext : swatchColor(c.colorId)),
                  title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_resetSummary(c)),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'List actions: ${c.title}',
                    onSelected: (action) {
                      if (action == 'edit') {
                        showListEditor(context, store, c);
                      } else {
                        final i = store.categories.indexWhere((item) => item.id == c.id);
                        if (i < 0) return;
                        if (action == 'up' && i > 0) store.reorderCategories(i, i - 1);
                        if (action == 'down' && i < store.categories.length - 1) {
                          store.reorderCategories(i, i + 2);
                        }
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit list')),
                      if (store.categories.first.id != c.id)
                        const PopupMenuItem(value: 'up', child: Text('Move up')),
                      if (store.categories.last.id != c.id)
                        const PopupMenuItem(value: 'down', child: Text('Move down')),
                    ],
                  ),
                  onTap: () => showListEditor(context, store, c),
                ),
            ],
          ),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add list'),
            onPressed: () async {
              final v = await promptText(context, title: 'New list');
              if (v != null) store.addCategory(v);
            },
          ),
          _section(context, 'LOCK SCREEN'),
          SwitchListTile(
            title: const Text('Lock Screen card'),
            subtitle: const Text('Show tasks on the lock screen'),
            value: store.lockScreen,
            onChanged: store.setLockScreen,
          ),
          SwitchListTile(
            title: const Text('Hide task titles on lock screen'),
            subtitle: const Text(
                'On Android, hide task, list and app titles in widgets and reminders'),
            value: store.hideTaskTitles,
            onChanged: store.setHideTaskTitles,
          ),
          if (defaultTargetPlatform == TargetPlatform.android)
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: const Text('Android notification settings'),
              subtitle: const Text('Allow notifications and lock-screen access'),
              onTap: store.openNotificationSettings,
            ),
          if (defaultTargetPlatform == TargetPlatform.android)
            ListTile(
              leading: const Icon(Icons.widgets_outlined),
              title: const Text('Widget and lock-screen setup'),
              subtitle: const Text('Add a widget and enable lock-screen tasks'),
              onTap: () => _showAndroidSetup(context),
            ),
          const Divider(),
          if (defaultTargetPlatform == TargetPlatform.android)
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Privacy policy'),
              onTap: () => showAndroidPrivacyPolicy(context),
            ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About and licenses'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: appName,
              applicationVersion: appVersion,
              applicationLegalese: legalese,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Diagnostics'),
            subtitle: const Text('Sync and reminder status, for troubleshooting'),
            onTap: () async {
              final text = await store.diagnostics();
              if (!context.mounted) return;
              showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Diagnostics'),
                  content: SingleChildScrollView(child: SelectableText(text)),
                  actions: [
                    TextButton(
                      onPressed: () => Clipboard.setData(ClipboardData(text: text)),
                      child: const Text('Copy'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- list editor

Future<void> showListEditor(
        BuildContext context, PlannerStore store, Category category) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ListEditor(store: store, category: category),
    );

class _ListEditor extends StatefulWidget {
  const _ListEditor({required this.store, required this.category});
  final PlannerStore store;
  final Category category;

  @override
  State<_ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends State<_ListEditor> {
  late final TextEditingController _name;
  late String? _icon;
  late String? _color;
  late bool _reset;
  late int _hour;
  late bool _carry;

  @override
  void initState() {
    super.initState();
    final c = widget.category;
    _name = TextEditingController(text: c.title);
    _icon = c.iconId;
    _color = c.colorId;
    _reset = c.resetHour != null;
    _hour = c.resetHour ?? 6;
    _carry = c.carryOver;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
    await widget.store.updateList(
      widget.category.id,
      title: _name.text,
      iconId: _icon,
      colorId: _color,
      resetHour: _reset ? _hour : null,
      carryOver: _carry,
    );
    if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save list. Please try again.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this list?'),
        content: const Text('Its tasks move to Tasks.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true && mounted && !_saving) {
      setState(() => _saving = true);
      try {
        await widget.store.deleteCategory(widget.category.id);
        if (mounted) Navigator.pop(context);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete list. Please try again.')));
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    final c = widget.category;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 4, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Semantics(
              label: 'List name',
              child: TextField(
                controller: _name,
                maxLength: 30,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(fontSize: 20, color: t.text),
                decoration: InputDecoration(
                  label: const ExcludeSemantics(child: Text('List name')),
                  counterText: '',
                  labelStyle: TextStyle(color: t.subtext),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Icon', style: TextStyle(color: t.subtext)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in listIcons.entries)
                Semantics(
                  button: true,
                  selected: _icon == e.key,
                  label: e.key,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _icon = e.key),
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: _icon == e.key
                            ? Theme.of(context).colorScheme.primary.withAlpha(40)
                            : null,
                        border: Border.all(
                          color: _icon == e.key
                              ? Theme.of(context).colorScheme.primary
                              : t.border,
                        ),
                      ),
                      child: Icon(e.value, color: t.text),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Colour', style: TextStyle(color: t.subtext)),
          const SizedBox(height: 8),
          _SwatchRow(
            selected: _color,
            allowNone: true,
            onPick: (v) => setState(() => _color = v),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reset every day'),
            subtitle: const Text('Finished tasks become unfinished again'),
            value: _reset,
            onChanged: (v) => setState(() => _reset = v),
          ),
          if (_reset) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reset at'),
              trailing: DropdownButton<int>(
                value: _hour,
                underline: const SizedBox.shrink(),
                items: [
                  for (var h = 0; h < 24; h++)
                    DropdownMenuItem(value: h, child: Text(_hourLabel(h))),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _hour = v);
                },
              ),
            ),
            if (c.id != 'tasks')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Carry over unfinished tasks'),
                subtitle: Text(_carry
                    ? 'Unfinished tasks stay in this list'
                    : 'Unfinished tasks move to Tasks'),
                value: _carry,
                onChanged: (v) => setState(() => _carry = v),
              ),
          ],
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: Wrap(
            spacing: 12, runSpacing: 8, alignment: WrapAlignment.end,
            children: [
              if (!c.isSystemDefault)
                TextButton(
                  onPressed: _delete,
                  child: Text('Delete list', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
            ],
          )),
        ],
      ),
    );
  }
}
