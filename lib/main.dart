import 'dart:async';

import 'package:flutter/material.dart';

import 'palette.dart';
import 'store.dart';
import 'theme.dart';
import 'third_party_licenses.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerPlannerLicenses();
  runApp(const PlannerApp());
}

class PlannerApp extends StatefulWidget {
  const PlannerApp({super.key});

  @override
  State<PlannerApp> createState() => _PlannerAppState();
}

class _PlannerAppState extends State<PlannerApp> with WidgetsBindingObserver {
  final store = PlannerStore();
  Timer? _resetTimer;
  Timer? _nativeSyncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(store.init());
    _startResetTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startResetTimer();
      unawaited(store.onResume());
    } else {
      _resetTimer?.cancel();
      _nativeSyncTimer?.cancel();
      // Best effort only; the OS can suspend immediately. Database commits
      // and native journal receipts remain durable independently of this.
      unawaited(store.flush());
    }
  }

  void _startResetTimer() {
    _resetTimer?.cancel();
    _nativeSyncTimer?.cancel();
    _nativeSyncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(store.checkNativeChanges());
    });
    _resetTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(store.checkDailyReset());
    });
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _nativeSyncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    store.dispose();
    super.dispose();
  }

  ThemeMode _mode(String m) =>
      m == 'light' ? ThemeMode.light : (m == 'dark' ? ThemeMode.dark : ThemeMode.system);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) => MaterialApp(
          title: store.appTitle,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light, swatchColor(store.accentId)),
          darkTheme: buildTheme(Brightness.dark, swatchColor(store.accentId)),
          themeMode: _mode(store.themeMode),
          home: HomePage(store: store),
        ),
      );
}
