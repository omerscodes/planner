import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planner/lock_screen.dart';
import 'package:planner/models.dart';
import 'package:planner/ui/sheets.dart';

import 'accessibility_test.dart' show ScreenStore, mount;

class JourneyStore extends ScreenStore {
  String? addedTo;
  String? listAdded;
  Set<String>? cleared;
  bool pinRequested = false;
  bool? removedExamples;
  bool pinSupported = false;
  int notificationRequests = 0;
  int settingsOpens = 0;
  bool grantNotifications = false;
  AndroidSurfaceStatus status = const AndroidSurfaceStatus({
    'Notifications': 'blocked', 'Notification permission': 'not granted', 'Lock card channel': 'blocked',
    'Reminder channel': 'blocked', 'Lock card posted': 'no', 'Widget instances': '0',
  });

  @override
  Future<void> finishStarterGuide({required bool removeExamples}) async {
    removedExamples = removeExamples;
    showStarterGuide = false;
    notifyListeners();
  }
  @override
  Future<AndroidSurfaceStatus> surfaceStatus() async => status;
  @override
  Future<void> requestNotifications() async {
    notificationRequests++;
    if (grantNotifications) {
      status = const AndroidSurfaceStatus({
        'Notifications': 'allowed', 'Notification permission': 'granted',
        'Lock card channel': 'enabled', 'Reminder channel': 'enabled',
        'Widget instances': '0', 'Lock card posted': 'yes',
      });
    }
  }
  @override
  Future<void> openNotificationSettings() async { settingsOpens++; }
  @override
  Future<bool> requestWidgetPin() async {
    pinRequested = true;
    return pinSupported;
  }
  @override
  Future<void> setLockScreen(bool value) async {
    lockScreen = value;
    notifyListeners();
  }
  @override
  Future<void> setHideTaskTitles(bool value) async {
    hideTaskTitles = value;
    notifyListeners();
  }
  @override
  Future<void> addTask({required String title, required String categoryId,
      bool important = false, DateTime? due, DateTime? reminderAt, String? tag}) async {
    addedTo = categoryId;
    rows.add(Task(id: 'added', title: title, categoryId: categoryId,
        createdAt: DateTime.now(), isImportant: important,
        dueDate: due, reminderAt: reminderAt, tagLabel: tag));
    notifyListeners();
  }
  @override
  Future<void> addCategory(String title) async {
    listAdded = title;
    categories.add(Category(id: 'new', title: title, sortOrder: categories.length));
    notifyListeners();
  }
  @override
  Future<void> clearCompleted({Set<String>? taskIds}) async {
    cleared = taskIds;
    rows.removeWhere((t) => (taskIds ?? {}).contains(t.id));
    notifyListeners();
  }
}

