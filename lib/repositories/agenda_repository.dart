import 'package:sqflite/sqflite.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/models/nutrition/meal_log.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/utils/date_utils.dart';

class AgendaWorkout {
  final String id;
  final DateTime date;
  final String? name;
  final int exercises;
  final int completedSets;
  final bool started;
  final bool finished;

  const AgendaWorkout({
    required this.id,
    required this.date,
    required this.name,
    required this.exercises,
    required this.completedSets,
    required this.started,
    required this.finished,
  });

  bool get canMove => !started && !finished && completedSets == 0;
}

typedef AgendaMeal = ({MealLog log, double? calories, double? protein});

/// One row per visible session or nonempty meal, without materializing sets,
/// nutrition snapshots, or an entire training history on the home screen.
class AgendaRepository extends BaseRepository {
  Future<List<AgendaWorkout>> workouts(DateTime start) async {
    final rows = await (await db).rawQuery(
      '''
      SELECT w.id, w.date, w.start_time, w.end_time,
        COALESCE(NULLIF(rd.name, ''), r.name) AS name,
        COUNT(DISTINCT e.id) AS exercises, SUM(COALESCE(s.is_complete, 0)) AS done
      FROM workouts w JOIN exercise_entries e ON e.workout_id = w.id
      LEFT JOIN sets s ON s.exercise_entry_id = e.id
      LEFT JOIN routine_days rd ON rd.id = w.routine_day_id
      LEFT JOIN routines r ON r.id = w.routine_id
      WHERE w.date >= ? AND w.date < ?
      GROUP BY w.id ORDER BY w.date, w.start_time DESC, w.created_at DESC
    ''',
      [dateKey(start), dateKey(addDays(start, 7))],
    );
    return [
      for (final row in rows)
        AgendaWorkout(
          id: row['id'] as String,
          date: DateTime.parse(row['date'] as String),
          name: row['name'] as String?,
          exercises: row['exercises'] as int,
          completedSets: row['done'] as int,
          started: row['start_time'] != null,
          finished: row['end_time'] != null,
        ),
    ];
  }

  Future<List<AgendaMeal>> meals(DateTime start) async {
    // Unknown nutrients must not make a partial total look exact.
    final rows = await (await db).rawQuery(
      '''
      SELECT m.*,
        CASE WHEN COUNT(i.calories) = COUNT(*) THEN SUM(i.calories) END AS kcal,
        CASE WHEN COUNT(i.protein_g) = COUNT(*) THEN SUM(i.protein_g) END AS protein
      FROM meal_logs m JOIN meal_log_items i ON i.meal_log_id = m.id
      WHERE m.date >= ? AND m.date < ?
      GROUP BY m.id ORDER BY m.date, m.created_at
    ''',
      [dateKey(start), dateKey(addDays(start, 7))],
    );
    return [
      for (final row in rows)
        (
          log: MealLog.fromMap(row),
          calories: (row['kcal'] as num?)?.toDouble(),
          protein: (row['protein'] as num?)?.toDouble(),
        ),
    ];
  }

  Future<void> _requireFree(Transaction txn, DateTime date) async {
    if (dayOf(date).isBefore(dayOf(DateTime.now()))) {
      throw StateError('Past date');
    }
    final busy = await txn.rawQuery(
      '''
      SELECT 1 FROM workouts w WHERE w.date = ? AND EXISTS
        (SELECT 1 FROM exercise_entries e WHERE e.workout_id = w.id) LIMIT 1
    ''',
      [dateKey(date)],
    );
    if (busy.isNotEmpty) throw StateError('Date already occupied');
  }

  /// Revalidate inside the write transaction. A stale selection rolls the
  /// entire week back, including presets and inferred sets.
  Future<void> schedule(Map<DateTime, String> assignments) async {
    final repo = DatabaseHelper.instance.workoutRepo;
    await (await db).transaction((txn) async {
      for (final entry in assignments.entries) {
        await _requireFree(txn, entry.key);
        await repo.createRoutinePreviewIn(txn, entry.value, date: entry.key);
      }
    });
  }

  Future<void> move(AgendaWorkout workout, DateTime target) async {
    await (await db).transaction((txn) async {
      await _requireFree(txn, target);
      final changed = await txn.rawUpdate(
        '''
        UPDATE workouts SET date = ? WHERE id = ? AND date = ?
        AND start_time IS NULL AND end_time IS NULL
        AND EXISTS (SELECT 1 FROM exercise_entries WHERE workout_id = workouts.id)
        AND NOT EXISTS (SELECT 1 FROM exercise_entries e
          JOIN sets s ON s.exercise_entry_id = e.id
          WHERE e.workout_id = workouts.id AND s.is_complete = 1)
      ''',
        [dateKey(target), workout.id, dateKey(workout.date)],
      );
      if (changed != 1) throw StateError('Workout changed');
    });
  }
}
