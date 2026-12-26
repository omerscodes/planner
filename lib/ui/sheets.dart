import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';

import '../format.dart';
import '../legal.dart';
import '../lock_screen.dart';
import '../models.dart';
import '../palette.dart';
import '../store.dart';
import '../theme.dart';
import 'home_page.dart';
import 'privacy_policy.dart';

Future<String?> promptText(BuildContext context,
    {required String title, String initial = '', int maxLength = 40}) async {
  final r = await showDialog<String>(
    context: context,
    builder: (_) => _TextPrompt(title: title, initial: initial, maxLength: maxLength),
  );
  final v = r?.trim();
  return (v == null || v.isEmpty) ? null : v;
}

class _TextPrompt extends StatefulWidget {
  const _TextPrompt({required this.title, required this.initial, required this.maxLength});
  final String title;
  final String initial;
  final int maxLength;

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

  String? _error;

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    Navigator.pop(context, value);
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
          decoration: InputDecoration(label: ExcludeSemantics(child: Text(widget.title)), errorText: _error),
          maxLength: widget.maxLength,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) { if (_error != null) setState(() => _error = null); },
          onSubmitted: (_) => _submit(),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}

Future<void> showAddList(BuildContext context, PlannerStore store) async {
  final value = await promptText(context, title: 'New list', maxLength: 30);
  if (value == null || !context.mounted) return;
  try {
    await store.addCategory(value);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('List added: $value')));
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not add list. Please try again.')));
  }
}

// ------------------------------------------------------- quick add / edit

