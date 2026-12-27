import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/main.dart';
import 'package:workout_notes/screens/settings/data_privacy_screen.dart';
import 'package:workout_notes/state/ai_settings_notifier.dart';

import 'support/test_app.dart';
import 'support/test_db.dart';

void main() {
  late Database database;
  final restored = <String>{};

  setUp(() async {
    restored.clear();
    SharedPreferences.setMockInitialValues({
      'ai_legacy_token_migrated_v1': true,
    });
    WorkoutNotesApp.aiSettings = AiSettingsNotifier(
      prefs: await SharedPreferences.getInstance(),
    );
    addTearDown(WorkoutNotesApp.aiSettings.dispose);
    database = await installTestDb(seedMealTypes: true);
    await database.insert('sleep_entries', {
      'id': 'entry',
      'date': '2026-09-01',
      'sleep_minutes': 400,
      'source': 'manual',
      'created_at': '2026-09-01T07:00:00.000',
    });
  });

  tearDown(uninstallTestDb);

  Future<void> deleteAll(WidgetTester tester) async {
    for (final service in ['traditional_alarms', 'medication']) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel('workout_notes/$service/methods'),
        (call) async {
          if (call.method == 'restore') restored.add(service);
          return null;
        },
      );
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TestApp.en(DataPrivacyScreen()));
    expect(
      find.text('Deletes all workouts, sleep, nutrition and body measurements'),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete All Workout History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Everything'));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  }

  testWidgets('delete all wipes the data, reseeds meal types and confirms', (
    tester,
  ) async {
    await deleteAll(tester);

    expect(find.text('History deleted'), findsOneWidget);
    final sleep = await database.query('sleep_entries');
    final types = await database.query('meal_types');
    expect(sleep, isEmpty);
    expect(types, hasLength(4));
    expect(restored, {'traditional_alarms', 'medication'});
  });

  testWidgets('a failure shows a localized error and keeps the data', (
    tester,
  ) async {
    await database.execute('''
        CREATE TRIGGER block_meal_type_delete BEFORE DELETE ON meal_types
        BEGIN SELECT RAISE(ABORT, 'blocked'); END
      ''');
    await deleteAll(tester);

    expect(find.textContaining('Could not delete history'), findsOneWidget);
    expect(find.text('History deleted'), findsNothing);
    final sleep = await database.query('sleep_entries');
    expect(sleep, hasLength(1));
    expect(restored, isEmpty);
  });
}
