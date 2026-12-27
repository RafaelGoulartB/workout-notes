import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/screens/workout/active_workout_screen.dart';
import 'package:workout_notes/screens/workout/future_workout_planner_screen.dart';
import 'package:workout_notes/services/rest_timer_service.dart';

import 'support/strength_home_fixtures.dart' show seedRoutineExercise;
import 'support/strength_workout_seed.dart';
import 'support/test_db.dart';
import 'support/workout_route.dart';

// A fixed Wednesday for both localized labels and date-picker selections.
const _date = '2029-03-14';

void main() {
  late Database db;

  setUp(() async {
    db = await installTestDb();
    await seedStrengthBasics(db);
    Intl.defaultLocale = 'en';
  });

  tearDown(() async {
    Intl.defaultLocale = null;
    await uninstallTestDb();
  });

  /// Seeds a planned workout with a two-set bench press and one row set.
  Future<void> seedPlanned() => seedWorkout(
    db,
    'plan',
    date: _date,
    finished: false,
    exercises: [
      ('bench', [seedSet(40, 10, warmup: true), seedSet(80, 8, done: false)]),
      ('row', [seedSet(60, 12, done: false)]),
    ],
  );

  Future<List<Object?>> open(
    WidgetTester tester, {
    String workoutId = 'plan',
    String locale = 'en',
  }) => openWorkoutRoute(
    tester,
    FutureWorkoutPlannerScreen(workoutId: workoutId),
    locale: locale,
  );

  /// The floating snack bar's action can sit under the bottom buttons of
  /// the planner, so it is pressed through its callback instead of a tap.
  Future<void> pressSnackBarAction(WidgetTester tester) async {
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('lists the planned exercises, sets and the date', (tester) async {
    await seedPlanned();
    await open(tester);

    expect(find.text('March 14'), findsOneWidget);
    expect(find.text('Wednesday, March 14, 2029'), findsOneWidget);
    expect(find.text('2 exercises'), findsOneWidget);
    expect(find.text('3 sets'), findsOneWidget);
    expect(find.text('Bench Press'), findsOneWidget);
    expect(find.text('Barbell Row'), findsOneWidget);
    // The warm-up set is marked W and the others numbered by position.
    expect(find.text('W'), findsOneWidget);
    expect(find.text('80.0'), findsOneWidget);
    expect(find.text('60.0'), findsOneWidget);
    expect(find.text('Start this workout'), findsOneWidget);
  });

  testWidgets('is localized in Portuguese', (tester) async {
    Intl.defaultLocale = 'pt';
    await seedPlanned();
    await open(tester, locale: 'pt');

    expect(find.text('14 de março'), findsOneWidget);
    expect(find.text('Quarta-feira, 14 de março de 2029'), findsOneWidget);
    expect(find.text('2 exercícios'), findsOneWidget);
    expect(find.text('3 séries'), findsOneWidget);
  });

  testWidgets(
    'empty plans offer both actions and persist rapid picker changes',
    (tester) async {
      await seedWorkout(db, 'empty', date: _date, finished: false);
      await open(tester, workoutId: 'empty');

      expect(find.text('0 exercises'), findsOneWidget);
      expect(find.text('Start this workout'), findsNothing);
      expect(find.text('Add Exercise'), findsWidgets);
      expect(find.text('Import from Routine'), findsWidgets);
      await tester.tap(find.byIcon(Icons.add).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Barbell Row'));
      await tester.tap(find.text('Barbell Row'));
      await tester.tap(find.text('Barbell Row'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Barbell Row'), findsOneWidget);
      expect(find.text('Start this workout'), findsOneWidget);

      final entries = await db.query('exercise_entries');
      expect(entries.map((e) => e['exercise_id']), ['row']);
      expect(entries.single['workout_id'], 'empty');
    },
  );

  testWidgets('a workout that no longer exists closes the screen', (
    tester,
  ) async {
    final results = await open(tester, workoutId: 'ghost');
    expect(find.byType(FutureWorkoutPlannerScreen), findsNothing);
    expect(results, [null]);
  });

  testWidgets('adding a set repeats the last set', (tester) async {
    await seedPlanned();
    await open(tester);

    await tester.tap(find.text('Add Set').first);
    await tester.pumpAndSettle();

    final sets = await db.query(
      'sets',
      where: 'exercise_entry_id = ?',
      whereArgs: ['plan-e0'],
      orderBy: 'order_index',
    );
    expect(sets, hasLength(3));
    expect(sets.last['weight'], 80);
    expect(sets.last['reps'], 8);
    expect(sets.last['is_warmup'], 0);
    expect(find.text('4 sets'), findsOneWidget);
  });

  testWidgets('the set editor discards a cancelled draft and saves a retry', (
    tester,
  ) async {
    await seedPlanned();
    await open(tester);

    final before = await db.query('sets', orderBy: 'id');
    Future<void> editSet() async {
      await tester.tap(find.text('80.0'));
      await tester.pumpAndSettle();
      expect(find.text('Bench Press · # 2'), findsOneWidget);
    }

    await editSet();
    await tester.tap(find.text('7').last);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Bench Press · # 2'), findsNothing);
    expect(await db.query('sets', orderBy: 'id'), before);

    await editSet();

    await tester.tap(find.text('8').last); // RPE 8
    await tester.tap(find.byType(Switch).first); // mark as warm-up
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final set = (await db.query('sets', where: "id = 'plan-e0-s1'")).single;
    expect(set['rpe'], 8);
    expect(set['is_warmup'], 1);
    expect(set['reps'], 8);
    expect(set['weight'], 80);
    // Both bench sets are now warm-ups.
    expect(find.text('W'), findsNWidgets(2));
  });

  testWidgets('a deleted set can be restored with undo', (tester) async {
    await seedPlanned();
    await open(tester);
    final before = await db.query('sets', orderBy: 'id');

    await tester.tap(find.text('60.0'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Set deleted'), findsOneWidget);
    expect(await db.query('sets'), hasLength(before.length - 1));
    expect(find.text('3 sets'), findsNothing);
    expect(find.text('2 sets'), findsOneWidget);

    await pressSnackBarAction(tester);
    expect(await db.query('sets', orderBy: 'id'), before);
    expect(find.text('3 sets'), findsOneWidget);
  });

  testWidgets('removing an exercise asks first, then offers feedback', (
    tester,
  ) async {
    await seedPlanned();
    await open(tester);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    expect(find.text('Remove Exercise?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await db.query('exercise_entries'), hasLength(2));

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    final entries = await db.query('exercise_entries');
    expect(entries.map((e) => e['exercise_id']), ['row']);
    expect(find.text('Bench Press'), findsNothing);
    expect(find.text('1 exercise'), findsOneWidget);
  });

  testWidgets('reordering exercises persists the new order', (tester) async {
    await seedPlanned();
    await open(tester);

    await tester.drag(
      find.byIcon(Icons.drag_handle).first,
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();

    final entries = await db.query('exercise_entries', orderBy: 'order_index');
    expect(entries.map((e) => e['exercise_id']), ['row', 'bench']);
    final names = tester
        .widgetList<Text>(find.textContaining(RegExp(r'^(Bench|Barbell)')))
        .map((t) => t.data)
        .toList();
    expect(names, ['Barbell Row', 'Bench Press']);
  });

  testWidgets('importing a routine day copies its exercises and sets', (
    tester,
  ) async {
    await seedWorkout(db, 'empty', date: _date, finished: false);
    await db.update(
      'routine_days',
      {'name': null},
      where: 'id = ?',
      whereArgs: ['push'],
    );
    await seedRoutineExercise(
      db,
      id: 'push-bench',
      dayId: 'push',
      exerciseId: 'bench',
      sets: 3,
    );
    await open(tester, workoutId: 'empty');

    await tester.tap(find.text('Import from Routine').first);
    await tester.pumpAndSettle();
    expect(find.text('Push Pull Legs'), findsOneWidget);
    await tester.tap(find.text('Push Pull Legs'));
    await tester.pumpAndSettle();
    expect(find.text('Day 1'), findsOneWidget);
    expect(find.text('Pull A'), findsOneWidget);
    await tester.tap(find.text('Day 1'));
    await tester.pumpAndSettle();

    final entries = await db.query(
      'exercise_entries',
      where: 'workout_id = ?',
      whereArgs: ['empty'],
    );
    expect(entries.map((e) => e['exercise_id']), ['bench']);
    expect(
      await db.query(
        'sets',
        where: 'exercise_entry_id = ?',
        whereArgs: [entries.single['id']],
      ),
      hasLength(3),
    );
    expect(find.text('✅ Exercises imported from routine!'), findsOneWidget);
    expect(find.text('Bench Press'), findsOneWidget);
    expect(find.text('3 sets'), findsOneWidget);
  });

  testWidgets('the menu deletes the workout after confirming', (tester) async {
    await seedPlanned();
    final results = await open(tester);

    await openMenu(tester, 'Delete Workout');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await db.query('workouts'), hasLength(1));

    await openMenu(tester, 'Delete Workout');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(await db.query('workouts'), isEmpty);
    expect(find.byType(FutureWorkoutPlannerScreen), findsNothing);
    expect(results, [true]);
  });

  testWidgets('changing the date only persists a confirmed selection', (
    tester,
  ) async {
    await seedPlanned();
    await open(tester);

    await openMenu(tester, 'Change Date');
    await tester.tap(find.text('18'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await db.query('workouts')).single['date'], _date);
    expect(find.text('✅ Date changed!'), findsNothing);

    await openMenu(tester, 'Change Date');
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('✅ Date changed!'), findsOneWidget);
    final workout = (await db.query('workouts')).single;
    expect(workout['date'], '2029-03-20');
    expect(find.text('March 20'), findsOneWidget);
  });

  testWidgets('copying a workout creates it on the chosen date', (
    tester,
  ) async {
    await seedPlanned();
    await open(tester);

    await openMenu(tester, 'Copy Workout');
    await tester.tap(find.text('21'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final workouts = await db.query('workouts', orderBy: 'date');
    expect(workouts.map((w) => w['date']), [_date, '2029-03-21']);
    final copyId = workouts.last['id'] as String;
    final copied = await db.query(
      'exercise_entries',
      where: 'workout_id = ?',
      whereArgs: [copyId],
    );
    expect(copied, hasLength(2));

    // The snackbar jumps to the copy, which replaces this screen.
    await pressSnackBarAction(tester);
    expect(find.text('March 21'), findsOneWidget);
    expect(find.text('2 exercises'), findsOneWidget);
  });

  testWidgets('start workout opens the active workout screen', (tester) async {
    await seedPlanned();
    await open(tester);

    await tester.tap(find.text('Start this workout'));
    await tester.pumpAndSettle();

    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    expect(find.text('Bench Press'), findsOneWidget);
    RestTimerService.instance.stop();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
