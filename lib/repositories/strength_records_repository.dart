import 'package:collection/collection.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/repositories/workout_sql.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Estimated one-rep max (Epley). Sets above [maxReps] reps are too far from
/// a single to predict it reliably and return null.
double? strengthE1rm(double weight, int reps, {int maxReps = 12}) {
  if (weight <= 0 || reps <= 0 || reps > maxReps) return null;
  if (reps == 1) return weight;
  return weight * (1 + reps / 30);
}

/// One completed working set of a finished workout, the unit every strength
/// statistic is built from.
class StrengthSetSample {
  final String workoutId;
  final DateTime date;
  final String exerciseId;
  final String exerciseName;
  final String? exerciseLocaleKey;
  final String categoryId;
  final double weight;
  final int reps;

  const StrengthSetSample({
    required this.workoutId,
    required this.date,
    required this.exerciseId,
    required this.exerciseName,
    required this.exerciseLocaleKey,
    required this.categoryId,
    required this.weight,
    required this.reps,
  });

  factory StrengthSetSample._fromRow(
    Map<String, Object?> row, {
    bool useWorkoutDate = false,
  }) => StrengthSetSample(
    workoutId: row['workout_id'] as String,
    // A workout moved in the calendar may retain its original start.
    date: useWorkoutDate
        ? DateTime.parse(row['date'] as String)
        : DateTime.tryParse(row['start_time'] as String? ?? '') ??
              DateTime.parse(row['date'] as String),
    exerciseId: row['exercise_id'] as String,
    exerciseName: row['exercise_name'] as String? ?? '',
    exerciseLocaleKey: row['locale_key'] as String?,
    categoryId: row['category_id'] as String? ?? '',
    weight: (row['weight'] as num?)?.toDouble() ?? 0,
    reps: (row['reps'] as num?)?.toInt() ?? 0,
  );

  double? get e1rm => strengthE1rm(weight, reps);

  double get volume => weight * reps;

  /// Row shaped like an `exercises` query, for `ExerciseLocaleHelper`.
  Map<String, dynamic> get exerciseRow => {
    'name': exerciseName,
    'locale_key': exerciseLocaleKey,
    'category_id': categoryId,
  };
}

/// One exercise in one workout. Keep the calendar date for charts even if
/// the original start time used for records belongs to a different day.
class ExerciseSession {
  final DateTime date;
  final List<StrengthSetSample> sets;

  ExerciseSession._(this.date, this.sets);

  String get workoutId => sets.first.workoutId;
  late final maxWeight = sets.map((s) => s.weight).max;
  late final volume = sets.map((s) => s.volume).sum;
  late final totalReps = sets.map((s) => s.reps).sum;
  late final e1rm = sets.map((s) => s.e1rm).nonNulls.maxOrNull;

  // Prefer the highest estimate, then heaviest load, then most reps.
  late final bestSet = maxBy(
    sets,
    (s) => s.e1rm ?? (s.weight > 0 ? s.weight / 1000 : s.reps / 1000000),
  )!;
}

typedef ExerciseHistory = ({
  List<ExerciseSession> sessions,
  StrengthRecord? record,
  Set<String> recordWorkoutIds,
});

/// A finished workout that had strength work.
class StrengthWorkoutInfo {
  final String id;
  final DateTime date;
  final int? durationSeconds;
  final int? feeling;

  /// Whether [date] carries a real start time (older workouts only have a day).
  final bool hasTime;

  const StrengthWorkoutInfo({
    required this.id,
    required this.date,
    required this.durationSeconds,
    required this.feeling,
    this.hasTime = true,
  });

  factory StrengthWorkoutInfo.fromRow(Map<String, Object?> row) {
    final start = DateTime.tryParse(row['start_time'] as String? ?? '');
    return StrengthWorkoutInfo(
      id: row['id'] as String,
      date: start ?? DateTime.parse(row['date'] as String),
      durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
      feeling: (row['feeling_rating'] as num?)?.toInt(),
      hasTime: start != null,
    );
  }
}

/// Best marks of one exercise.
class StrengthRecord {
  final String exerciseId;
  final String exerciseName;
  final String? exerciseLocaleKey;
  final String categoryId;

  /// Best estimated 1RM and the set that produced it.
  final double? bestE1rm;
  final double? bestE1rmWeight;
  final int? bestE1rmReps;
  final DateTime? bestE1rmDate;
  final String? bestE1rmWorkoutId;

