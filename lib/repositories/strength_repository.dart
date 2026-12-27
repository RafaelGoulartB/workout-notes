import 'package:collection/collection.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workout_notes/models/strength_workout_summary.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/repositories/workout_sql.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/workout_estimator.dart';

/// The routine (and day) a workout was last trained from.
class StrengthLastRoutineUse {
  final String routineId;
  final String? routineDayId;
  final DateTime date;

  const StrengthLastRoutineUse({
    required this.routineId,
    required this.routineDayId,
    required this.date,
  });
}

/// Batched read queries for the gym hub. Only finished workouts
/// (`end_time` set) and completed, non-warm-up sets of anaerobic exercises
/// are counted, so planned or abandoned sessions never inflate the numbers.
class StrengthRepository extends BaseRepository {
  static const _mostRecent = 'w.date DESC, w.start_time DESC, w.id DESC';

  /// Finished workouts with at least one completed working set, newest
  /// first. [from]/[to] bound the workout date (inclusive).
  Future<List<StrengthWorkoutSummary>> loadFinishedWorkouts({
    DateTime? from,
    DateTime? to,
    int? limit,
  }) async {
    final database = await db;

    // Apply the limit to qualifying workouts before grouping their sets.
    // Keep an open lower bound for the date index. SQLite's CROSS JOIN
    // keeps the filtered workouts first instead of scanning all sets.
    final recent = limit == null
        ? ''
        : 'AND ${WorkoutSql.hasStrengthSet} ORDER BY $_mostRecent LIMIT ?';
    final rows = await database.rawQuery(
      '''
      SELECT w.id, w.date, w.start_time, w.end_time, w.duration_seconds,
        w.feeling_rating, w.routine_id, w.routine_day_id,
        rd.name AS routine_day_name, r.name AS routine_name,
        e.category_id, COUNT(*) AS sets, COUNT(DISTINCT ee.id) AS exercises,
        COALESCE(SUM(s.weight * s.reps), 0) AS volume
      FROM (
        SELECT * FROM workouts w
        WHERE ${WorkoutSql.finished}
          AND w.date >= ?
          ${to == null ? '' : 'AND w.date <= ?'}
          $recent
      ) w
      CROSS JOIN exercise_entries ee ON ee.workout_id = w.id
      CROSS JOIN sets s ON s.exercise_entry_id = ee.id
      JOIN exercises e ON e.id = ee.exercise_id
      LEFT JOIN exercise_categories c ON c.id = e.category_id
      LEFT JOIN routine_days rd ON rd.id = w.routine_day_id
      LEFT JOIN routines r ON r.id = COALESCE(w.routine_id, rd.routine_id)
      WHERE ${WorkoutSql.workSet} AND ${WorkoutSql.anaerobic}
      GROUP BY w.id, e.category_id
      ORDER BY $_mostRecent, sets DESC, e.category_id ASC
      ''',
      [from == null ? '' : dateKey(from), if (to != null) dateKey(to), ?limit],
    );
    return rows.groupListsBy((row) => row['id']).values.map(_summary).toList();
  }

  static StrengthWorkoutSummary _summary(
    List<Map<String, Object?>> categories,
  ) {
    final row = categories.first;
    final start = DateTime.tryParse(row['start_time'] as String? ?? '');
    final end = DateTime.tryParse(row['end_time'] as String? ?? '');
    return StrengthWorkoutSummary(
      id: row['id'] as String,
      date: dayOf(DateTime.parse(row['date'] as String)),
      startTime: start,
      endTime: end,
      durationSeconds: _duration(row, start: start, end: end),
      feelingRating: (row['feeling_rating'] as num?)?.toInt() ?? 0,
      routineId: row['routine_id'] as String?,
      routineDayId: row['routine_day_id'] as String?,
      routineDayName: row['routine_day_name'] as String?,
      routineName: row['routine_name'] as String?,
      volumeKg: categories.map((r) => (r['volume'] as num).toDouble()).sum,
      workingSets: categories.map((r) => r['sets'] as int).sum,
      exerciseCount: categories.map((r) => r['exercises'] as int).sum,
      categoryIds: [
        for (final category in categories)
          if (category['category_id'] case final String id when id.isNotEmpty)
            id,
      ],
    );
  }

