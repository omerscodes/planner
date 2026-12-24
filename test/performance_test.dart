import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:planner/db.dart';
import 'package:planner/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<int> generation(String file, int slot) async {
  final data = jsonDecode(await File('$file.backup.$slot.json').readAsString()) as Map;
  return (jsonDecode(data['payload'] as String) as Map)['generation'] as int;
}

// Also runs unmodified against the previous db.dart, with the same fixture,
// locked dependencies and CI runner. Timings are descriptive, never a flaky gate.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('1000-task durable checkpoint benchmark and generation continuity', () async {
    final dir = await Directory.systemTemp.createTemp('planner_perf');
    final file = '${dir.path}/planner.db';
    var db = PlannerDb(path: file);
    try {
      await db.saveCategories([
        for (final id in ['important', 'daily', 'tasks'])
          Category(id: id, title: id, sortOrder: 0),
      ]);
      await db.setMeta('seeded', '1');
      await db.saveTasks([
        for (var i = 0; i < 1000; i++)
          Task(id: 'perf_$i', title: 'Example task $i: checkpoint payload',
              categoryId: 'tasks', createdAt: DateTime.utc(2026, 1, 1)),
      ]);
      await db.checkpoint();
      await db.checkpoint(); // warm both slots
      final samples = <int>[];
      for (var i = 0; i < 25; i++) {
        await db.setMeta('benchmarkMutation', '$i');
        final clock = Stopwatch()..start();
        await db.checkpoint();
        samples.add(clock.elapsedMicroseconds);
      }
      samples.sort();
      print('PLANNER_CHECKPOINT_MEDIAN_US=${samples[12]}');
      print('PLANNER_CHECKPOINT_P90_US=${samples[22]}');
      expect(await generation(file, 1), 27);
      expect(await generation(file, 0), 26);
      await db.close();
      db = PlannerDb(path: file);
      await db.checkpoint();
      expect(await generation(file, 0), 28);
      expect(await generation(file, 1), 27);
      expect(await db.tasks(), hasLength(1000));
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });
}
