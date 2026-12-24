import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                color: t.text)),
                      ),
                      GestureDetector(
                        onTap: () => showSettingsSheet(context, store),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: t.card,
                              border: Border.all(color: t.border)),
                          child: Icon(Icons.person_outline, color: t.text),
                        ),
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
                        title: Text(store.operationError!),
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
                    itemCount: store.categories.length,
                    itemBuilder: (context, index) {
                      final c = store.categories[index];
                      return CategoryCard(category: c, store: store);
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
              Row(
                children: [
                  FilledButton(
                      onPressed: store.retry, child: const Text('Try again')),
                  const SizedBox(width: 12),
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
              colors: [cs.primary, Color.lerp(cs.primary, Colors.white, 0.28)!],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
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
          InkWell(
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
                        maxLines: 1,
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
          if (!category.isCollapsed)
            if (open.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(store.emptyText,
                      style: TextStyle(color: t.subtext)),
                ),
              )
            else
              for (final task in open) TaskRow(task: task, store: store),
        ],
      ),
    );
  }
}

class CheckCircle extends StatelessWidget {
  const CheckCircle({super.key, required this.done, required this.onTap});
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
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
    );
  }
}

Color _dueColor(Task task, Color normal) {
  final due = task.dueDate;
  if (due == null || task.isDone) return normal;
  final n = DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  return due.toLocal().isBefore(today) ? Colors.redAccent : normal;
}

class TaskRow extends StatelessWidget {
  const TaskRow({super.key, required this.task, required this.store});
  final Task task;
  final PlannerStore store;

  @override
  Widget build(BuildContext context) {
    final t = PTokens.of(context);
    return Dismissible(
      key: ValueKey('task_${task.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Colors.red.withAlpha(217),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => deleteWithUndo(context, store, task.id),
      child: Padding(
        padding: const EdgeInsets.only(left: 6, right: 14),
        child: Row(
          children: [
            CheckCircle(done: task.isDone, onTap: () => store.toggleTask(task.id)),
            const SizedBox(width: 4),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showEditTaskSheet(context, store, task),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    task.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      color: task.isDone ? t.subtext : t.text,
                      decoration:
                          task.isDone ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (task.isImportant)
              const Icon(Icons.priority_high, size: 18, color: Colors.orangeAccent),
            if (task.reminderAt != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule, size: 15, color: t.subtext),
                    const SizedBox(width: 3),
                    Text(fmtTime(task.reminderAt!),
                        style: TextStyle(fontSize: 11, color: t.subtext)),
                  ],
                ),
              ),
            if (task.dueDate != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_today_outlined,
                        size: 14, color: _dueColor(task, t.subtext)),
                    const SizedBox(width: 3),
                    Text(fmtDate(task.dueDate!),
                        style: TextStyle(
                            fontSize: 11, color: _dueColor(task, t.subtext))),
                  ],
                ),
              ),
            if (task.tagLabel != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.border),
                  ),
                  child: Text(task.tagLabel!,
                      style: TextStyle(fontSize: 11, color: t.subtext)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Keep the actual committed task available to undo accidental deletion.
Future<void> deleteWithUndo(BuildContext context, PlannerStore store, String id) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final deleted = await store.deleteTask(id);
    if (deleted == null || !messenger.mounted) return;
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
  } catch (_) {
    if (messenger.mounted) messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete task. Please try again.')));
  }
}