  /// Heaviest weight lifted (any reps) and when.
  final double maxWeight;
  final int maxWeightReps;
  final DateTime maxWeightDate;
  final String maxWeightWorkoutId;

  /// Biggest single-session volume (kg) for this exercise.
  final double bestSessionVolume;
  final DateTime bestSessionVolumeDate;

  final int sessionCount;
  final DateTime lastDate;

  const StrengthRecord({
    required this.exerciseId,
    required this.exerciseName,
    required this.exerciseLocaleKey,
    required this.categoryId,
    required this.bestE1rm,
    required this.bestE1rmWeight,
    required this.bestE1rmReps,
    required this.bestE1rmDate,
    required this.bestE1rmWorkoutId,
    required this.maxWeight,
    required this.maxWeightReps,
    required this.maxWeightDate,
    required this.maxWeightWorkoutId,
    required this.bestSessionVolume,
    required this.bestSessionVolumeDate,
    required this.sessionCount,
    required this.lastDate,
  });

  Map<String, dynamic> get exerciseRow => {
    'name': exerciseName,
    'locale_key': exerciseLocaleKey,
    'category_id': categoryId,
  };
}

enum StrengthRecordKind { e1rm, weight }

/// A moment an exercise beat its own previous best.
class StrengthRecordEvent {
  final String exerciseId;
  final String exerciseName;
  final String? exerciseLocaleKey;
  final String categoryId;
  final StrengthRecordKind kind;
  final DateTime date;
  final String workoutId;
  final double weight;
  final int reps;

  /// New best (kg of e1RM or of load) and the one it beat (null = first).
  final double value;
  final double? previous;

  const StrengthRecordEvent({
    required this.exerciseId,
    required this.exerciseName,
    required this.exerciseLocaleKey,
    required this.categoryId,
    required this.kind,
    required this.date,
    required this.workoutId,
    required this.weight,
    required this.reps,
    required this.value,
    required this.previous,
  });

  double? get improvement => previous == null ? null : value - previous!;

  Map<String, dynamic> get exerciseRow => {
    'name': exerciseName,
    'locale_key': exerciseLocaleKey,
    'category_id': categoryId,
  };
}

/// Strength records computed from completed, non-warm-up, weighted sets of
/// finished workouts only (planned or abandoned sessions never count).
class StrengthRecordsRepository extends BaseRepository {
  static const _setColumns = '''
      w.id AS workout_id, w.date, w.start_time,
      e.id AS exercise_id, e.name AS exercise_name,
      e.locale_key, e.category_id, s.weight, s.reps
  ''';
  static const _workingSets =
      '''
      FROM sets s
      JOIN exercise_entries ee ON ee.id = s.exercise_entry_id
      JOIN workouts w ON w.id = ee.workout_id
      JOIN exercises e ON e.id = ee.exercise_id
      LEFT JOIN exercise_categories c ON c.id = e.category_id
      WHERE ${WorkoutSql.countedSet}
  ''';
  static const _setOrder =
      'ORDER BY w.date, w.start_time, w.id, ee.order_index, s.order_index';
  static const _weighted = 's.weight > 0 AND s.reps > 0';

  /// All qualifying sets, oldest first. [from]/[to] bound the workout date
  /// inclusively. Records exclude unweighted sets. Frequency counts can
  /// include bodyweight and timed sets with [includeUnweighted].
  Future<List<StrengthSetSample>> loadSets({
    DateTime? from,
    DateTime? to,
    Iterable<String>? exerciseIds,
    bool includeUnweighted = false,
    bool useWorkoutDate = false,
  }) async {
    final ids = exerciseIds?.toSet();
    if (ids != null && ids.isEmpty) return const [];
    final rows = await (await db).rawQuery(
      '''
      SELECT $_setColumns $_workingSets
        AND ${WorkoutSql.anaerobic}
        AND ${includeUnweighted ? '(s.reps > 0 OR s.time_seconds > 0)' : _weighted}
        ${from == null ? '' : 'AND w.date >= ?'}
        ${to == null ? '' : 'AND w.date <= ?'}
        ${ids == null ? '' : 'AND e.id IN (${List.filled(ids.length, '?').join(',')})'}
      $_setOrder
      ''',
      [if (from != null) dateKey(from), if (to != null) dateKey(to), ...?ids],
    );
    return [
      for (final row in rows)
        StrengthSetSample._fromRow(row, useWorkoutDate: useWorkoutDate),
    ];
  }

