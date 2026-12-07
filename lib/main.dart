import 'package:flutter/material.dart';

import 'palette.dart';
import 'store.dart';
import 'theme.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PlannerApp());
}

class PlannerApp extends StatefulWidget {
  const PlannerApp({super.key});

  @override
  State<PlannerApp> createState() => _PlannerAppState();
}

class _PlannerAppState extends State<PlannerApp> with WidgetsBindingObserver {
  final store = PlannerStore();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    store.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) store.onResume();
  }

  @override
  void dispose() {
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
