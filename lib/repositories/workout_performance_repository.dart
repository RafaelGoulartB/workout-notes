import 'package:workout_notes/models/exercise_performance.dart';
import 'package:workout_notes/repositories/workout_repository.dart';

extension WorkoutPerformanceRepository on WorkoutRepository {
  /// One bounded read for every exercise on the screen. CROSS JOIN keeps the
  /// distinct targets outside the top-five lookup (no window functions on
  /// older Android SQLite). Use the saved workout date even for backfills.
  Future<Map<String, List<ExercisePerformance>>> recentPerformances(
    String workoutId,
  ) async {
    final rows = await (await db).rawQuery(
      '''
      SELECT target.exercise_id, w.id AS workout_id, w.date, w.start_time,
             ee.id AS entry_id, s.id, s.is_warmup, s.is_complete,
             s.weight, s.reps, s.distance, s.time_seconds
      FROM (
        SELECT DISTINCT ee.exercise_id, cur.id, cur.date,
               COALESCE(cur.start_time, cur.created_at) AS cutoff
        FROM workouts cur JOIN exercise_entries ee ON ee.workout_id = cur.id
        WHERE cur.id = ?
      ) target
      CROSS JOIN workouts w
      CROSS JOIN exercise_entries ee
      LEFT JOIN sets s ON s.exercise_entry_id = ee.id
      WHERE w.id IN (
        SELECT DISTINCT prev.id
        FROM exercise_entries pe JOIN workouts prev ON prev.id = pe.workout_id
        WHERE pe.exercise_id = target.exercise_id AND prev.id <> target.id
          AND prev.end_time IS NOT NULL AND prev.end_time <> ''
          AND (prev.date < target.date OR
               (prev.date = target.date AND prev.end_time <= target.cutoff))
          AND EXISTS (SELECT 1 FROM sets done
                      WHERE done.exercise_entry_id = pe.id AND done.is_complete = 1
                        AND (done.weight > 0 OR done.reps > 0 OR
                             done.distance > 0 OR done.time_seconds > 0))
        ORDER BY prev.date DESC, prev.end_time DESC, prev.id DESC LIMIT 5
      )
      AND ee.workout_id = w.id AND ee.exercise_id = target.exercise_id
      ORDER BY target.exercise_id, w.date DESC, w.end_time DESC, w.id DESC,
               ee.order_index, ee.rowid, s.order_index, s.rowid
    ''',
      [workoutId],
    );
    final result = <String, List<ExercisePerformance>>{};
    String? workout;
    String? entry;
    for (final row in rows) {
      final date = DateTime.tryParse(row['date'] as String);
      if (date == null) continue;
      final history = result.putIfAbsent(
        row['exercise_id'] as String,
        () => [],
      );
      if (history.isEmpty || workout != row['workout_id']) {
        workout = row['workout_id'] as String;
        history.add(
          ExercisePerformance(
            date: date,
            startedAt: DateTime.tryParse(row['start_time'] as String? ?? ''),
            entries: [],
          ),
        );
      }
      if (entry != row['entry_id']) {
        entry = row['entry_id'] as String;
        history.last.entries.add([]);
      }
      if (row['id'] != null) history.last.entries.last.add(row);
    }
    return result;
  }

  /// Apply or undo in one transaction. A stale tap must never overwrite a
  /// newly logged result, a subsequent edit or a now-finished workout.
  Future<List<SetValueChange>> applySetValues(
    List<SetValueChange> changes,
  ) async {
    final batch = (await db).batch();
    for (final change in changes) {
      // Keys are restricted by SetValueChange to the exercise's metric fields.
      final unchanged = change.before.entries
          .map((e) => e.value == null ? '${e.key} IS NULL' : '${e.key} = ?')
          .join(' AND ');
      batch.update(
        'sets',
        change.after,
        where:
            '''
          id = ? AND exercise_entry_id = ? AND is_complete = 0
          AND is_warmup = ? AND $unchanged
          AND EXISTS (SELECT 1 FROM exercise_entries ee
            JOIN workouts w ON w.id = ee.workout_id
            WHERE ee.id = sets.exercise_entry_id AND w.end_time IS NULL)
        ''',
        whereArgs: [
          change.setId,
          change.entryId,
          change.warmup ? 1 : 0,
          ...change.before.values.nonNulls,
        ],
      );
    }
    final results = await batch.commit();
    return [
      for (final (index, result) in results.indexed)
        if (result == 1) changes[index],
    ];
  }
}
