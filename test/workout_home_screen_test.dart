import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/database/database_schema.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/main.dart';
import 'package:workout_notes/screens/main_shell.dart';
import 'package:workout_notes/screens/nutrition/nutrition_home_screen.dart';
import 'package:workout_notes/screens/workout/workout_home_screen.dart';
import 'package:workout_notes/state/sections_notifier.dart';
import 'package:workout_notes/utils/date_utils.dart';

import 'support/strength_home_fixtures.dart';
import 'support/test_db.dart';

Future<void> _pumpHome(
  WidgetTester tester, {
  Widget home = const WorkoutHomeScreen(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('pt'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
  // The active-workout indicator pulses indefinitely.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database database;

  setUpAll(initSqfliteFfiForTests);

  setUp(() async {
    database = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 54,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseSchema.onCreate,
      ),
    );
    DatabaseHelper.overrideDatabase = database;
  });

  tearDown(() async {
    DatabaseHelper.overrideDatabase = null;
    await database.close();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('the shell keeps the workout hub alive and refreshes on return', (
    tester,
  ) async {
    phone(tester);
    WorkoutNotesApp.sections = SectionsNotifier();
    addTearDown(WorkoutNotesApp.sections.dispose);
    await _pumpHome(tester, home: const MainShell());
    Future<void> switchTo(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final label in ['Início', 'Treino', 'Sono', 'Nutrição', 'Progresso']) {
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    expect(find.byType(WorkoutHomeScreen, skipOffstage: false), findsNothing);
    await switchTo('Treino');
    final home = find.byType(WorkoutHomeScreen);
    final original = tester.state(home);
    expect(find.byKey(const Key('workout-home-strength-hub')), findsOneWidget);
    expect(find.byKey(const Key('workout-home-run-hub')), findsOneWidget);
    expect(find.byType(NutritionHomeScreen, skipOffstage: false), findsNothing);
    await switchTo('Nutrição');
    expect(find.byType(NutritionHomeScreen), findsOneWidget);
    await switchTo('Treino');
    expect(tester.state(home), same(original));
    expect(tester.widget<WorkoutHomeScreen>(home).refreshToken, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('first launch shows the empty state and both hub cards', (
    tester,
  ) async {
    phone(tester);
    await _pumpHome(tester);

    expect(find.text('Nenhum treino ainda'), findsOneWidget);
    expect(find.byKey(const Key('workout-home-strength-hub')), findsOneWidget);
    expect(find.byKey(const Key('workout-home-run-hub')), findsOneWidget);
    // The old tools grid, quick actions and long lists moved to the hubs.
    expect(find.text('FERRAMENTAS'), findsNothing);
    expect(find.text('AÇÕES RÁPIDAS'), findsNothing);
    expect(find.text('TREINOS CONCLUÍDOS'), findsNothing);
  });

  Future<String> seedCompletedWorkout() async {
    final today = dateKey(DateTime.now());

    await seedRoutine(
      database,
      id: 'ppl',
      name: 'PPL',
      days: [(id: 'push', name: 'Push A')],
    );
    await database.insert('exercises', {
      'id': 'test-bench',
      'name': 'Bench',
      'category_id': 'chest',
      'created_at': '2026-01-01T00:00:00.000',
    });
    await seedWorkout(
      database,
      id: 'today-done',
      date: today,
      routineId: 'ppl',
      routineDayId: 'push',
      sets: [seedSet('test-bench', 100, 5)],
    );
    return today;
  }

  testWidgets('with history: finished-only weekly overview and hubs', (
    tester,
  ) async {
    phone(tester);
    final today = await seedCompletedWorkout();
    // A planned workout must not count as a completed session.
    await seedWorkout(
      database,
      id: 'planned',
      date: today,
      finished: false,
      sets: [seedSet('test-bench', 100, 5)],
    );

    await _pumpHome(tester);

    // Week rings, today's agenda (done), training areas and recents.
    expect(find.byKey(const Key('workout-home-ring-strength')), findsOneWidget);
    expect(find.text('HOJE'), findsOneWidget);
    // Legend + the done badge in today's agenda.
    expect(find.text('Feito'), findsNWidgets(2));
    expect(find.text('SEUS TREINOS'), findsOneWidget);
    // Only the finished workout counts (the planned one does not).
    expect(
      find.descendant(
        of: find.byKey(const Key('workout-home-ring-strength')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(find.text('Nenhum treino ainda'), findsNothing);
  });

  testWidgets('a failed read is an error with retry, not the empty state', (
    tester,
  ) async {
    phone(tester);
    await database.execute(
      'ALTER TABLE run_activities RENAME TO run_activities_hidden',
    );
    await _pumpHome(tester);

    expect(find.byKey(const Key('load-error-retry')), findsOneWidget);
    expect(find.text('Nenhum treino ainda'), findsNothing);

    await database.execute(
      'ALTER TABLE run_activities_hidden RENAME TO run_activities',
    );
    await tester.tap(find.byKey(const Key('load-error-retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('load-error-retry')), findsNothing);
    expect(find.text('Nenhum treino ainda'), findsOneWidget);
  });

  testWidgets('a failed refresh keeps the data on screen with a retry', (
    tester,
  ) async {
    // Wider than the other cases: the streak chip needs room in test fonts.
    tester.view.physicalSize = const Size(480 * 2, 800 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await seedCompletedWorkout();
    await _pumpHome(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('workout-home-ring-strength')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    await database.execute(
      'ALTER TABLE run_activities RENAME TO run_activities_hidden',
    );
    // Pull to refresh.
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('load-error-banner-retry')), findsOneWidget);
    // The earlier data is still there (today's agenda), not an empty state.
    expect(find.text('HOJE'), findsOneWidget);
    expect(find.text('Nenhum treino ainda'), findsNothing);
  });
}
