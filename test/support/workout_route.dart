import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/l10n/app_localizations.dart';

/// Pushes the workout above a real route. Each pop records its result,
/// including null, so tests can distinguish cancellation from staying open.
Future<List<Object?>> openWorkoutRoute(
  WidgetTester tester,
  Widget screen, {
  String locale = 'en',
}) async {
  tester.view.physicalSize = const Size(600, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The test font is wider than the device font used by the menus.
  tester.platformDispatcher.textScaleFactorTestValue = 0.7;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final results = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale(locale),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final result = await Navigator.push<Object?>(
                  context,
                  MaterialPageRoute(builder: (_) => screen),
                );
                results.add(result);
              },
              child: const Text('open-workout'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open-workout'));
  await tester.pumpAndSettle();
  return results;
}