Future<void> showQuickAddSheet(BuildContext context, PlannerStore store, {String? categoryId}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TaskSheet(store: store, categoryId: categoryId),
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
  const _TaskSheet({required this.store, this.editing, this.categoryId});
  final PlannerStore store;
  final Task? editing;
  final String? categoryId;

  @override
  State<_TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<_TaskSheet> with WidgetsBindingObserver {
  late final TextEditingController _title;
  late final TextEditingController _tag;
  // Explicit non-editable focus destination: route restoration otherwise
  // returns focus to the autofocus title even after a scope unfocus.
  final FocusNode _editorFocus = FocusNode(
      debugLabel: 'Task editor controls', skipTraversal: true);
  late String _categoryId;
  late bool _important;
  DateTime? _due;
  DateTime? _rem;
  String? _error;
  bool _saving = false;
  bool _requestingNotifications = false;
  int _statusRequest = 0;
  AndroidSurfaceStatus? _status;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _title = TextEditingController(text: e?.title ?? '');
    _tag = TextEditingController(text: e?.tagLabel ?? '');
    _categoryId = e?.categoryId ?? widget.categoryId ?? 'tasks';
    _important = e?.isImportant ?? false;
    _due = e?.dueDate;
    _rem = e?.reminderAt;
    WidgetsBinding.instance.addObserver(this);
    if (_rem != null) _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final request = ++_statusRequest;
    final value = await widget.store.surfaceStatus();
    if (mounted && request == _statusRequest) setState(() => _status = value);
  }

  Future<void> _allowNotifications() async {
    if (_saving || _requestingNotifications) return;
    _editorFocus.requestFocus();
    setState(() => _requestingNotifications = true);
    try {
      await widget.store.requestNotifications();
      if (mounted) await _refreshStatus();
    } finally {
      if (mounted) setState(() => _requestingNotifications = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _rem != null) _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _title.dispose();
    _tag.dispose();
    _editorFocus.dispose();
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
    // A picker must not restore the title/tag field's keyboard on return.
    // Otherwise the keyboard can obscure the submit button on small screens.
    _editorFocus.requestFocus();
    final now = DateTime.now();
    final first = DateTime(now.year - 1);
    final last = DateTime(now.year + 6);
    final d = await showDatePicker(
      context: context,
      initialDate: _pickerInitial(_due, now, first, last),
      helpText: 'Select due date',
      firstDate: first,
      lastDate: last,
    );
    if (!mounted) return;
    _editorFocus.requestFocus();
    if (d != null) setState(() => _due = d);
  }

  Future<void> _pickReminder() async {
    _editorFocus.requestFocus();
    final now = DateTime.now();
    final first = DateUtils.dateOnly(now);
    final last = DateTime(now.year + 6);
    final suggested = now.add(const Duration(hours: 1));
    final d = await showDatePicker(
      context: context,
      helpText: 'Select reminder date',
      initialDate: _pickerInitial(_rem != null && _rem!.isAfter(now) ? _rem : null, suggested, first, last),
      firstDate: first,
      lastDate: last,
    );
    if (!mounted) return;
    _editorFocus.requestFocus();
    if (d == null) return;
    final t = await showTimePicker(
      context: context,
      helpText: 'Select reminder time',
      initialTime: TimeOfDay.fromDateTime(
          (_rem != null && _rem!.isAfter(now)) ? _rem! : now.add(const Duration(hours: 1))),
    );
    if (!mounted) return;
    _editorFocus.requestFocus();
    if (t == null) return;
    final at = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    if (!at.isAfter(DateTime.now())) {
      setState(() => _error = 'Pick a time in the future');
      return;
    }
    setState(() {
      _rem = at;
      _error = null;
    });
    await _refreshStatus();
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
    if (!widget.store.categories.any((c) => c.id == _categoryId)) {
      setState(() { _categoryId = 'tasks'; _error = 'That list is no longer available. Choose a list and save again.'; });
      return;
    }
    final tag = _tag.text.trim().isEmpty ? null : _tag.text.trim();
    _editorFocus.requestFocus();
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
    // The task is saved whether notifications are allowed or declined.
    // Ask only when the user chooses the explicit permission action.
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
    return Focus(
      focusNode: _editorFocus,
      includeSemantics: false,
      child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20, 4, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(editing ? 'Edit task' : 'New task',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.text))),
          MergeSemantics(
            child: Semantics(
              label: 'Task title',
              child: TextField(
                controller: _title,
                autofocus: !editing,
                enabled: !_saving,
                maxLength: 120,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _editorFocus.requestFocus(),
                onChanged: (_) { if (_error != null) setState(() => _error = null); },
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
                enabled: !_saving,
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
          Text('List', style: TextStyle(color: t.subtext)),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in widget.store.categories)
                ChoiceChip(
                  label: Text(c.title),
                  selected: _categoryId == c.id,
                  onSelected: _saving ? null : (_) => setState(() => _categoryId = c.id),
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
                selected: _important || _categoryId == 'important',
                onSelected: _saving || _categoryId == 'important' ? null : (v) => setState(() => _important = v),
              ),
              InputChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(_due == null ? 'Due date' : 'Due ${fmtDate(_due!)}',
                    semanticsLabel: _due == null ? 'Set due date' : 'Due date: ${fmtDate(_due!)}'),
                tooltip: 'Set due date',
                deleteButtonTooltipMessage: 'Remove due date',
                selected: _due != null,
                onPressed: _saving ? null : _pickDue,
                onDeleted: _due == null || _saving ? null : () => setState(() => _due = null),
              ),
              InputChip(
                avatar: const Icon(Icons.schedule, size: 16),
                label: Text(_rem == null
                    ? 'Reminder'
                    : '${_rem!.isAfter(DateTime.now()) ? 'Reminder' : 'Past reminder'}: ${fmtDate(_rem!)}, ${fmtTime(_rem!)}',
                    semanticsLabel: _rem == null ? 'Set reminder' :
                        'Reminder: ${fmtDate(_rem!)}, ${fmtTime(_rem!)}'),
                tooltip: 'Set reminder',
                deleteButtonTooltipMessage: 'Remove reminder',
                selected: _rem != null,
                onPressed: _saving ? null : _pickReminder,
                onDeleted: _rem == null || _saving ? null : () => setState(() { _rem = null; _error = null; }),
              ),
            ],
          ),
          if (_categoryId == 'important')
            Text('Tasks in Important Tasks are always marked as priority.', style: TextStyle(color: t.subtext, fontSize: 12)),
          if (_rem != null && defaultTargetPlatform == TargetPlatform.android) ...[
            const SizedBox(height: 8),
            Text(_status?.notificationsBlocked == true || _status?.reminderChannelBlocked == true
                ? 'Notifications are blocked. The reminder will be saved, but Android may not show an alert.'
                : _status?.notificationStatusKnown != true
                    ? 'Checking notification availability. You can save the task without granting permission.'
                    : 'Reminders use Android notifications. Battery settings may delay delivery.',
                style: TextStyle(color: t.subtext, fontSize: 13)),
            if (_status?.notificationsBlocked == true || _status?.reminderChannelBlocked == true ||
                _status?.notificationStatusKnown != true)
              Wrap(spacing: 4, children: [
                if (_status?.notificationPermissionMissing == true)
                  TextButton(onPressed: _requestingNotifications || _saving ? null : _allowNotifications,
                      child: const Text('Allow notifications')),
                TextButton(onPressed: _requestingNotifications || _saving ? null : widget.store.openNotificationSettings,
                    child: const Text('Notification settings')),
              ]),
          ],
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
                    final deleted = await deleteWithUndo(context, widget.store, widget.editing!.id);
                    if (!mounted) return;
                    if (deleted) {
                      Navigator.pop(context);
                    } else {
                      setState(() { _saving = false; _error = 'Could not delete task. Please try again.'; });
                    }
                  },
                  child: Text('Delete task', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
                TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: Text(_saving ? 'Saving…' : (editing ? 'Save' : 'Add task')),
                ),
              ],
            ),
          ),
        ],
      ),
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

  Future<void> _confirmClear(BuildContext context, Set<String> ids) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Clear completed tasks?'),
      content: Text('Permanently delete ${ids.length} completed non-recurring ${ids.length == 1 ? 'task' : 'tasks'}? Daily-reset tasks stay.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear tasks')),
      ],
    ));
    if (confirmed != true || !context.mounted) return;
    try {
      await store.clearCompleted(taskIds: ids);
    } catch (_) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not clear completed tasks. Please try again.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final done = store.completed;
        final recurring = store.categories.where((c) => c.resetHour != null).map((c) => c.id).toSet();
        final clearable = done.where((t) => !recurring.contains(t.categoryId)).map((t) => t.id).toSet();
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 0, 4),
                child: LayoutBuilder(builder: (context, constraints) {
                  final heading = Semantics(header: true, child: Text(store.completedLabel,
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: t.text)));
                  final clear = TextButton(onPressed: () => _confirmClear(context, clearable),
                      child: const Text('Clear non-recurring'));
                  if (MediaQuery.textScalerOf(context).scale(16) > 20 || constraints.maxWidth < 300) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      heading, if (clearable.isNotEmpty) clear,
                    ]);
                  }
                  return Row(children: [Expanded(child: heading), if (clearable.isNotEmpty) clear]);
                }),
              ),
              if (done.isEmpty)
                Padding(padding: const EdgeInsets.all(24),
                  child: Text('Nothing completed yet. Completed tasks appear here.', style: TextStyle(color: t.subtext)))
              else ...[
                Padding(padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
                  child: Text('Tap a checked circle to restore a task.', style: TextStyle(color: t.subtext, fontSize: 13))),
                for (final task in done)
                  Row(children: [
                    CheckCircle(done: true, title: task.title, onTap: () => store.toggleTask(task.id)),
                    Expanded(child: Text(task.title,
                      maxLines: MediaQuery.textScalerOf(context).scale(16) > 20 ? null : 2,
                      overflow: MediaQuery.textScalerOf(context).scale(16) > 20 ? null : TextOverflow.ellipsis,
                      style: TextStyle(color: t.subtext, decoration: TextDecoration.lineThrough))),
                    IconButton(tooltip: 'Delete task: ${task.title}',
                      icon: Icon(Icons.delete_outline, color: t.subtext),
                      onPressed: () => deleteWithUndo(context, store, task.id)),
                  ]),
              ],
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

