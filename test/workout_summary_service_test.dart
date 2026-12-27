import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/l10n/app_localizations_en.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/models/workout_summary.dart';
import 'package:workout_notes/repositories/strength_records_repository.dart';
import 'package:workout_notes/services/workout_summary_service.dart';

import 'support/sql_capture.dart';
import 'support/strength_workout_seed.dart';
import 'support/test_db.dart';

final _loc = AppLocalizationsEn();

Map<String, dynamic> _set(
  double? weight,
  int? reps, {
  bool warmup = false,
  bool done = true,
  double? distance,
  int? time,
}) => {
  'weight': weight,
  'reps': reps,
  'distance': distance,
  'time_seconds': time,
  'is_warmup': warmup ? 1 : 0,
  'is_complete': done ? 1 : 0,
};

ExerciseWithSets _exercise(
  String id,
  List<Map<String, dynamic>> sets, {
  String category = 'chest',
}) => ExerciseWithSets(
  entryId: 'entry-$id',
  exerciseId: id,
  name: 'Ex $id',
  exerciseType: 'weightReps',
  categoryId: category,
  isAerobic: category == 'cardio',
  categoryName: category,
  categoryColor: Colors.red,
  sets: sets,
);

StrengthSetSample _past(
  String workout,
  DateTime date,
  String exercise,
  double weight,
  int reps,
) => StrengthSetSample(
  workoutId: workout,
  date: date,
  exerciseId: exercise,
  exerciseName: 'Ex $exercise',
  exerciseLocaleKey: null,
  categoryId: 'chest',
  weight: weight,
  reps: reps,
);

void main() {
  group('WorkoutSummaryService.totals', () {
    test('warm-ups count for nothing; volume only for completed sets', () {
      final totals = WorkoutSummaryService.totals([
        _exercise('bench', [
          _set(100, 5),
          _set(100, 5, done: false),
          _set(40, 10, warmup: true),
        ]),
        _exercise('row', [_set(60, 8)], category: 'back'),
      ], _loc);
      expect(totals.totalSets, 3);
      expect(totals.completedSets, 2);
      expect(totals.totalVolume, 500 + 480);
      expect(totals.totalDistance, 0);
      expect(totals.cardioByExercise, isEmpty);
    });

    test('distance and time of working sets feed the cardio totals', () {
      final totals = WorkoutSummaryService.totals([
        _exercise('run', [
          _set(null, null, distance: 5, time: 1500),
          _set(null, null, distance: 2, time: 600, done: false),
          _set(null, null, distance: 9, time: 900, warmup: true),
        ], category: 'cardio'),
      ], _loc);
      expect(totals.totalDistance, 7);
      expect(totals.totalCardioTime, 2100);
      final run = totals.cardioByExercise['run']!;
      expect(run.distance, 7);
      expect(run.name, 'Ex run');
    });
  });

  group('WorkoutSummaryService.strengthRecords', () {
    final earlier = DateTime(2026, 9, 1);
    final now = DateTime(2026, 9, 15);

    test('lists the records the session beat, with what they beat', () {
      final prs = WorkoutSummaryService.strengthRecords(
        loc: _loc,
        workoutId: 'today',
        exercises: [
          _exercise('bench', [_set(105, 5), _set(60, 10, warmup: true)]),
        ],
        history: [
          _past('w1', earlier, 'bench', 100, 5),
          _past('w1', earlier, 'bench', 100, 5),
        ],
        now: now,
      );
      final byType = {for (final pr in prs) pr.type: pr};
      expect(
        byType.keys,
        containsAll([PersonalRecordKind.e1rm, PersonalRecordKind.weight]),
      );
      expect(byType[PersonalRecordKind.e1rm]!.exerciseName, 'Ex bench');
      expect(byType[PersonalRecordKind.e1rm]!.previous, isNotEmpty);
      // 105 x 5 is one set against two of 100 x 5: not a volume record.
      expect(byType.containsKey(PersonalRecordKind.volume), isFalse);
    });

    test(
      'cardio exercises and unfinished sets never make strength records',
      () {
        final prs = WorkoutSummaryService.strengthRecords(
          loc: _loc,
          workoutId: 'today',
          exercises: [
            _exercise('run', [_set(50, 5)], category: 'cardio'),
            _exercise('bench', [_set(300, 5, done: false)]),
          ],
          history: [_past('w1', earlier, 'bench', 100, 5)],
          now: now,
        );
        expect(prs, isEmpty);
      },
    );

    test(
      'a saved copy of the current session cannot turn a baseline into a record',
      () {
        final prs = WorkoutSummaryService.strengthRecords(
          loc: _loc,
          workoutId: 'today',
          exercises: [
            _exercise('bench', [_set(100, 5)]),
          ],
          // Already saved rows of this very workout must be ignored.
          history: [_past('today', earlier, 'bench', 60, 5)],
          now: now,
        );
        expect(prs, isEmpty);
      },
    );
  });

  group('WorkoutSummaryService.compute', () {
    late Database db;
    late SqlLog sql;

    setUp(() async {
      (db, sql) = await installCountingTestDb();
      await seedStrengthBasics(db);
    });

    tearDown(uninstallTestDb);

    test(
      'a cardio-only summary reads weight and previous distances once',
      () async {
        await seedWorkout(
          db,
          'old',
          date: '2026-09-01',
          exercises: [
            ('treadmill', [seedSet(0, 1), seedSet(0, 1, warmup: true)]),
          ],
        );
        await db.update('sets', {'distance': 4.0, 'time_seconds': 1500});
        await db.update('sets', {'distance': 10.0}, where: 'is_warmup = 1');
        await db.insert('body_measurements', {
          'id': 'weight-1',
          'type': 'weight',
          'value': 75.0,
          'unit': 'kg',
          'date': '2026-09-14',
          'created_at': '2026-09-14T08:00:00.000',
        });
        await seedWorkout(db, 'today', date: '2026-09-15', finished: false);

        final start = DateTime(2026, 9, 15, 10);
        final summary = await WorkoutSummaryService().compute(
          loc: _loc,
          workoutId: 'today',
          exercises: [
            _exercise('bike', [
              _set(null, null, distance: 8, time: 1600),
            ], category: 'cardio'),
            _exercise('treadmill', [
              _set(null, null, distance: 5, time: 1500),
            ], category: 'cardio'),
          ],
          timerStart: start,
          timerEnd: start.add(const Duration(minutes: 40)),
          now: DateTime(2026, 9, 15, 11),
        );

        expect(summary.durationSeconds, 2400);
        expect(summary.totalDistance, 13);
        expect(sql.reads, 2);
        expect(summary.estimatedCalories, isNotNull);
        final distance = summary.prs.single;
        expect(distance.type, PersonalRecordKind.distance);
        expect(distance.exerciseName, 'Ex treadmill');
        expect(distance.value, '5.0 km');
        expect(distance.previous, '4.0 km');
      },
    );

    test('without a timer the planned duration feeds the calories', () async {
      final summary = await WorkoutSummaryService().compute(
        loc: _loc,
        workoutId: null,
        exercises: [
          _exercise('bench', [_set(100, 5), _set(100, 5)]),
        ],
      );
      expect(summary.durationSeconds, 0);
      expect(summary.prs, isEmpty);
      expect(summary.totalSets, 2);
    });
  });
}
