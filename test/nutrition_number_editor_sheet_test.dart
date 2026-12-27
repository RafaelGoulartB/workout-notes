import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/widgets/nutrition/settings/nutrition_settings_sheets.dart';

import 'support/test_app.dart';

void main() {
  const number = NumberEditorSheet(
    title: 'Protein',
    unit: 'g',
    initial: 120.25,
  );

  Future<T?> openSheet<T>(
    WidgetTester tester,
    Widget sheet,
    Future<void> Function() interact,
  ) async {
    late Future<T?> result;
    await tester.pumpWidget(
      TestApp.en(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => result = showModalBottomSheet<T>(
                context: context,
                isScrollControlled: true,
                builder: (_) => sheet,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await interact();
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('dismissing without saving leaves the value unchanged', (
    tester,
  ) async {
    final result = await openSheet<(double?,)>(tester, number, () async {
      await tester.tapAt(const Offset(10, 10));
    });
    expect(result, isNull);
  });

  testWidgets('saving an empty field clears the value', (tester) async {
    final result = await openSheet<(double?,)>(tester, number, () async {
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('Save'));
    });
    expect(result, isNotNull);
    expect(result!.$1, isNull);
  });

  testWidgets('saving a number returns it', (tester) async {
    final result = await openSheet<(double?,)>(tester, number, () async {
      expect(find.text('120.25'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '145,5');
      await tester.tap(find.text('Save'));
    });
    expect(result?.$1, 145.5);
  });
  testWidgets('incomplete adjustments cannot replace an existing percentage', (
    tester,
  ) async {
    const sheet = AdjustmentPickerSheet(tdee: 2000, initialPercent: -12.25);
    final result = await openSheet<double>(tester, sheet, () async {
      expect(find.text('-12.25'), findsOneWidget);
      for (final invalid in ['-', '100', '-100', '1.2.3']) {
        await tester.enterText(find.byType(TextField), invalid);
        await tester.pump();
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
      }
      await tester.enterText(find.byType(TextField), '7,5');
      await tester.pump();
      await tester.tap(find.text('Save'));
    });
    expect(result, 7.5);
  });
}