/// The primary Android features are reachable directly from Home and at the
/// top of Settings. The same controls and observed status are used in both.
Future<void> showSurfaceSetupSheet(BuildContext context, PlannerStore store) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => ListView(shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Semantics(header: true, child: Text('On your phone',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: PTokens.of(context).text)))),
          _SurfaceControls(store: store),
        ]),
    );

class _SurfaceControls extends StatefulWidget {
  const _SurfaceControls({required this.store});
  final PlannerStore store;
  @override
  State<_SurfaceControls> createState() => _SurfaceControlsState();
}

class _SurfaceControlsState extends State<_SurfaceControls> with WidgetsBindingObserver {
  AndroidSurfaceStatus? _status;
  bool _busy = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final request = ++_request;
    final status = await widget.store.surfaceStatus();
    if (mounted && request == _request) setState(() => _status = status);
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update setting. Please try again.')));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final store = widget.store;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _section(context, 'WIDGET & LOCK SCREEN'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('Optional. Tasks and the home widget work without notifications.',
              style: TextStyle(color: PTokens.of(context).subtext, fontSize: 13)),
        ),
        ListTile(
          leading: const Icon(Icons.widgets_outlined),
          title: const Text('Widget and lock-screen setup'),
          subtitle: Text('Home-screen widget: ${_status?.widgetSummary ?? 'Checking status…'}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await showDialog<void>(context: context, builder: (_) => _WidgetSetupDialog(store: store));
            if (mounted) await _refresh();
          },
        ),
        SwitchListTile(
          title: const Text('Lock Screen card'),
          subtitle: Text(_status?.lockSummary(store.lockScreen) ?? 'Checking notification status…'),
          value: store.lockScreen,
          onChanged: _busy ? null : (v) => _change(() => store.setLockScreen(v)),
        ),
        ListTile(
          leading: const Icon(Icons.notifications_outlined),
          title: const Text('Android notification settings'),
          subtitle: Text(_status?.notificationPermissionMissing == true
              ? 'Android notifications are blocked. If no permission prompt appears, open settings here.'
              : '${_status?.reminderSummary ?? 'Checking status…'}. Manage alerts and lock-screen visibility.'),
          onTap: _busy ? null : store.openNotificationSettings,
        ),
        if (_status?.notificationPermissionMissing == true)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.notifications_outlined),
                label: const Text('Allow notifications'),
                onPressed: _busy ? null : () => _change(store.requestNotifications),
              ),
            ),
          ),
        SwitchListTile(
          title: const Text('Hide task titles outside Planner'),
          subtitle: const Text('Hide app, list and task titles in the widget, lock-screen card and reminders. Tasks remain visible inside Planner.'),
          value: store.hideTaskTitles,
          onChanged: _busy ? null : (v) => _change(() => store.setHideTaskTitles(v)),
        ),
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          icon: const Icon(Icons.refresh), label: const Text('Refresh setup status'), onPressed: _refresh)),
      ]);
    },
  );
}

