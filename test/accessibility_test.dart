import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planner/models.dart';
import 'package:planner/palette.dart';
import 'package:planner/store.dart';
import 'package:planner/theme.dart';
import 'package:planner/ui/home_page.dart';
import 'package:planner/ui/sheets.dart';

// A deterministic screen fixture; persistence, widget journal and crash recovery
// are independently covered by store_test and native instrumented tests.
class ScreenStore extends PlannerStore {
  ScreenStore({bool long = false}) {
    ready = true;
    categories = [
      const Category(id: 'important', title: 'Important Tasks', sortOrder: 0),
      const Category(id: 'daily', title: 'Daily Tasks', sortOrder: 1, resetHour: 6),
      const Category(id: 'tasks', title: 'Tasks', sortOrder: 2),
    ];
    rows = [
      Task(id: 'one', title: long ? 'Review the project proposal and send all requested documents' : 'Submit project proposal',
          categoryId: 'important', createdAt: DateTime.utc(2026, 1, 1),
          isImportant: true, dueDate: DateTime(2025, 1, 1),
          reminderAt: long ? DateTime(2027, 1, 1, 12, 30) : null,
          tagLabel: long ? 'Very long custom tag' : null),
      Task(id: 'two', title: 'Morning stretch', categoryId: 'daily', createdAt: DateTime.utc(2026, 1, 2)),
      Task(id: 'three', title: 'Buy groceries', categoryId: 'tasks', createdAt: DateTime.utc(2026, 1, 3), isDone: true),
    ];
  }

  late List<Task> rows;
  @override
  List<Task> get tasks => List.of(rows);
  @override
  List<Task> openIn(String categoryId) => rows.where((t) => t.categoryId == categoryId && !t.isDone).toList();
  @override
  List<Task> get completed => rows.where((t) => t.isDone).toList();

  @override
  Future<void> toggleTask(String id) async {
    rows = [for (final t in rows) if (t.id == id) t.copyWith(isDone: !t.isDone) else t];
    notifyListeners();
  }

  @override
  Future<void> toggleCollapsed(String id) async {
    categories = [for (final c in categories) if (c.id == id) c.copyWith(isCollapsed: !c.isCollapsed) else c];
    notifyListeners();
  }

  @override
  Future<Task?> deleteTask(String id) async {
    final task = rows.firstWhere((t) => t.id == id);
    rows.remove(task);
    notifyListeners();
    return task;
  }

  @override
  Future<void> restoreTask(Task deleted) async {
    rows.add(deleted);
    notifyListeners();
  }

  @override
  Future<void> setAccent(String id) async {
    accentId = id;
    notifyListeners();
  }

  @override
  Future<void> setThemeMode(String mode) async {
    themeMode = mode;
    notifyListeners();
  }

  @override
  Future<void> reorderCategories(int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex--;
    categories.insert(newIndex, categories.removeAt(oldIndex));
    notifyListeners();
  }
}

