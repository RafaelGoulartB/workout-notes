import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'strength_workout_seed.dart';

/// A lifter in week four, with a heavier first set already logged.
Future<void> seedExercisePerformance(Database db) async {
  await seedStrengthBasics(db);
  for (final (id, name) in [
    ('bench', 'Supino reto'),
    ('row', 'Remada curvada'),
  ]) {
    await db.update(
      'exercises',
      {'name': name},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
  for (final (date, weight) in [
    ('2026-09-03', 70.0),
    ('2026-09-10', 72.5),
    ('2026-09-17', 75.0),
  ]) {
    await seedWorkout(
      db,
      date,
      date: date,
      exercises: [
        (
          'bench',
          [
            seedSet(40, 12, warmup: true),
            seedSet(weight, 10),
            seedSet(weight, 9),
            seedSet(weight - 2.5, 8),
          ],
        ),
        ('row', [seedSet(60, 10), seedSet(60, 9), seedSet(60, 8)]),
      ],
    );
  }
  await seedWorkout(
    db,
    'live',
    date: '2026-09-24',
    finished: false,
    exercises: [
      (
        'bench',
        [
          seedSet(40, 12, warmup: true),
          seedSet(77.5, 10),
          seedSet(77.5, 10, done: false),
          seedSet(75, 8, done: false),
        ],
      ),
      ('row', [for (var i = 0; i < 3; i++) seedSet(62.5, 8, done: false)]),
    ],
  );
  await db.update('sets', {
    'comment': 'Pausa curta',
  }, where: "id = 'live-e0-s2'");
}
