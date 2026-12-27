import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/repositories/settings_repository.dart';
import 'package:workout_notes/screens/planning/periodization_home_screen.dart';
import 'package:workout_notes/screens/run/run_gear_screen.dart';
import 'package:workout_notes/screens/run/run_history_screen.dart';
import 'package:workout_notes/screens/run/run_plans_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_tracker_screen.dart';
import 'package:workout_notes/screens/workout/calendar_screen.dart';
import 'package:workout_notes/services/sleep_monitor_service.dart';
import 'package:workout_notes/widgets/goals/goals_section.dart';

import 'support/test_app.dart';
import 'support/test_db.dart';

Widget _app(Widget home) => TestApp.en(Scaffold(body: home));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;

  setUp(() async {
    db = await installTestDb();
  });

  tearDown(uninstallTestDb);

  // Break just the feature under test. Unrelated queries must still work.
  Future<void> showFailure(
    WidgetTester tester,
    String table,
    Widget screen, {
    bool banner = false,
  }) async {
    if (screen is SleepTrackerScreen) {
      SharedPreferences.setMockInitialValues({});
      SleepMonitorService.instance.resetInitializationForTest();
      for (final channel in [
        SleepMonitorService.methods,
        const MethodChannel('workout_notes/sleep_monitor/events'),
      ]) {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (_) async => null,
        );
      }
    }
    await db.execute('ALTER TABLE $table RENAME TO ${table}_hidden');
    await tester.pumpWidget(_app(screen));
    final retry = find.byKey(
      Key(banner ? 'load-error-banner-retry' : 'load-error-retry'),
    );
    await tester.pumpAndSettle();
    expect(retry, findsOneWidget);
  }

  testWidgets('goals distinguish a failed read from an empty list', (
    tester,
  ) async {
    await showFailure(
      tester,
      'user_goals',
      GoalsSection(
        db: DatabaseHelper.instance,
        settingsRepo: SettingsRepository(),
      ),
      banner: true,
    );
    expect(find.text('Could not load your data.'), findsOneWidget);
  });

  for (final (name, table, screen) in [
    ('planning', 'periodization_plans', const PeriodizationHomeScreen()),
    ('sleep', 'sleep_entries', const SleepTrackerScreen()),
    ('run plans', 'run_plans', const RunPlansScreen()),
    ('run gear', 'run_gear', const RunGearScreen()),
    ('run history', 'run_activities', const RunHistoryScreen()),
    ('calendar', 'workouts', const CalendarScreen()),
  ]) {
    testWidgets('$name recovers on retry after a failed read', (tester) async {
      await showFailure(tester, table, screen);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await db.execute('ALTER TABLE ${table}_hidden RENAME TO $table');
      final retry = find.byKey(const Key('load-error-retry'));
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  }
}