Future<void> mount(WidgetTester tester, ScreenStore store, {
  double scale = 1, Size size = const Size(430, 900), Brightness brightness = Brightness.light,
  Future<void> Function(BuildContext)? sheet,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(ListenableBuilder(
    listenable: store,
    builder: (_, child) => MaterialApp(
      theme: buildTheme(brightness, swatchColor(store.accentId)),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: sheet == null ? HomePage(store: store) : Scaffold(
        body: Builder(builder: (context) => Center(
          child: FilledButton(onPressed: () => sheet(context), child: const Text('Open sheet')),
        )),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  if (sheet != null) {
    await tester.tap(find.text('Open sheet'));
    await tester.pumpAndSettle();
  }
}

void main() {
  test('all six selectable accents meet AA text and control contrast in both themes', () {
    for (final brightness in Brightness.values) {
      final tokens = brightness == Brightness.light ? PTokens.light : PTokens.dark;
      expect(contrastRatio(tokens.text, tokens.card), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(tokens.subtext, tokens.card), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(tokens.ring, tokens.card), greaterThanOrEqualTo(3));
      for (final swatch in swatches) {
        final colors = buildTheme(brightness, swatch.color).colorScheme;
        expect(contrastRatio(colors.primary, tokens.bg), greaterThanOrEqualTo(4.5), reason: swatch.name);
        expect(contrastRatio(colors.primary, tokens.card), greaterThanOrEqualTo(4.5), reason: swatch.name);
        expect(contrastRatio(colors.onPrimary, colors.primary), greaterThanOrEqualTo(4.5), reason: swatch.name);
        expect(contrastRatio(swatch.color, contrastingForeground(swatch.color)), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(colors.error, tokens.card), greaterThanOrEqualTo(4.5), reason: 'overdue/error');
      }
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('home semantics, Android tap sizes and text contrast: ${brightness.name}', (tester) async {
      final store = ScreenStore();
      await mount(tester, store, brightness: brightness);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(find.bySemanticsLabel(RegExp('Mark complete: Submit project proposal')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Edit task: Submit project proposal')), findsOneWidget);
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(find.bySemanticsLabel('Add task'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('Mark complete: Submit project proposal')));
      await tester.pumpAndSettle();
      expect(store.completed.any((t) => t.id == 'one'), isTrue);
      expect(find.text('Completed Tasks (2)'), findsOneWidget);
    });
  }

  testWidgets('completion checkbox is operable with external keyboard', (tester) async {
    var checked = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: CheckCircle(done: false, title: 'Example',
          onTap: () => checked = true),
    ))));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(checked, isTrue);
  });

  testWidgets('settings named controls and gesture-free list reordering', (tester) async {
    final store = ScreenStore();
    await mount(tester, store, sheet: (c) => showSettingsSheet(c, store), size: const Size(430, 1400));
    expect(find.bySemanticsLabel('Blue'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Blue'));
    await tester.pumpAndSettle();
    expect(store.accentId, 'blue');
    final menu = find.byTooltip('List actions: Important Tasks');
    // The optional setup section makes Settings taller. The list actions
    // live in a nested non-scrolling reorder list, so scroll the outer sheet.
    for (var i = 0; i < 12 && menu.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
    }
    expect(menu.hitTestable(), findsOneWidget);
    await tester.tap(menu.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();
    expect(store.categories.first.id, 'daily');
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text and narrow display home preserves full task action and title', (tester) async {
    final store = ScreenStore(long: true);
    await mount(tester, store, scale: 2, size: const Size(320, 640));
    final task = store.rows.first;
    expect(find.text(task.title), findsOneWidget);
    final label = 'Mark complete: ${task.title}';
    expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text quick add exposes labeled fields and scrollable submit', (tester) async {
    final store = ScreenStore(long: true);
    await mount(tester, store, scale: 2, size: const Size(320, 640), sheet: (c) => showQuickAddSheet(c, store));
    expect(find.text('Task title'), findsOneWidget);
    expect(find.text('Tag (optional)'), findsOneWidget);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    for (final (index, label) in ['Task title', 'Tag (optional)'].indexed) {
      final data = tester.getSemantics(fields.at(index)).getSemanticsData();
      expect('${data.label} ${data.hint}', contains(label),
          reason: 'Input must expose its name in the Flutter accessibility tree');
    }
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add task'));
    await tester.tap(find.widgetWithText(FilledButton, 'Add task'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a task title'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text edit offers visible swipe-free deletion and undo', (tester) async {
    final store = ScreenStore(long: true);
    await mount(tester, store, scale: 2, size: const Size(320, 640),
        sheet: (c) => showEditTaskSheet(c, store, store.rows.first));
    final delete = find.widgetWithText(TextButton, 'Delete task');
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(store.rows.any((t) => t.id == 'one'), isFalse);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.rows.any((t) => t.id == 'one'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text completed sheet retains restore and delete actions', (tester) async {
    final store = ScreenStore();
    await mount(tester, store, scale: 2, size: const Size(320, 640), sheet: (c) => showCompletedSheet(c, store));
    // The enlarged heading, confirmation action and guidance may take more
    // vertical room; the entire drawer scrolls rather than trapping rows.
    await tester.scrollUntilVisible(find.byTooltip('Delete task: Buy groceries'), 150,
        scrollable: find.byType(Scrollable).last);
    expect(find.byTooltip('Delete task: Buy groceries'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Mark incomplete: Buy groceries')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text settings can scroll to lock-screen controls', (tester) async {
    final store = ScreenStore();
    await mount(tester, store, scale: 2, size: const Size(320, 640), sheet: (c) => showSettingsSheet(c, store));
    await tester.scrollUntilVisible(find.text('Lock Screen card'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Lock Screen card'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings text prompt exposes its accessible name and supports editing', (tester) async {
    final store = ScreenStore();
    await mount(tester, store, scale: 2, size: const Size(320, 640),
      sheet: (c) async { await promptText(c, title: 'New list'); });
    final field = find.byType(TextField);
    final data = tester.getSemantics(field).getSemanticsData();
    expect('${data.label} ${data.hint}', contains('New list'));
    await tester.enterText(field, 'Accessible list');
    expect(find.text('Accessible list'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text list editor can scroll to reset and save controls', (tester) async {
    final store = ScreenStore();
    await mount(tester, store, scale: 2, size: const Size(320, 640),
        sheet: (c) => showListEditor(c, store, store.categories[1]));
    final data = tester.getSemantics(find.byType(TextField)).getSemanticsData();
    expect('${data.label} ${data.hint}', contains('List name'));
    await tester.ensureVisible(find.text('Reset at'));
    expect(find.text('Reset at'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    expect(tester.takeException(), isNull);
  });
}