  /// History includes all completed working sets. Only weighted strength
  /// sets can earn records. Both views use the same database snapshot.
  Future<ExerciseHistory> loadExerciseHistory(String exerciseId) async {
    final rows = await (await db).rawQuery(
      '''
      SELECT $_setColumns, (${WorkoutSql.anaerobic} AND $_weighted) AS eligible
      $_workingSets AND e.id = ? $_setOrder
      ''',
      [exerciseId],
    );
    final sessions = <String, ExerciseSession>{};
    final weighted = <StrengthSetSample>[];
    for (final row in rows) {
      final set = StrengthSetSample._fromRow(row);
      final session = sessions.putIfAbsent(
        set.workoutId,
        () => ExerciseSession._(DateTime.parse(row['date'] as String), []),
      );
      session.sets.add(set);
      if (row['eligible'] == 1) {
        weighted.add(set);
      }
    }
    return (
      sessions: sessions.values.toList(),
      record: StrengthRecordsCalculator.records(weighted).firstOrNull,
      recordWorkoutIds: {
        for (final event in StrengthRecordsCalculator.events(weighted))
          event.workoutId,
      },
    );
  }

  /// Finished workouts with at least one strength working set, oldest first.
  Future<List<StrengthWorkoutInfo>> loadWorkouts({
    DateTime? from,
    DateTime? to,
  }) async {
    final database = await db;
    final rows = await database.rawQuery(
      '''
      SELECT w.id AS id, w.date AS date, w.start_time AS start_time,
        w.duration_seconds AS duration_seconds,
        w.feeling_rating AS feeling_rating
      FROM workouts w
      WHERE w.end_time IS NOT NULL
        ${from == null ? '' : 'AND w.date >= ?'}
        ${to == null ? '' : 'AND w.date <= ?'}
        AND ${WorkoutSql.hasStrengthSet}
      ORDER BY w.date ASC, w.start_time ASC
      ''',
      [if (from != null) dateKey(from), if (to != null) dateKey(to)],
    );
    return [for (final r in rows) StrengthWorkoutInfo.fromRow(r)];
  }

  /// Best marks per exercise, sorted by best e1RM (then max weight).
  Future<List<StrengthRecord>> listRecords() async {
    return StrengthRecordsCalculator.records(await loadSets());
  }

  /// Personal bests in chronological order, newest first.
  Future<List<StrengthRecordEvent>> recentRecords({
    int limit = 10,
    DateTime? since,
  }) async {
    final events = StrengthRecordsCalculator.events(await loadSets());
    final filtered = since == null
        ? events
        : events.where((e) => !e.date.isBefore(since)).toList();
    return filtered.reversed.take(limit).toList();
  }

  /// Records set in a given workout (used by workout detail badges).
  ///
  /// Records are causal per exercise (an event only depends on earlier
  /// sessions of the same exercise), so only the sets of the exercises done in
  /// this workout, dated up to it, are loaded instead of the whole history.
  Future<List<StrengthRecordEvent>> recordsInWorkout(String workoutId) async {
    final database = await db;
    final workout = await database.query(
      'workouts',
      columns: ['date'],
      where: 'id = ?',
      whereArgs: [workoutId],
      limit: 1,
    );
    if (workout.isEmpty) return const [];
    final entries = await database.query(
      'exercise_entries',
      distinct: true,
      columns: ['exercise_id'],
      where: 'workout_id = ?',
      whereArgs: [workoutId],
    );
    if (entries.isEmpty) return const [];
    final sets = await loadSets(
      to: DateTime.parse(workout.first['date'] as String),
      exerciseIds: [for (final e in entries) e['exercise_id'] as String],
    );
    return StrengthRecordsCalculator.events(
      sets,
    ).where((e) => e.workoutId == workoutId).toList();
  }
}