void main() {

  test('Android setup status does not confuse a request with success', () {
    const unknown = AndroidSurfaceStatus({});
    expect(unknown.widgetSummary, 'Widget status unavailable');
    expect(unknown.notificationPermissionMissing, isFalse);
    expect(unknown.reminderSummary, 'Notification status unavailable');
    const legacyBlocked = AndroidSurfaceStatus({'Notifications': 'blocked', 'Notification permission': 'not required'});
    expect(legacyBlocked.notificationPermissionMissing, isFalse);
    expect(legacyBlocked.reminderSummary, 'Android notifications are blocked');
    const runtimeBlocked = AndroidSurfaceStatus({'Notifications': 'blocked', 'Notification permission': 'not granted'});
    expect(runtimeBlocked.notificationPermissionMissing, isTrue);
    expect(unknown.lockSummary(true), contains('Status unavailable'));
    const blocked = AndroidSurfaceStatus({'Notifications': 'blocked', 'Widget instances': '0'});
    expect(blocked.widgetSummary, 'Not added yet');
    expect(blocked.lockSummary(true), contains('blocked'));
    const posted = AndroidSurfaceStatus({'Notifications': 'allowed', 'Lock card posted': 'yes', 'Widget instances': '2'});
    expect(posted.widgetSummary, '2 widgets added');
    expect(posted.lockSummary(true), contains('depends on Android settings'));
  });

  testWidgets('first-run guide remains operable at 200 percent text size', (tester) async {
    final store = JourneyStore()..showStarterGuide = true;
    await mount(tester, store, scale: 2, size: const Size(320, 640));
    expect(find.text('Welcome to Planner'), findsOneWidget);
    final keep = find.text('Keep examples');
    // The guide is a single tall scroll item at 200%: a built widget is not
    // necessarily visible. Drag until its target is genuinely hit-testable.
    for (var i = 0; i < 16 && keep.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -220));
      await tester.pumpAndSettle();
    }
    expect(keep.hitTestable(), findsOneWidget);
    await tester.tap(keep.hitTestable());
    await tester.pumpAndSettle();
    expect(store.removedExamples, isFalse);
    expect(store.showStarterGuide, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty list action preselects its list and validates task title', (tester) async {
    final store = JourneyStore();
    store.rows.clear();
    await mount(tester, store, size: const Size(430, 1000));
    final add = find.text('Add task to Daily Tasks');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Daily Tasks')).selected, isTrue);
    final submit = find.widgetWithText(FilledButton, 'Add task');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter a task title'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'A personal task');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(store.addedTo, 'daily');
    expect(store.rows.single.title, 'A personal task');
  });

  testWidgets('date and reminder pickers do not restore editor keyboard focus', (tester) async {
    final store = JourneyStore();
    await mount(tester, store, size: const Size(430, 1000),
      sheet: (c) => showQuickAddSheet(c, store));
    final editor = find.byType(EditableText).first;
    await tester.enterText(find.byType(TextField).first, 'Reminder task');
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
    await tester.tap(find.widgetWithText(InputChip, 'Due date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isFalse);
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
    await tester.tap(find.widgetWithText(InputChip, 'Reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.textContaining('Notifications are blocked'), findsOneWidget);
    expect(store.notificationRequests, 0);
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(store.notificationRequests, 1);
    expect(find.textContaining('Notifications are blocked'), findsOneWidget);
    final submit = find.widgetWithText(FilledButton, 'Add task');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(store.rows.singleWhere((t) => t.title == 'Reminder task').reminderAt, isNotNull);
    expect(store.notificationRequests, 1, reason: 'Saving must not ask again after denial');
  });

  testWidgets('list name is required and cancel does not create a list', (tester) async {
    final store = JourneyStore();
    await mount(tester, store, sheet: (c) => showAddList(c, store));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(store.listAdded, isNull);
    await tester.enterText(find.byType(TextField), 'Personal');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.listAdded, 'Personal');
  });

  testWidgets('bulk clear requires confirmation and keeps recurring completed tasks', (tester) async {
    final store = JourneyStore();
    store.rows = [for (final t in store.rows) t.id == 'two' ? t.copyWith(isDone: true) : t];
    await mount(tester, store, sheet: (c) => showCompletedSheet(c, store));
    await tester.tap(find.text('Clear non-recurring'));
    await tester.pumpAndSettle();
    expect(find.text('Clear completed tasks?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.cleared, isNull);
    await tester.tap(find.text('Clear non-recurring'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear tasks'));
    await tester.pumpAndSettle();
    expect(store.cleared, {'three'});
    expect(store.rows.any((t) => t.id == 'two' && t.isDone), isTrue);
    expect(find.text('Clear non-recurring'), findsNothing);
  });

  testWidgets('optional setup and manufacturer help stay reachable at 200 percent', (tester) async {
    final store = JourneyStore();
    await mount(tester, store, scale: 2, size: const Size(320, 640));
    await tester.tap(find.byTooltip('Widget and lock-screen setup'));
    await tester.pumpAndSettle();
    final guide = find.widgetWithText(ListTile, 'Widget and lock-screen setup');
    await tester.ensureVisible(guide);
    await tester.pumpAndSettle();
    await tester.tap(guide.hitTestable());
    await tester.pumpAndSettle();
    final phoneHelp = find.text('Phone-specific help');
    await tester.ensureVisible(phoneHelp);
    await tester.pumpAndSettle();
    final guideScroll = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable));
    for (var i = 0; i < 20 && phoneHelp.hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(guideScroll.first, const Offset(0, -180));
      await tester.pumpAndSettle();
    }
    expect(phoneHelp.hitTestable(), findsOneWidget);
    await tester.tap(phoneHelp.hitTestable());
    await tester.pumpAndSettle();
    expect(find.textContaining('Samsung Galaxy:'), findsOneWidget);
    expect(find.textContaining('Xiaomi / Redmi / POCO:'), findsOneWidget);
    expect(find.textContaining('Pixel / other Android:'), findsOneWidget);
    expect(find.textContaining('Do not disable your screen lock'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Close').hitTestable());
    await tester.pumpAndSettle();
    expect(store.notificationRequests, 0);
    expect(store.pinRequested, isFalse);
    expect(store.lockScreen, isFalse);
  });

  testWidgets('phone setup links show blocked state, pin fallback and privacy', (tester) async {
    final store = JourneyStore();
    await mount(tester, store, size: const Size(430, 1100));
    await tester.tap(find.byTooltip('Widget and lock-screen setup'));
    await tester.pumpAndSettle();
    expect(find.text('Home-screen widget: Not added yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Lock Screen card'));
    await tester.pumpAndSettle();
    expect(store.lockScreen, isTrue);
    expect(store.notificationRequests, 0, reason: 'Enabling the preference does not request permission');
    expect(find.text('On in Planner, but Android notifications are blocked.'), findsOneWidget);
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(store.notificationRequests, 1);
    expect(find.text('On in Planner, but Android notifications are blocked.'), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Hide task titles outside Planner'));
    await tester.pumpAndSettle();
    expect(store.hideTaskTitles, isTrue);
    await tester.tap(find.widgetWithText(ListTile, 'Widget and lock-screen setup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add home widget'));
    await tester.pumpAndSettle();
    expect(store.pinRequested, isTrue);
    expect(find.textContaining('did not accept an automatic widget request'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    store.grantNotifications = true;
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(store.notificationRequests, 2);
    expect(find.text('Allow notifications'), findsNothing);
    expect(find.textContaining('Card posted.'), findsOneWidget);
    store.status = const AndroidSurfaceStatus({'Notifications': 'allowed', 'Notification permission': 'granted', 'Widget instances': '1', 'Lock card posted': 'yes'});
    await tester.tap(find.text('Refresh setup status'));
    await tester.pumpAndSettle();
    expect(find.text('Home-screen widget: 1 widget added'), findsOneWidget);
    expect(find.textContaining('Card posted.'), findsOneWidget);
  });
}
