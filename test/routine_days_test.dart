import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/models/periodization_target.dart';

import 'support/periodization_fixtures.dart';
import 'support/strength_routines_seed.dart';
import 'support/test_db.dart';

void main() {
  final repo = DatabaseHelper.instance.routineRepo;
  late Database db;

  setUp(() async {
    db = await installTestDb();
    await seedStrengthRoutines(db);
  });
  tearDown(uninstallTestDb);

  test('a copy owns its ordered exercises and all set prescriptions', () async {
    await repo.updateRoutineDay('d2', notes: 'Easy pace');
    await repo.updateRoutineExerciseRestTime('re2', 90);
    await repo.updatePredefinedSet('pr0', isWarmup: true, weight: 27.5);
    await repo.updatePredefinedSet('pc0', distance: 1.75);
    await db.update(
      'routine_exercises',
      {'superset_group_id': 'pair'},
      where: 'routine_day_id = ?',
      whereArgs: ['d2'],
    );
    await repo.reorderRoutineExercises('d2', ['re3', 're2']);

    final id = (await repo.duplicateRoutineDay('r1', 'd2', '  Pull B  '))!;
    final copy = (await repo.getRoutineDays('r1')).last;
    expect(copy, {
      'id': id,
      'routine_id': 'r1',
      'name': 'Pull B',
      'notes': 'Easy pace',
      'order_index': 2,
    });
    final exercises = await repo.getRoutineExercises(id);
    expect(exercises.map((e) => e['exercise_id']), ['run', 'row']);
    expect(exercises.map((e) => e['rest_time_seconds']), [null, 90]);
    expect(exercises.map((e) => e['superset_group_id']), ['pair', 'pair']);
    final originalSets = await repo.getPredefinedSetsForDay('d2');
    final copySets = await repo.getPredefinedSetsForDay(id);
    for (final (i, originalId) in ['re3', 're2'].indexed) {
      final copyId = exercises[i]['id'] as String;
      expect(copyId, isNot(originalId));
      expect(copySets[copyId], [
        for (final set in originalSets[originalId]!)
          {...set, 'id': isNot(set['id']), 'routine_exercise_id': copyId},
      ]);
    }
    await repo.removeRoutineExercise(exercises.last['id'] as String);
    expect(await repo.getPredefinedSetsForDay('d2'), originalSets);
  });

  test(
    'reordering preserves workout and plan links and normalizes gaps',
    () async {
      final planning = DatabaseHelper.instance.periodizationRepo;
      final start = DateTime(2026, 9, 7);
      final end = DateTime(2026, 9, 13);
      final plan = await planning.createPlan(
        name: 'Plan',
        startDate: start,
        endDate: end,
      );
      await addPhaseFixture(
        planning,
        planId: plan.id,
        name: 'Build',
        startDate: start,
        endDate: end,
        color: 0,
        target: PeriodizationTarget(
          id: '',
          phaseId: '',
          version: 1,
          validFrom: start,
          createdAt: start,
          routineIds: const ['r1'],
        ),
      );
      await seedRoutineWorkout(
        db,
        'w',
        '2026-09-07',
        routineId: 'r1',
        dayId: 'd2',
      );
      final targets = await db.query('phase_targets');
      final workouts = await db.query('workouts');
      await repo.deleteRoutineDay('d1');
      final copy = (await repo.duplicateRoutineDay('r1', 'd2', 'Copy'))!;
      final empty = await repo.addRoutineDay('r1', 'Empty');
      expect((await repo.getRoutineDays('r1')).map((d) => d['order_index']), [
        1,
        2,
        3,
      ]);
      await repo.reorderRoutineDays('r1', [empty, copy, 'd2']);
      final days = (await repo.getRoutineSummary('r1'))!.days;
      expect(days.map((day) => day.id), [empty, copy, 'd2']);
      expect(days.map((day) => day.orderIndex), [0, 1, 2]);
      expect(days.map((day) => day.lastTrainedAt), [null, null, start]);
      expect(await db.query('workouts'), workouts);
      expect(await db.query('phase_targets'), targets);
    },
  );

  test('rejects stale, incomplete, repeated and foreign days', () async {
    final other = await repo.addRoutineDay('r2', 'Other');
    final before = await db.query('routine_days');
    expect(await repo.duplicateRoutineDay('r1', other, 'Copy'), isNull);
    await expectLater(
      repo.duplicateRoutineDay('r1', 'd1', ' '),
      throwsArgumentError,
    );
    for (final ids in [
      ['d2'],
      ['d2', 'd2'],
      ['d2', other],
      ['d2', 'missing'],
    ]) {
      await expectLater(repo.reorderRoutineDays('r1', ids), throwsStateError);
    }
    expect(await db.query('routine_days'), before);
  });

  test(
    'a failed child insert or second update rolls back the entire edit',
    () async {
      final days = await db.query('routine_days');
      final exercises = await db.query('routine_exercises');
      final sets = await db.query('predefined_sets');
      await db.execute("""
      CREATE TRIGGER fail_set BEFORE INSERT ON predefined_sets
      WHEN NEW.order_index = 1 BEGIN SELECT RAISE(ABORT, 'failure'); END
    """);
      await expectLater(
        repo.duplicateRoutineDay('r1', 'd1', 'Copy'),
        throwsA(isA<DatabaseException>()),
      );
      await db.execute("""
      CREATE TRIGGER fail_move BEFORE UPDATE ON routine_days
      WHEN NEW.order_index = 1 BEGIN SELECT RAISE(ABORT, 'failure'); END
    """);
      await expectLater(
        repo.reorderRoutineDays('r1', ['d2', 'd1']),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.query('routine_days'), days);
      expect(await db.query('routine_exercises'), exercises);
      expect(await db.query('predefined_sets'), sets);
    },
  );
}
