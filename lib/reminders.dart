import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Schedules/cancels local reminder notifications natively
/// (AlarmManager on Android, UNUserNotificationCenter on iOS).
class ReminderBridge {
  /// Notification text used instead of a task's own text when titles are hidden.
  static const hiddenTitle = 'Task reminder';

  /// The text a notification should carry for [title].
  static String textFor(String title, {required bool hide}) =>
      hide ? hiddenTitle : title;

  static const _channel = MethodChannel('com.planner.app/reminders');

  Future<void> schedule(String id, DateTime at, String title) async {
    try {
      final ok = await _channel.invokeMethod<bool>('schedule', {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'title': title,
      });
      if (ok != true) throw StateError('Reminder scheduling failed');
    } on MissingPluginException {
      // Host tests and desktop have no native channel.
    } catch (_) {
      if (defaultTargetPlatform == TargetPlatform.android) rethrow;
    }
  }

  /// The Android native alarm table is a cache of SQLite, not a source of truth.
  Future<void> reconcilePending(List<Map<String, Object>> records) async {
    try {
      final ok = await _channel.invokeMethod<bool>('reconcile', {'records': records});
      if (ok != true) throw StateError('Reminder reconciliation failed');
    } on MissingPluginException {
      // Desktop, iOS and host tests have no Android reconciliation channel.
    }
  }

  Future<void> restorePending() async {
    try {
      await _channel.invokeMethod<bool>('restore');
    } catch (_) {
      // No native Android channel (iOS, tests or desktop).
    }
  }

  Future<void> cancel(String id) async {
    try {
      final ok = await _channel.invokeMethod<bool>('cancel', {'id': id});
      if (ok != true) throw StateError('Reminder cancellation failed');
    } on MissingPluginException {
      // Host tests and desktop have no native channel.
    } catch (_) {
      if (defaultTargetPlatform == TargetPlatform.android) rethrow;
    }
  }
}
