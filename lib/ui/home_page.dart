import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../format.dart';
import '../models.dart';
import '../palette.dart';
import '../store.dart';
import '../theme.dart';
import 'sheets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.store});
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (!store.ready) {
          if (store.initError != null) return _StartupError(store: store);
          return const Scaffold(body: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading Planner')));
        }
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(store.appTitle,
                            semanticsLabel: store.appTitle,
                            maxLines: MediaQuery.textScalerOf(context).scale(16) > 20 ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                color: t.text)),
                      ),
                      if (defaultTargetPlatform == TargetPlatform.android)
                        IconButton(
                          tooltip: 'Widget and lock-screen setup',
                          onPressed: () => showSurfaceSetupSheet(context, store),
                          icon: Icon(Icons.widgets_outlined, color: t.text),
                        ),
                      IconButton(
                        tooltip: 'Settings',
                        onPressed: () => showSettingsSheet(context, store),
                        icon: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: t.card,
                              border: Border.all(color: t.border)),
                          child: Icon(Icons.settings_outlined, color: t.text),
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                      ),
                    ],
                  ),
                ),
                if (store.operationError != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                    child: Material(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        dense: true,
                        title: Semantics(liveRegion: true, child: Text(store.operationError!)),
                        trailing: IconButton(
                          tooltip: 'Dismiss message',
                          onPressed: store.dismissOperationError,
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount: store.categories.length + 1 + (store.showStarterGuide ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (store.showStarterGuide && index == 0) {
                        return _StarterGuide(store: store);
                      }
                      final i = index - (store.showStarterGuide ? 1 : 0);
                      if (i == store.categories.length) {
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => showAddList(context, store),
                            icon: const Icon(Icons.add),
                            label: const Text('Add list'),
                          ),
                        );
                      }
                      return CategoryCard(key: ValueKey('category_${store.categories[i].id}'), category: store.categories[i], store: store);
                    },
                  ),
                ),
              ],
            ),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          floatingActionButton: _AddButton(
              onTap: () => showQuickAddSheet(context, store)),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Material(
                color: t.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: t.border),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => showCompletedSheet(context, store),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('${store.completedLabel} (${store.completed.length})',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, color: t.text)),
                        ),
                        Icon(Icons.chevron_right, color: t.subtext),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StarterGuide extends StatelessWidget {
  const _StarterGuide({required this.store});
  final PlannerStore store;

  Future<void> _finish(bool removeExamples) async {
    try { await store.finishStarterGuide(removeExamples: removeExamples); }
    catch (_) { /* The store reports the failure without dismissing the guide. */ }
  }

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
      decoration: BoxDecoration(color: t.card, border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Welcome to Planner', style: TextStyle(fontWeight: FontWeight.w700, color: t.text)),
        Text('Tap + to add a task. Tap a title to edit or a circle to complete. '
            'Keep or remove the examples. Phone setup is optional; no account or permissions needed for tasks.', style: TextStyle(color: t.subtext)),
        Wrap(spacing: 4, children: [
          TextButton(onPressed: () => _finish(true),
              child: const Text('Remove examples')),
          TextButton(onPressed: () => _finish(false),
              child: const Text('Keep examples')),
          if (defaultTargetPlatform == TargetPlatform.android)
            TextButton(onPressed: () => showSurfaceSetupSheet(context, store),
                child: const Text('Set up widget & lock screen')),
        ]),
      ]),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.store});
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    final text = store.initError ?? '';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 40, color: t.text),
              const SizedBox(height: 12),
              Text('Planner could not start',
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700, color: t.text)),
              const SizedBox(height: 8),
              Text('Send this text to the developer:',
                  style: TextStyle(color: t.subtext)),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(text,
                      style: TextStyle(fontSize: 12, color: t.text)),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                      onPressed: store.retry, child: const Text('Try again')),
                  TextButton(
                    onPressed: () => Clipboard.setData(ClipboardData(text: text)),
                    child: const Text('Copy'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        elevation: 6,
        child: Ink(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [cs.primary, Color.lerp(cs.primary,
                  cs.onPrimary == Colors.white ? Colors.black : Colors.white, 0.20)!],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Semantics(
            button: true,
            label: 'Add task',
            child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Icon(Icons.add, color: cs.onPrimary, size: 32),
            ),
          ),
        ),
      ),
    );
  }
}

class CategoryCard extends StatelessWidget {
  const CategoryCard({super.key, required this.category, required this.store});
  final Category category;
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    final open = store.openIn(category.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: !category.isCollapsed,
            child: InkWell(
            onTap: () => store.toggleCollapsed(category.id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  Icon(listIcon(category.iconId),
                      size: 20,
                      color: category.colorId == null
                          ? t.subtext
                          : swatchColor(category.colorId)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${category.title} (${open.length})',
                        maxLines: MediaQuery.textScalerOf(context).scale(16) > 20 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: t.text)),
                  ),
                  AnimatedRotation(
                    turns: category.isCollapsed ? -0.25 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.keyboard_arrow_down, color: t.subtext),
                  ),
                ],
              ),
            ),
            ),
          ),
          if (!category.isCollapsed)
            if (open.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(store.emptyText, style: TextStyle(color: t.subtext)),
                  TextButton(
                    onPressed: () => showQuickAddSheet(context, store, categoryId: category.id),
                    child: Text('Add task to ${category.title}', textAlign: TextAlign.start),
                  ),
                ]),
              )
            else
              for (final task in open) TaskRow(task: task, store: store),
        ],
      ),
    );
  }
}

