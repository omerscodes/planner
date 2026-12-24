import 'package:flutter/services.dart';

/// Starts/refreshes/stops the iOS Live Activity and the Android lock-screen card.
class LockScreenBridge {
  static const _channel = MethodChannel('com.planner.app/lockscreen');

  Future<void> start({bool requestPermission = true}) =>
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
