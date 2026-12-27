import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/models/periodization_phase.dart';
import 'package:workout_notes/models/periodization_plan.dart';
import 'package:workout_notes/models/periodization_target.dart';
import 'package:workout_notes/screens/workout/active_workout_screen.dart';
import 'package:workout_notes/services/rest_timer_service.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/workout/exercise_card.dart';

import 'support/strength_home_fixtures.dart'
    show seedRoutine, seedRoutineExercise;
import 'support/strength_workout_seed.dart';
import 'support/test_db.dart';
import 'support/workout_route.dart';

void main() {
  late Database db;

  setUp(() async {
    db = await installTestDb();
    await seedStrengthBasics(db);
    Intl.defaultLocale = 'en';
  });

  tearDown(() async {
    RestTimerService.instance.stop();
    Intl.defaultLocale = null;
    await uninstallTestDb();
  });

  Future<void> seedLive({List<String> exercises = const ['bench']}) =>
      seedWorkout(
        db,
        'live',
        date: dateKey(DateTime.now()),
        finished: false,
        exercises: [
          for (final id in exercises)
            (id, [seedSet(80, 8, done: false), seedSet(80, 8, done: false)]),
        ],
      );

  Future<List<Object?>> open(WidgetTester tester, {bool preview = false}) =>
      openWorkoutRoute(
        tester,
        preview
            ? const ActiveWorkoutScreen(routineDayId: 'push')
            : const ActiveWorkoutScreen(workoutId: 'live'),
      );

  Future<void> openMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  /// Taps the rest-time chip of the first exercise card.
  Future<void> openRestSheet(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(ExerciseCard).first,
        matching: find.byIcon(Icons.timer_outlined),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<int?> restOf() async =>
      (await db.query(
            'exercise_entries',
            where: "id = 'live-e0'",
          )).single['rest_time_seconds']
          as int?;

  testWidgets(
    'back drops a preview but preserves edits before the timer starts',
    (tester) async {
      await seedRoutineExercise(
        db,
        id: 'preset',
        dayId: 'push',
        exerciseId: 'bench',
        sets: 2,
      );
      await open(tester, preview: true);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(await db.query('workouts'), isEmpty);
      await tester.tap(find.text('open-workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Set'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(await db.query('workouts'), hasLength(1));
      expect(await db.query('sets'), hasLength(3));
    },
  );

  group('importing a routine day', () {
    testWidgets('appends the chosen day to the open workout', (tester) async {
      await seedLive();
      await seedRoutineExercise(
        db,
        id: 'pull-row',
        dayId: 'pull',
        exerciseId: 'row',
        sets: 3,
      );
      await open(tester);
      expect(find.byType(ExerciseCard), findsOneWidget);

      await openMenu(tester, 'Import from Routine');
      expect(find.text('Select Routine'), findsOneWidget);
      expect(find.text('Plan target'), findsNothing);
      await tester.tap(find.text('Push Pull Legs'));
      await tester.pumpAndSettle();
      expect(find.text('Select the day to import'), findsOneWidget);
      expect(find.text('Push A'), findsOneWidget);
      await tester.tap(find.text('Pull A'));
      await tester.pumpAndSettle();

      final entries = await db.query(
        'exercise_entries',
        where: "workout_id = 'live'",
        orderBy: 'order_index',
      );
      expect(entries.map((e) => e['exercise_id']), ['bench', 'row']);
      expect(find.byType(ExerciseCard), findsNWidgets(2));
      expect(find.text('Barbell Row'), findsOneWidget);
      expect(find.text('✅ Exercises imported from routine!'), findsOneWidget);
    });

    testWidgets('backing out of the day list imports nothing', (tester) async {
      await seedLive();
      await open(tester);

      await openMenu(tester, 'Import from Routine');
      await tester.tap(find.text('Push Pull Legs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      expect(find.text('✅ Exercises imported from routine!'), findsNothing);
      expect(await db.query('exercise_entries'), hasLength(1));
    });

    testWidgets('the routine linked to today\'s plan comes first, marked', (
      tester,
    ) async {
      final today = dayOf(DateTime.now());
      final start = addDays(today, -7);
      final end = addDays(today, 21);
      final now = DateTime.now();
      await seedLive();
      await seedRoutine(
        db,
        id: 'full',
        name: 'Full body',
        days: [(id: 'full-a', name: 'Full A')],
      );
      await db.insert(
        'periodization_plans',
        PeriodizationPlan(
          id: 'plan',
          name: 'Plan',
          startDate: start,
          endDate: end,
          status: PeriodizationPlanStatus.active,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );
      await db.insert(
        'periodization_phases',
        PeriodizationPhase(
          id: 'phase',
          planId: 'plan',
          name: 'Build',
          color: 0xFF2196F3,
          startDate: start,
          endDate: end,
          orderIndex: 0,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );
      await db.insert(
        'phase_targets',
        PeriodizationTarget(
          id: 'target',
          phaseId: 'phase',
          version: 1,
          validFrom: start,
          routineIds: const ['full'],
          createdAt: now,
        ).toMap(),
      );
      await open(tester);

      await openMenu(tester, 'Import from Routine');
      expect(find.text('Plan target'), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      final names = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(ListTile),
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data)
          .whereType<String>()
          .where((t) => t == 'Full body' || t == 'Push Pull Legs')
          .toList();
      expect(names, ['Full body', 'Push Pull Legs']);
    });
  });

  group('rest time', () {
    testWidgets('rest presets persist and display minutes or seconds', (
      tester,
    ) async {
      await seedLive();
      await open(tester);
      expect(find.text('1:30'), findsOneWidget);

      await openRestSheet(tester);
      expect(find.text('Rest Time'), findsOneWidget);
      expect(find.text('Bench Press'), findsWidgets);
      await tester.tap(find.text('2min0s'));
      await tester.pumpAndSettle();

      expect(await restOf(), 120);
      expect(find.text('2:00'), findsOneWidget);
      expect(find.text('Rest Time'), findsNothing);

      await openRestSheet(tester);
      await tester.tap(find.text('30s'));
      await tester.pumpAndSettle();

      expect(await restOf(), 30);
      expect(find.text('30s'), findsOneWidget);
    });

    testWidgets('a custom time is saved, invalid ones are refused', (
      tester,
    ) async {
      await seedLive();
      await open(tester);

      await openRestSheet(tester);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(find.text('Custom Time'), findsOneWidget);
      // The field starts at the current rest time.
      expect(find.text('90'), findsOneWidget);

      for (final bad in ['0', 'abc', '']) {
        await tester.enterText(find.byType(TextField), bad);
        await tester.tap(find.text('Set'));
        await tester.pumpAndSettle();
        expect(find.text('Custom Time'), findsOneWidget, reason: '"$bad"');
      }
      expect(await restOf(), isNull);

      await tester.enterText(find.byType(TextField), '45');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();
      expect(find.text('Custom Time'), findsNothing);
      expect(await restOf(), 45);
      expect(find.text('45s'), findsOneWidget);
    });

    testWidgets('cancelling the custom dialog keeps the rest time', (
      tester,
    ) async {
      await seedLive();
      await open(tester);

      await openRestSheet(tester);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Custom Time'), findsNothing);
      expect(await restOf(), isNull);
    });
  });

  group('exercise picker', () {
    testWidgets('adds an exercise with its category', (tester) async {
      await seedLive();
      await open(tester);

      await tester.tap(find.text('Add Exercise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Barbell Row'));
      await tester.pumpAndSettle();

      final entries = await db.query(
        'exercise_entries',
        where: "workout_id = 'live'",
        orderBy: 'order_index',
      );
      expect(entries.map((e) => e['exercise_id']), ['bench', 'row']);
    });

    testWidgets('tapping an exercise that is already in removes it', (
      tester,
    ) async {
      await seedLive(exercises: ['bench', 'row']);
      await open(tester);
      expect(find.byType(ExerciseCard), findsNWidgets(2));

      await tester.tap(find.text('Add Exercise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chest').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bench Press').last);
      await tester.pumpAndSettle();

      final entries = await db.query('exercise_entries');
      expect(entries.map((e) => e['exercise_id']), ['row']);
    });
  });

  testWidgets('a workout stays open until deletion is confirmed', (
    tester,
  ) async {
    await seedLive();
    final results = await open(tester);

    await openMenu(tester, 'Delete Workout');
    expect(find.text('Are you sure?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(await db.query('workouts'), hasLength(1));
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    expect(results, isEmpty);

    await openMenu(tester, 'Delete Workout');
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(await db.query('workouts'), isEmpty);
    expect(await db.query('exercise_entries'), isEmpty);
    expect(await db.query('sets'), isEmpty);
    expect(find.byType(ActiveWorkoutScreen), findsNothing);
    expect(results, [true]);
  });
}