class _WidgetSetupDialog extends StatefulWidget {
  const _WidgetSetupDialog({required this.store});
  final PlannerStore store;
  @override
  State<_WidgetSetupDialog> createState() => _WidgetSetupDialogState();
}

class _WidgetSetupDialogState extends State<_WidgetSetupDialog> {
  String? _feedback;
  bool _requesting = false;

  Future<void> _pin() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    final requested = await widget.store.requestWidgetPin();
    if (!mounted) return;
    setState(() {
      _requesting = false;
      _feedback = requested
          ? 'Confirm the request in your launcher. A request alone does not add a widget. Return to Planner to check its status.'
          : 'Your launcher did not accept an automatic widget request. Follow the manual steps above.';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    // Let the title scroll too, so large text cannot squeeze the guide out
    // of the viewport when actions wrap. Keep the ordinary Material dialog.
    scrollable: true,
    insetPadding: EdgeInsets.symmetric(
      horizontal: MediaQuery.textScalerOf(context).scale(16) > 20 ? 16 : 40,
      vertical: 16,
    ),
    title: const Text('Widget and lock-screen setup'),
    content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (_feedback != null) ...[
        const SizedBox(height: 12),
        Semantics(liveRegion: true, child: Text(_feedback!)),
      ],
      const Text('Optional setup. Turn on Hide task titles outside Planner first if you want private names.'),
      const SizedBox(height: 12),
      const Text('Home screen', style: TextStyle(fontWeight: FontWeight.w700)),
      const Text('1. Tap Add home widget and confirm the launcher prompt.\n'
          '2. If unavailable or cancelled, touch and hold an empty area of the home screen, choose Widgets, find Planner and place it.\n'
          '3. Resize it for more tasks. Tap a circle to complete or restore. No notification permission is needed.'),
      const SizedBox(height: 12),
      const Text('Lock screen', style: TextStyle(fontWeight: FontWeight.w700)),
      const Text('1. Close this guide and turn on Lock Screen card.\n'
          '2. On Android 13 or later, tap Allow notifications if permission is missing. You can decline. On any version, use Notification settings to allow the Planner lock screen card channel.\n'
          '3. In Android Settings, allow lock-screen notifications including silent notifications. Expand the Planner notification if needed. Some phones require unlocking; this is not a lock-screen widget.'),
      const SizedBox(height: 12),
      const Text('Privacy and reminders', style: TextStyle(fontWeight: FontWeight.w700)),
      const Text('The privacy switch hides task, list and custom app titles on the widget, card and reminders. Your tasks remain visible inside Planner. If you decline notifications, tasks and reminder dates still save, but alerts and the card may not appear.'),
      const SizedBox(height: 12),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        title: const Text('Phone-specific help'),
        children: const [
          Text('Pixel / other Android: search Settings for lock-screen notifications. Include silent notifications; look for Full list or a similar display option if available.'),
          SizedBox(height: 8),
          Text('Samsung Galaxy: Settings → Notifications → Lock screen notifications. Choose cards/content only if you want them visible, and check that silent notifications are not excluded.'),
          SizedBox(height: 8),
          Text('Xiaomi / Redmi / POCO: search Settings for Lock screen notifications (often under Notifications & Control center or Notifications & status bar). Allow Planner there.'),
          SizedBox(height: 8),
          Text('Other phones (including Motorola, OnePlus, OPPO and realme): search Settings for lock-screen notifications and Planner app notifications. Menu names and lock-screen controls vary by model and OS.'),
          SizedBox(height: 8),
          Text('If the card or reminders stop updating, reopen Planner after a force stop and check app notification channels. Only if delays continue, review Planner’s app-specific battery/background limits (on Samsung, Sleeping apps or Deep sleeping apps). Keep your usual battery settings unless you choose otherwise. No exact delivery time is guaranteed.'),
          SizedBox(height: 8),
          Text('If no Android permission prompt appears, use Notification settings or Android Settings → Apps → Planner → Notifications. Do not disable your screen lock or uninstall Planner to fix setup.'),
        ],
      ),
    ]),
    actions: [
      TextButton(onPressed: _requesting ? null : _pin, child: const Text('Add home widget')),
      TextButton(onPressed: widget.store.openNotificationSettings, child: const Text('Notification settings')),
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
    ],
  );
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
          if (defaultTargetPlatform == TargetPlatform.android)
            _SurfaceControls(store: store)
          else ...[
            _section(context, 'LOCK SCREEN'),
            SwitchListTile(
              title: const Text('Lock Screen card'),
              subtitle: const Text('Show tasks on the lock screen'),
              value: store.lockScreen,
              onChanged: store.setLockScreen,
            ),
            SwitchListTile(
              title: const Text('Hide task titles on lock screen'),
              value: store.hideTaskTitles,
              onChanged: store.setHideTaskTitles,
            ),
          ],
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
            onPressed: () => showAddList(context, store),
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
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter a list name');
      return;
    }
    setState(() { _saving = true; _error = null; });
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
                enabled: !_saving,
                onChanged: (_) { if (_error != null) setState(() => _error = null); },
                maxLength: 30,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(fontSize: 20, color: t.text),
                decoration: InputDecoration(
                  label: const ExcludeSemantics(child: Text('List name')),
                  errorText: _error,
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
            subtitle: const Text('Completed tasks return to this list at the selected time each day'),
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
                  onPressed: _saving ? null : _delete,
                  child: Text('Delete list', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
            ],
          )),
        ],
      ),
    );
  }
}
