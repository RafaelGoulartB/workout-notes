import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/repositories/settings_repository.dart';
import 'package:workout_notes/screens/planning/periodization_home_screen.dart';
import 'package:workout_notes/screens/run/run_gear_screen.dart';
import 'package:workout_notes/screens/run/run_history_screen.dart';
import 'package:workout_notes/screens/run/run_plans_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_tracker_screen.dart';
import 'package:workout_notes/screens/workout/calendar_screen.dart';
import 'package:workout_notes/services/sleep_monitor_service.dart';
import 'package:workout_notes/widgets/goals/goals_section.dart';

import 'support/test_db.dart';

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: home),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const sleepEvents = MethodChannel('workout_notes/sleep_monitor/events');

  setUp(() async {
    db = await installTestDb();
    // The sleep monitor talks to Android; here it just answers nothing.
    SleepMonitorService.instance.resetInitializationForTest();
    messenger.setMockMethodCallHandler(SleepMonitorService.methods, (_) async {
      return null;
    });
    messenger.setMockMethodCallHandler(sleepEvents, (_) async => null);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(SleepMonitorService.methods, null);
    messenger.setMockMethodCallHandler(sleepEvents, null);
    await uninstallTestDb();
  });

  // Break just the feature under test. Unrelated queries must still work.
  Future<void> showFailure(
    WidgetTester tester,
    String table,
    Widget screen, {
    bool banner = false,
  }) async {
    await tester.runAsync(
      () => db.execute('ALTER TABLE $table RENAME TO ${table}_hidden'),
    );
    await tester.pumpWidget(_app(screen));
    final retry = find.byKey(
      Key(banner ? 'load-error-banner-retry' : 'load-error-retry'),
    );
    // The FFI backend can finish between frames. Stop as soon as retry appears.
    for (var i = 0; i < 100 && retry.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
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
    testWidgets('$name offers retry after a failed read', (tester) async {
      await showFailure(tester, table, screen);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  }
}
