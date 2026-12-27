import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planner/ui/privacy_policy.dart';

void main() {
  testWidgets('Android privacy policy opens locally and can be closed',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAndroidPrivacyPolicy(context),
            child: const Text('Open privacy'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open privacy'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    final body = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(body.data, contains('Clearing app storage or uninstalling'));
    expect(body.data, contains('does not collect, transmit or share'));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsNothing);
  });
}
