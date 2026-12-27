import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const supplementalLicensesAsset = 'assets/licenses/android_third_party.json';

/// Flutter already contributes the framework, engine and Pub notice bundle.
/// These additional notices cover Android Maven dependencies and icon artwork
/// that Flutter's automatic collection does not identify.
Stream<LicenseEntry> plannerSupplementalLicenses({
  AssetBundle? bundle,
}) async* {
  final decoded = jsonDecode(
    await (bundle ?? rootBundle).loadString(supplementalLicensesAsset),
  ) as Map<String, dynamic>;
  for (final value in decoded['entries'] as List<dynamic>) {
    final entry = value as Map<String, dynamic>;
    yield LicenseEntryWithLineBreaks(
      (entry['packages'] as List<dynamic>).cast<String>(),
      entry['text'] as String,
    );
  }
}

bool _registered = false;

void registerPlannerLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() => plannerSupplementalLicenses());
}
