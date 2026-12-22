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
      await _channel.invokeMethod<bool>('schedule', {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'title': title,
      });
    } catch (_) {
      // Channel missing (tests, desktop): reminders are simply skipped.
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
      await _channel.invokeMethod<bool>('cancel', {'id': id});
    } catch (_) {}
  }
}