/// Pure calculations over [StrengthSetSample]s, unit-tested separately.
abstract final class StrengthRecordsCalculator {
  static List<StrengthRecord> records(List<StrengthSetSample> sets) {
    final byExercise = sets.groupListsBy((set) => set.exerciseId);
    final result = <StrengthRecord>[];
    byExercise.forEach((id, list) {
      StrengthSetSample? bestE1rmSet;
      var bestE1rm = 0.0;
      var heaviest = list.first;
      final volumeBySession = <String, double>{};
      final dateBySession = <String, DateTime>{};
      for (final s in list) {
        final e = s.e1rm;
        if (e != null && e > bestE1rm) {
          bestE1rm = e;
          bestE1rmSet = s;
        }
        if (s.weight > heaviest.weight ||
            (s.weight == heaviest.weight && s.reps > heaviest.reps)) {
          heaviest = s;
        }
        volumeBySession[s.workoutId] =
            (volumeBySession[s.workoutId] ?? 0) + s.volume;
        dateBySession[s.workoutId] = s.date;
      }
      var bestVolumeSession = volumeBySession.keys.first;
      volumeBySession.forEach((w, v) {
        if (v > volumeBySession[bestVolumeSession]!) bestVolumeSession = w;
      });
      final first = list.first;
      result.add(
        StrengthRecord(
          exerciseId: id,
          exerciseName: first.exerciseName,
          exerciseLocaleKey: first.exerciseLocaleKey,
          categoryId: first.categoryId,
          bestE1rm: bestE1rmSet == null ? null : bestE1rm,
          bestE1rmWeight: bestE1rmSet?.weight,
          bestE1rmReps: bestE1rmSet?.reps,
          bestE1rmDate: bestE1rmSet?.date,
          bestE1rmWorkoutId: bestE1rmSet?.workoutId,
          maxWeight: heaviest.weight,
          maxWeightReps: heaviest.reps,
          maxWeightDate: heaviest.date,
          maxWeightWorkoutId: heaviest.workoutId,
          bestSessionVolume: volumeBySession[bestVolumeSession]!,
          bestSessionVolumeDate: dateBySession[bestVolumeSession]!,
          sessionCount: volumeBySession.length,
          lastDate: list.last.date,
        ),
      );
    });
    result.sort((a, b) {
      final e = (b.bestE1rm ?? 0).compareTo(a.bestE1rm ?? 0);
      return e != 0 ? e : b.maxWeight.compareTo(a.maxWeight);
    });
    return result;
  }

  /// Every time an exercise beat its previous best e1RM or heaviest weight,
  /// oldest first. The first session of an exercise sets a baseline and is
  /// not reported, so a brand-new exercise doesn't flood the list. Only the
  /// best set of a session per kind counts.
  static List<StrengthRecordEvent> events(List<StrengthSetSample> sets) {
    final bestE1rm = <String, double>{};
    final bestWeight = <String, double>{};
    final seenExercises = <String>{};
    final events = <StrengthRecordEvent>[];

    // Group per workout and exercise so each session can set one record per kind.
    final sessions = sets.groupListsBy((s) => (s.workoutId, s.exerciseId));
    for (final list in sessions.values) {
      final first = list.first;
      final id = first.exerciseId;
      final isBaseline = seenExercises.add(id);

      StrengthSetSample? topE1rm;
      var topE1rmValue = 0.0;
      var topWeight = list.first;
      for (final s in list) {
        final e = s.e1rm;
        if (e != null && e > topE1rmValue) {
          topE1rmValue = e;
          topE1rm = s;
        }
        if (s.weight > topWeight.weight) topWeight = s;
      }

      StrengthRecordEvent event(
        StrengthRecordKind kind,
        StrengthSetSample s,
        double value,
        double? previous,
      ) => StrengthRecordEvent(
        exerciseId: id,
        exerciseName: s.exerciseName,
        exerciseLocaleKey: s.exerciseLocaleKey,
        categoryId: s.categoryId,
        kind: kind,
        date: s.date,
        workoutId: s.workoutId,
        weight: s.weight,
        reps: s.reps,
        value: value,
        previous: previous,
      );

      final prevE1rm = bestE1rm[id];
      if (topE1rm != null &&
          (prevE1rm == null || topE1rmValue > prevE1rm + 0.01)) {
        if (!isBaseline) {
          events.add(
            event(StrengthRecordKind.e1rm, topE1rm, topE1rmValue, prevE1rm),
          );
        }
        bestE1rm[id] = topE1rmValue;
      }
      final prevWeight = bestWeight[id];
      if (prevWeight == null || topWeight.weight > prevWeight + 0.01) {
        if (!isBaseline) {
          events.add(
            event(
              StrengthRecordKind.weight,
              topWeight,
              topWeight.weight,
              prevWeight,
            ),
          );
        }
        bestWeight[id] = topWeight.weight;
      }
    }
    return events;
  }
}
