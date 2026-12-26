import 'package:flutter/services.dart';

/// Starts/refreshes/stops the iOS Live Activity and the Android lock-screen card.
class LockScreenBridge {
  static const _channel = MethodChannel('com.planner.app/lockscreen');

  Future<void> start({bool requestPermission = false}) =>
      _call('start', {'requestPermission': requestPermission});
  Future<void> refresh() => _call('refresh');
  Future<void> stop() => _call('stop');

  Future<Map<String, String>> diagnostics() async {
    try {
      final value = await _channel.invokeMapMethod<String, String>('diagnostics');
      return value ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<void> requestNotifications() => _call('requestNotifications');

  Future<void> notificationSettings() => _call('notificationSettings');

  Future<bool> requestWidgetPin() async {
    try {
      return await _channel.invokeMethod<bool>('pinWidget') == true;
    } catch (_) {
      return false; // manual instructions remain available
    }
  }

  Future<void> _call(String method, [Map<String, dynamic>? args]) async {
    try {
      await _channel.invokeMethod<bool>(method, args);
    } catch (_) {
      // Channel missing (tests, desktop) or feature unavailable: ignore.
    }
  }
}

/// Only facts Android can report. A posted card does not guarantee visibility
/// on every OEM lock screen, and a pin request does not mean a widget exists.
class AndroidSurfaceStatus {
  const AndroidSurfaceStatus(this.values);
  final Map<String, String> values;
  bool get available => values.isNotEmpty;
  bool get notificationsBlocked => values['Notifications'] == 'blocked';
  bool get notificationPermissionMissing =>
      values['Notification permission'] == 'not granted';
  bool get notificationStatusKnown =>
      notificationsBlocked || values['Notifications'] == 'allowed';
  bool get lockChannelBlocked => values['Lock card channel'] == 'blocked';
  bool get reminderChannelBlocked => values['Reminder channel'] == 'blocked';
  bool get cardPosted => values['Lock card posted'] == 'yes';
  int? get widgetCount => int.tryParse(values['Widget instances'] ?? '');

  String get widgetSummary {
    final count = widgetCount;
    if (count == null) return 'Widget status unavailable';
    if (count == 0) return 'Not added yet';
    return count == 1 ? '1 widget added' : '$count widgets added';
  }

  String lockSummary(bool enabled) {
    if (!enabled) return 'Off. Enable to show tasks outside the app.';
    if (!available) return 'Requested on. Status unavailable.';
    if (notificationsBlocked) return 'On in Planner, but Android notifications are blocked.';
    if (lockChannelBlocked) return 'On in Planner, but Android blocks the card channel.';
    if (cardPosted) return 'Card posted. Lock-screen visibility depends on Android settings.';
    return 'Requested on. Card not posted yet; check notification settings.';
  }

  String get reminderSummary {
    if (!notificationStatusKnown) return 'Notification status unavailable';
    if (notificationsBlocked) return 'Android notifications are blocked';
    if (reminderChannelBlocked) return 'Android blocks the reminder channel';
    if (values['Reminder channel'] == null) return 'App notifications allowed; reminder status unavailable';
    return 'Notifications allowed';
  }
}