  static int _duration(
    Map<String, Object?> row, {
    DateTime? start,
    DateTime? end,
  }) {
    final seconds = (row['duration_seconds'] as num?)?.toInt() ?? 0;
    if (seconds > 0) return seconds;
    start ??= DateTime.tryParse(row['start_time'] as String? ?? '');
    end ??= DateTime.tryParse(row['end_time'] as String? ?? '');
    if (start == null || end == null) return 0;
    return end.difference(start).inSeconds.clamp(0, 86400);
  }

  /// Minimal history for weekly overviews and streaks, oldest first.
  Future<List<StrengthWorkoutStamp>> loadWorkoutStamps({DateTime? from}) async {
    final rows = await (await db).rawQuery(
      '''
      SELECT w.date, w.start_time, w.end_time, w.duration_seconds
      FROM workouts w
      WHERE ${WorkoutSql.finished}
        ${from == null ? '' : 'AND w.date >= ?'}
        AND ${WorkoutSql.hasStrengthSet}
      ORDER BY w.date ASC
      ''',
      [if (from != null) dateKey(from)],
    );
    return [
      for (final row in rows)
        StrengthWorkoutStamp(
          date: dayOf(DateTime.parse(row['date'] as String)),
          durationSeconds: _duration(row),
        ),
    ];
  }

  /// Muscle groups with their working sets and volume in the date range,
  /// most trained first.
  Future<List<StrengthMuscleLoad>> loadMuscleLoad({
    DateTime? from,
    DateTime? to,
  }) async {
    final database = await db;
    final rows = await database.rawQuery(
      '''
      SELECT e.category_id AS category_id, c.name AS name,
        c.locale_key AS locale_key, c.color AS color,
        COUNT(s.id) AS sets,
        SUM(COALESCE(s.weight, 0) * COALESCE(s.reps, 0)) AS volume
      FROM sets s
      JOIN exercise_entries ee ON ee.id = s.exercise_entry_id
      JOIN workouts w ON w.id = ee.workout_id
      JOIN exercises e ON e.id = ee.exercise_id
      LEFT JOIN exercise_categories c ON c.id = e.category_id
      WHERE ${WorkoutSql.countedSet} AND ${WorkoutSql.anaerobic}
        ${from == null ? '' : 'AND w.date >= ?'}
        ${to == null ? '' : 'AND w.date <= ?'}
      GROUP BY e.category_id
      ORDER BY sets DESC, volume DESC
      ''',
      [if (from != null) dateKey(from), if (to != null) dateKey(to)],
    );
    return [
      for (final row in rows)
        if ((row['category_id'] as String?)?.isNotEmpty == true)
          StrengthMuscleLoad(
            category: StrengthCategoryInfo(
              id: row['category_id'] as String,
              name: row['name'] as String? ?? row['category_id'] as String,
              localeKey: row['locale_key'] as String?,
              color: (row['color'] as num?)?.toInt() ?? 0xFF757575,
            ),
            sets: (row['sets'] as num?)?.toInt() ?? 0,
            volumeKg: (row['volume'] as num?)?.toDouble() ?? 0,
          ),
    ];
  }

  /// Every category by id (for colouring workouts by their dominant group).
  Future<Map<String, StrengthCategoryInfo>> loadCategories() async {
    final database = await db;
    final rows = await database.query('exercise_categories');
    return {
      for (final row in rows)
        row['id'] as String: StrengthCategoryInfo(
          id: row['id'] as String,
          name: row['name'] as String? ?? row['id'] as String,
          localeKey: row['locale_key'] as String?,
          color: (row['color'] as num?)?.toInt() ?? 0xFF757575,
        ),
    };
  }