class CheckCircle extends StatelessWidget {
  const CheckCircle({super.key, required this.done, required this.title, required this.onTap});
  final bool done;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return Semantics(
      container: true,
      checked: done,
      label: 'Mark ${done ? 'incomplete' : 'complete'}: $title',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero : const Duration(milliseconds: 160),
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? t.fill : Colors.transparent,
                border: Border.all(color: done ? t.fill : t.ring, width: 1.6),
              ),
              child: done ? Icon(Icons.check, size: 17, color: t.onFill) : null,
            ),
          ),
        ),
      ),
    );
  }
}

bool _isOverdue(Task task) {
  final due = task.dueDate;
  if (due == null || task.isDone) return false;
  final n = DateTime.now();
  return due.toLocal().isBefore(DateTime(n.year, n.month, n.day));
}

class TaskRow extends StatelessWidget {
  const TaskRow({super.key, required this.task, required this.store});
  final Task task;
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    final overdue = _isOverdue(task);
    final dueColor = overdue ? Theme.of(context).colorScheme.error : t.subtext;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final reminder = task.reminderAt;
    final reminderText = reminder == null ? '' : '${fmtDate(reminder)}, ${fmtTime(reminder)}';
    final metadata = <Widget>[
      if (task.isImportant)
        Semantics(
          label: 'Priority',
          child: ExcludeSemantics(child: Icon(Icons.priority_high, size: 18,
              color: accessibleAccent(Colors.orangeAccent, t))),
        ),
      if (task.reminderAt != null)
        Semantics(
          label: 'Reminder: $reminderText',
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule, size: 15, color: t.subtext),
              const SizedBox(width: 3),
              Flexible(child: Text(reminderText, style: TextStyle(fontSize: 11, color: t.subtext))),
            ],
          ),
        ),
      if (task.dueDate != null)
        Semantics(
          label: '${overdue ? 'Overdue' : 'Due date'}: ${fmtDate(task.dueDate!)}',
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_today_outlined, size: 14, color: dueColor),
              const SizedBox(width: 3),
              Flexible(child: Text(fmtDate(task.dueDate!), style: TextStyle(fontSize: 11, color: dueColor))),
            ],
          ),
        ),
      if (task.tagLabel != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10), border: Border.all(color: t.border),
          ),
          child: Text(task.tagLabel!, style: TextStyle(fontSize: 11, color: t.subtext),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
    ];

    final title = Semantics(
      button: true,
      label: 'Edit task: ${task.title}',
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Delete task'):
            () => deleteWithUndo(context, store, task.id),
      },
      child: InkWell(
        onTap: () => showEditTaskSheet(context, store, task),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: ExcludeSemantics(
                child: Text(task.title,
                    maxLines: scale > 1.25 ? null : 2,
                    overflow: scale > 1.25 ? null : TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: task.isDone ? t.subtext : t.text,
                        decoration: task.isDone ? TextDecoration.lineThrough : null)),
              ),
            ),
          ),
        ),
      ),
    );

    return Dismissible(
      key: ValueKey('task_${task.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 20),
        color: Theme.of(context).colorScheme.error,
        child: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.onError),
      ),
      onDismissed: (_) => deleteWithUndo(context, store, task.id),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 6, end: 14),
        child: Row(
          children: [
            CheckCircle(done: task.isDone, title: task.title, onTap: () => store.toggleTask(task.id)),
            const SizedBox(width: 4),
            Expanded(child: LayoutBuilder(builder: (context, constraints) {
              // Put auxiliary fields on a second, wrapping line when narrow,
              // at large text sizes, or when several indicators would crush the title.
              final stack = scale > 1.25 || constraints.maxWidth < 200 ||
                  metadata.length > 2 || reminder != null || (task.tagLabel?.length ?? 0) > 10;
              return stack && metadata.isNotEmpty
                  ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      title,
                      Padding(padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(spacing: 8, runSpacing: 4, children: metadata)),
                    ])
                  : Row(children: [
                      Expanded(child: title),
                      if (metadata.isNotEmpty) const SizedBox(width: 8),
                      for (final item in metadata)
                        Padding(padding: const EdgeInsetsDirectional.only(start: 5), child: item),
                    ]);
            })),
          ],
        ),
      ),
    );
  }
}

/// Keep the actual committed task available to undo accidental deletion.
Future<bool> deleteWithUndo(BuildContext context, PlannerStore store, String id) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final deleted = await store.deleteTask(id);
    if (deleted == null) return false;
    if (!messenger.mounted) return true;
    messenger.showSnackBar(SnackBar(
      content: const Text('Task deleted'),
      action: SnackBarAction(label: 'Undo', onPressed: () async {
        try {
          await store.restoreTask(deleted);
        } catch (_) {
          if (messenger.mounted) messenger.showSnackBar(
              const SnackBar(content: Text('Could not restore task. Please try again.')));
        }
      }),
    ));
    return true;
  } catch (_) {
    if (messenger.mounted) messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete task. Please try again.')));
    return false;
  }
}
