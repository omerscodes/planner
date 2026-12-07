import 'package:flutter/services.dart';

/// Starts/refreshes/stops the iOS Live Activity and the Android lock-screen card.
class LockScreenBridge {
  static const _channel = MethodChannel('com.planner.app/lockscreen');

  Future<void> start() => _call('start');
  Future<void> refresh() => _call('refresh');
  Future<void> stop() => _call('stop');

  Future<void> _call(String method) async {
    try {
      await _channel.invokeMethod<bool>(method);
    } catch (_) {
      // Channel missing (tests, desktop) or feature unavailable: ignore.
    }
  }
}