  /// Planned workouts dated after [after] (exclusive) that were not started.
  Future<List<StrengthUpcomingWorkout>> loadUpcoming({
    required DateTime after,
    int limit = 5,
  }) async {
    final database = await db;
    final rows = await database.rawQuery(
      '''
      SELECT w.id AS id, w.date AS date,
        rd.name AS routine_day_name, r.name AS routine_name,
        (SELECT COUNT(*) FROM exercise_entries ee
          WHERE ee.workout_id = w.id) AS exercises
      FROM workouts w
      LEFT JOIN routine_days rd ON rd.id = w.routine_day_id
      LEFT JOIN routines r ON r.id = COALESCE(w.routine_id, rd.routine_id)
      WHERE w.date > ? AND w.end_time IS NULL
      ORDER BY w.date ASC, w.created_at ASC
      LIMIT ?
      ''',
      [dateKey(after), limit],
    );
    return [
      for (final row in rows)
        StrengthUpcomingWorkout(
          id: row['id'] as String,
          date: DateTime.parse(row['date'] as String),
          routineDayName: row['routine_day_name'] as String?,
          routineName: row['routine_name'] as String?,
          exerciseCount: (row['exercises'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  Future<int> routineCount() async {
    final database = await db;
    return Sqflite.firstIntValue(
          await database.rawQuery('SELECT COUNT(*) FROM routines'),
        ) ??
        0;
  }

  /// The routine of the latest workout that came from one (finished or not,
  /// today or before), for the "what's next" fallback.
  Future<StrengthLastRoutineUse?> lastRoutineUse({DateTime? upTo}) async {
    final database = await db;
    final rows = await database.rawQuery(
      '''
      SELECT w.routine_id AS routine_id,
        w.routine_day_id AS routine_day_id,
        w.date AS date
      FROM workouts w
      JOIN routines r ON r.id = w.routine_id
      WHERE w.routine_id IS NOT NULL AND w.end_time IS NOT NULL
        ${upTo == null ? '' : 'AND w.date <= ?'}
      ORDER BY w.date DESC, w.start_time DESC
      LIMIT 1
      ''',
      [if (upTo != null) dateKey(upTo)],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return StrengthLastRoutineUse(
      routineId: row['routine_id'] as String,
      routineDayId: row['routine_day_id'] as String?,
      date: DateTime.parse(row['date'] as String),
    );
  }

  /// Finished workouts trained from [routineId].
  Future<int> routineSessionCount(String routineId) async {
    final database = await db;
    return Sqflite.firstIntValue(
          await database.rawQuery(
            'SELECT COUNT(*) FROM workouts '
            'WHERE routine_id = ? AND end_time IS NOT NULL',
            [routineId],
          ),
        ) ??
        0;
  }

  /// The most recently created routine with at least one day, used when the
  /// user never trained from a routine yet.
  Future<String?> firstRoutineWithDays() async {
    final database = await db;
    final rows = await database.rawQuery('''
      SELECT r.id AS id FROM routines r
      WHERE EXISTS (SELECT 1 FROM routine_days d WHERE d.routine_id = r.id)
      ORDER BY r.created_at DESC
      LIMIT 1
    ''');
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  /// Days of a routine in their configured order.
  Future<List<StrengthRoutineDayRef>> routineDays(String routineId) async {
    final database = await db;
    final rows = await database.rawQuery(
      '''
      SELECT d.id AS id, d.name AS name, d.order_index AS order_index,
        r.name AS routine_name
      FROM routine_days d
      JOIN routines r ON r.id = d.routine_id
      WHERE d.routine_id = ?
      ORDER BY d.order_index ASC, d.id ASC
      ''',
      [routineId],
    );
    return [
      for (final row in rows)
        StrengthRoutineDayRef(
          routineId: routineId,
          routineName: row['routine_name'] as String? ?? '',
          dayId: row['id'] as String,
          dayName: row['name'] as String? ?? '',
          orderIndex: (row['order_index'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  /// Prefer time actually spent on this routine day. A median resists
  /// unusually short sessions and forgotten timers. With little history,
  /// use the template's execution and rest times instead.
  Future<int?> _typicalDuration(Database database, String dayId) async {
    final rows = await database.rawQuery(
      '''
      SELECT w.duration_seconds
      FROM workouts w
      WHERE w.routine_day_id = ? AND w.end_time IS NOT NULL
        AND w.duration_seconds > 0 AND ${WorkoutSql.hasStrengthSet}
      ORDER BY $_mostRecent LIMIT 5
    ''',
      [dayId],
    );
    if (rows.length < 3) return null;
    final times = rows.map((r) => r['duration_seconds'] as int).toList()
      ..sort();
    final mid = times.length ~/ 2;
    return (times[mid] + times[(times.length - 1) ~/ 2]) ~/ 2;
  }

  Future<StrengthRoutineDayInfo?> loadRoutineDayInfo(
    String routineDayId,
  ) async {
    final database = await db;
    final dayRows = await database.rawQuery(
      '''
      SELECT d.id AS id, d.name AS name, d.routine_id AS routine_id,
        r.name AS routine_name
      FROM routine_days d
      JOIN routines r ON r.id = d.routine_id
      WHERE d.id = ?
      ''',
      [routineDayId],
    );
    if (dayRows.isEmpty) return null;
    final day = dayRows.first;

    final exerciseRows = await database.rawQuery(
      '''
      SELECT re.id AS id, re.rest_time_seconds AS rest,
        e.category_id AS category_id, c.name AS category_name,
        c.locale_key AS category_locale_key, c.color AS category_color
      FROM routine_exercises re
      JOIN exercises e ON e.id = re.exercise_id
      LEFT JOIN exercise_categories c ON c.id = e.category_id
      WHERE re.routine_day_id = ?
      ORDER BY re.order_index ASC
      ''',
      [routineDayId],
    );

    final typical = exerciseRows.isEmpty
        ? null
        : await _typicalDuration(database, routineDayId);
    final setsByExercise = <String, List<WorkoutEstimateSet>>{};
    if (typical == null && exerciseRows.isNotEmpty) {
      final ids = [for (final row in exerciseRows) row['id'] as String];
      final setRows = await database.rawQuery('''
        SELECT routine_exercise_id, reps, time_seconds
        FROM predefined_sets
        WHERE routine_exercise_id IN (${List.filled(ids.length, '?').join(', ')})
        ORDER BY order_index ASC
        ''', ids);
      for (final row in setRows) {
        (setsByExercise[row['routine_exercise_id'] as String] ??= []).add(
          WorkoutEstimateSet(
            reps: (row['reps'] as num?)?.toInt(),
            timeSeconds: (row['time_seconds'] as num?)?.toInt(),
          ),
        );
      }
    }

    final categoryCounts = <String, int>{};
    final categories = <String, StrengthCategoryInfo>{};
    for (final row in exerciseRows) {
      final id = row['category_id'] as String?;
      if (id == null || id.isEmpty) continue;
      categoryCounts[id] = (categoryCounts[id] ?? 0) + 1;
      categories[id] ??= StrengthCategoryInfo(
        id: id,
        name: row['category_name'] as String? ?? id,
        localeKey: row['category_locale_key'] as String?,
        color: (row['category_color'] as num?)?.toInt() ?? 0xFF757575,
      );
    }
    final orderedIds = categoryCounts.keys.toList()
      ..sort((a, b) => categoryCounts[b]!.compareTo(categoryCounts[a]!));

    return StrengthRoutineDayInfo(
      routineId: day['routine_id'] as String,
      routineName: day['routine_name'] as String? ?? '',
      routineDayId: routineDayId,
      dayName: day['name'] as String? ?? '',
      exerciseCount: exerciseRows.length,
      categories: [for (final id in orderedIds) categories[id]!],
      estimatedSeconds:
          typical ??
          WorkoutEstimateCalculator.estimateDurationSeconds([
            for (final row in exerciseRows)
              WorkoutEstimateExercise(
                restTimeSeconds: (row['rest'] as num?)?.toInt(),
                sets: setsByExercise[row['id'] as String] ?? const [],
              ),
          ]),
    );
  }
}
