import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planner/db.dart';
import 'package:planner/models.dart';
import 'package:planner/sync_bridge.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('batched metadata preserves values, missing keys and large lists', () async {
    final db = PlannerDb(path: inMemoryDatabasePath);
    addTearDown(db.close);
    await db.transaction((txn) async {
      for (var i = 0; i < 805; i++) {
        await txn.setMeta('k$i', 'v$i');
      }
    });
    final keys = List.generate(805, (i) => 'k$i');
    final out = await db.getMetas([...keys, 'missing', 'k0']);
    expect(out.length, 805);
    for (var i = 0; i < 805; i++) {
      expect(out['k$i'], 'v$i');
    }
    expect(out['missing'], isNull);
    expect(await db.getMetas([]), isEmpty);
  });

  test('overlapping checkpoint requests retain distinct recoverable generations', () async {
    final dir = await Directory.systemTemp.createTemp('planner_checkpoint_queue');
    final path = '${dir.path}/planner.db';
    final db = PlannerDb(path: path);
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    await db.saveCategories([
      for (final id in ['important', 'daily', 'tasks'])
        Category(id: id, title: id, sortOrder: 0),
    ]);
    await db.setMeta('seeded', '1');
    await Future.wait(List.generate(5, (_) => db.checkpoint()));
    Future<int> generation(int slot) async {
      final json = jsonDecode(await File('$path.backup.$slot.json').readAsString()) as Map;
      return (jsonDecode(json['payload'] as String) as Map)['generation'] as int;
    }
    expect(await generation(0), 4);
    expect(await generation(1), 5);
  });

  test('iOS bridge retains payload and requests native widget refresh', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('com.planner.app/widget');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? stored;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'publish') {
        stored = (call.arguments as Map)['json'] as String;
        return true;
      }
      if (call.method == 'read') return stored;
      throw PlatformException(code: 'unexpected');
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final bridge = WidgetSyncBridge();
    expect(bridge.usesNativeJournal, isFalse);
    await bridge.init();
    await bridge.write('{"test":true}');
    expect(await bridge.read(), '{"test":true}');
    expect(calls, ['publish', 'read']);
  });
}
