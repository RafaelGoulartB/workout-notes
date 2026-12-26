import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/repositories/agenda_repository.dart';
import 'package:workout_notes/utils/date_utils.dart';

import 'support/strength_home_fixtures.dart';
import 'support/test_db.dart';

void main() {
  final start = dayOf(DateTime.now());
  final next = addDays(start, 2);
  final repo = AgendaRepository();
  late Database db;
  setUp(() async {
    db = await installTestDb();
    await seedStrengthCatalog(db);
    await seedRoutine(
      db,
      id: 'r',
      name: 'Routine',
      days: [
        (id: 'a', name: 'Upper'),
        (id: 'b', name: 'Lower'),
        (id: 'empty', name: 'Empty'),
      ],
    );
    await seedRoutineExercise(
      db,
      id: 'bench-day',
      dayId: 'a',
      exerciseId: 'bench',
    );
    await seedRoutineExercise(
      db,
      id: 'squat-day',
      dayId: 'b',
      exerciseId: 'squat',
      sets: 0,
    );
  });
  tearDown(uninstallTestDb);

  test(
    'planning across month boundaries retains presets, history and rest times',
    () async {
      await seedWorkout(
        db,
        id: 'old',
        date: dateKey(addDays(start, -1)),
        routineId: 'r',
        routineDayId: 'b',
        sets: [
          seedSet('squat', 85, 6),
          seedSet('squat', 105, 3, complete: false),
        ],
      );
      final end = DateTime(start.year, start.month + 2, 0);
      await repo.schedule({end: 'a', addDays(end, 2): 'b'});
      final rows = await repo.workouts(end);
      expect(rows.map((w) => w.name), ['Upper', 'Lower']);
      expect(rows.every((w) => w.canMove), isTrue);
      final sets = await db.rawQuery(
        'SELECT * FROM sets s JOIN exercise_entries e ON e.id = s.exercise_entry_id WHERE e.workout_id != ?',
        ['old'],
      );
      expect(sets, hasLength(4));
      expect(
        sets.every(
          (s) => s['is_complete'] == 0 && s['rest_time_seconds'] == 60,
        ),
        isTrue,
      );
      expect(sets.where((s) => s['weight'] == 85), hasLength(1));
    },
  );

  test(
    'a stale, empty, past or occupied slot rolls back all scheduled sessions',
    () async {
      await repo.schedule({next: 'a'});
      for (final invalid in [
        {next: 'b'},
        {next: 'missing'},
        {addDays(next, 1): 'missing'},
        {addDays(next, 1): 'empty'},
        {addDays(start, -1): 'b'},
      ]) {
        await expectLater(
          repo.schedule({start: 'a', ...invalid}),
          throwsStateError,
        );
        expect(await db.query('workouts'), hasLength(1));
        expect(await db.query('sets'), hasLength(3));
      }
    },
  );

  test(
    'move preserves the session and checks for changes after reading',
    () async {
      await repo.schedule({start: 'a', next: 'b'});
      final original = (await repo.workouts(start)).first;
      await expectLater(repo.move(original, next), throwsStateError);
      await repo.move(original, addDays(start, 1));
      await expectLater(
        repo.move(original, addDays(start, 3)),
        throwsStateError,
      );
      final moved = (await repo.workouts(start)).first;
      expect(moved.id, original.id);
      expect(moved.date, addDays(start, 1));
      await db.update('sets', {'is_complete': 1});
      await expectLater(repo.move(moved, start), throwsStateError);
      expect((await repo.workouts(start)).first.canMove, isFalse);
      await db.update('sets', {'is_complete': 0});
      await db.update('workouts', {
        'start_time': DateTime.now().toIso8601String(),
      });
      await expectLater(repo.move(moved, start), throwsStateError);
    },
  );

  test(
    'only meals with items in the requested week count, missing values stay unknown',
    () async {
      for (final i in [-1, 0, 1, 6, 7]) {
        await db.insert('meal_logs', {
          'id': 'm$i',
          'date': dateKey(addDays(start, i)),
          'meal_type': 'lunch',
          'created_at': start.toIso8601String(),
        });
        if (i == 1) continue;
        for (final j in [0, 1]) {
          await db.insert('meal_log_items', {
            'id': 'i$i/$j',
            'meal_log_id': 'm$i',
            'food_name_snapshot': 'Food',
            'quantity': 100,
            'unit': 'g',
            'nutrition_snapshot_json': '{}',
            'calories': 250,
            'protein_g': i == 6 && j == 1 ? null : 12,
            'created_at': start.toIso8601String(),
          });
        }
      }
      final meals = await repo.meals(start);
      expect(meals.map((m) => m.calories), [500, 500]);
      expect(meals.map((m) => m.protein), [24, null]);
    },
  );
}
