import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planner/third_party_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('supplemental licenses load offline with actual native and icon terms',
      () async {
    final entries = await plannerSupplementalLicenses().toList();
    final labels = entries.expand((entry) => entry.packages).toSet();
    expect(labels.any((name) => name.contains('androidx.core:core ')), isTrue);
    expect(labels.any((name) => name.contains('org.jetbrains.kotlin:kotlin-stdlib ')),
        isTrue);
    expect(labels.any((name) => name.contains('com.getkeepsafe.relinker:relinker ')),
        isTrue);
    expect(labels.any((name) => name.contains('Material Icons')), isTrue);
    for (final entry in entries) {
      expect(entry.packages, isNotEmpty);
      expect(entry.paragraphs, isNotEmpty);
    }
    final text = entries
        .expand((entry) => entry.paragraphs)
        .map((paragraph) => paragraph.text)
        .join('\n');
    expect(text, contains('Apache License'));
    expect(text, contains('Version 2.0'));
  });

  test('supplemental notices register once in Flutter license registry', () async {
    registerPlannerLicenses();
    registerPlannerLicenses();
    final licenses = await LicenseRegistry.licenses.toList();
    final labels = licenses.expand((entry) => entry.packages).toSet();
    expect(labels.any((name) => name.contains('Material Icons')), isTrue);
    // Compare all entries rather than assuming each package has just one
    // license or copyright file.
    final expected = await plannerSupplementalLicenses().toList();
    for (final entry in expected) {
      final found = licenses.where((license) =>
          listEquals(license.packages.toList(), entry.packages.toList()) &&
          listEquals(
            license.paragraphs.map((paragraph) => paragraph.text).toList(),
            entry.paragraphs.map((paragraph) => paragraph.text).toList(),
          ));
      expect(found.length, 1);
    }
  });
}
