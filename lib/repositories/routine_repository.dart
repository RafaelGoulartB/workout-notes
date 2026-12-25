import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/repositories/phase_target_training.dart';
import 'package:workout_notes/utils/strength_routine_summary.dart';

double _normalizeRoutineDecimal(double value, int decimals) =>
    double.tryParse(value.toStringAsFixed(decimals)) ?? 0;

/// Repository for routines, routine days, routine exercises, and predefined sets.
class RoutineRepository extends BaseRepository {
  Future<String> createRoutine(String name, {String? notes}) async {
    final db = await this.db;
    final id = const Uuid().v4();
    await db.insert('routines', {
      'id': id,
      'name': name,
      'notes': notes,
      'created_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> getRoutines() async {
    final db = await this.db;
    return db.query('routines', orderBy: 'created_at DESC');
  }

  /// Day names per routine id, ordered. One query for every routine, so the
  /// periodization picker can show the weekly sequence a routine produces
  /// without N round trips.
  Future<Map<String, List<String>>> getRoutineDayNames() async {
    final db = await this.db;
    final rows = await db.query(
      'routine_days',
      columns: ['routine_id', 'name'],
      orderBy: 'routine_id ASC, order_index ASC',
    );
    final result = <String, List<String>>{};
    for (final row in rows) {
      final routineId = row['routine_id'] as String?;
      if (routineId == null) continue;
      (result[routineId] ??= []).add(row['name'] as String? ?? '');
    }
    return result;
  }

  /// Every routine (or just [routineId]) with days, exercise counts, weekly
  /// sets per muscle, estimated durations and last-trained dates, loaded with
  /// four queries in total regardless of how many routines exist.
  Future<List<RoutineSummary>> getRoutineSummaries({String? routineId}) async {
    final db = await this.db;
    final routineWhere = routineId == null ? '' : ' WHERE id = ?';
    final routineArgs = routineId == null ? const [] : [routineId];
    final routines = await db.rawQuery(
      'SELECT * FROM routines$routineWhere ORDER BY created_at DESC',
      routineArgs,
    );
    if (routines.isEmpty) return const [];

    final dayWhere = routineId == null ? '' : ' WHERE routine_id = ?';
    final days = await db.rawQuery(
      'SELECT * FROM routine_days$dayWhere ORDER BY routine_id, order_index',
      routineArgs,
    );
    final setRows = await db.rawQuery('''
      SELECT rd.routine_id AS routine_id, rd.id AS day_id,
        re.id AS routine_exercise_id, re.rest_time_seconds AS rest_time_seconds,
        e.category_id AS category_id, ec.name AS category_name,
        ec.color AS category_color, ec.energy_system AS category_energy,
        e.type AS exercise_type,
        ps.id AS set_id, ps.weight AS weight, ps.reps AS reps,
        ps.time_seconds AS time_seconds, ps.is_warmup AS is_warmup
      FROM routine_days rd
      JOIN routine_exercises re ON re.routine_day_id = rd.id
      JOIN exercises e ON e.id = re.exercise_id
      LEFT JOIN exercise_categories ec ON ec.id = e.category_id
      LEFT JOIN predefined_sets ps ON ps.routine_exercise_id = re.id
      ${routineId == null ? '' : 'WHERE rd.routine_id = ?'}
      ORDER BY rd.routine_id, rd.order_index, re.order_index, ps.order_index
      ''', routineArgs);

    // Older workouts may only carry the (inferred) routine day, so resolve
    // the routine through routine_days when routine_id is missing.
    const routineExpr = 'COALESCE(w.routine_id, rd.routine_id)';
    final lastRows = await db.rawQuery('''
      SELECT $routineExpr AS routine_id,
        w.routine_day_id AS routine_day_id,
        MAX(w.date) AS last_date
      FROM workouts w
      LEFT JOIN routine_days rd ON rd.id = w.routine_day_id
      WHERE w.end_time IS NOT NULL AND $routineExpr IS NOT NULL
        ${routineId == null ? '' : 'AND $routineExpr = ?'}
      GROUP BY 1, 2
      ''', routineArgs);

    return StrengthRoutineSummaryBuilder.build(
      routines: routines,
      days: days,
      setRows: setRows,
      lastTrainedRows: lastRows,
    );
  }

  Future<RoutineSummary?> getRoutineSummary(String id) async {
    final all = await getRoutineSummaries(routineId: id);
    return all.isEmpty ? null : all.first;
  }

  /// Copies a routine with its days, exercises and preset sets. Returns the
  /// new routine id, or null when [id] does not exist.
  Future<String?> duplicateRoutine(String id, String newName) async {
    final db = await this.db;
    const uuid = Uuid();
    return db.transaction((txn) async {
      final source = await txn.query(
        'routines',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (source.isEmpty) return null;
      final newId = uuid.v4();
      await txn.insert('routines', {
        'id': newId,
        'name': newName,
        'notes': source.first['notes'],
        'created_at': DateTime.now().toIso8601String(),
      });
      final days = await txn.query(
        'routine_days',
        where: 'routine_id = ?',
        whereArgs: [id],
        orderBy: 'order_index ASC',
      );
      for (final day in days) {
        await _copyDay(txn, day, routineId: newId);
      }
      return newId;
    });
  }

  /// Appends an independent copy, or returns null if the source day no
  /// longer belongs to this routine.
  Future<String?> duplicateRoutineDay(
    String routineId,
    String dayId,
    String newName,
  ) async {
    final name = newName.trim();
    if (name.isEmpty) throw ArgumentError.value(newName, 'newName');
    final db = await this.db;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'routine_days',
        where: 'routine_id = ? AND id = ?',
        whereArgs: [routineId, dayId],
      );
      if (rows.isEmpty) return null;
      return _copyDay(
        txn,
        rows.single,
        routineId: routineId,
        name: name,
        orderIndex: await _nextDayIndex(txn, routineId),
      );
    });
  }

  Future<String> _copyDay(
    Transaction txn,
    Map<String, Object?> day, {
    required String routineId,
    String? name,
    int? orderIndex,
  }) async {
    const uuid = Uuid();
    final newDayId = uuid.v4();
    await txn.insert('routine_days', {
      ...day,
      'id': newDayId,
      'routine_id': routineId,
      'name': ?name,
      'order_index': ?orderIndex,
    });
    final exercises = await txn.query(
      'routine_exercises',
      where: 'routine_day_id = ?',
      whereArgs: [day['id']],
      orderBy: 'order_index ASC',
    );
    for (final exercise in exercises) {
      final newExerciseId = uuid.v4();
      await txn.insert('routine_exercises', {
        ...exercise,
        'id': newExerciseId,
        'routine_day_id': newDayId,
      });
      final sets = await txn.query(
        'predefined_sets',
        where: 'routine_exercise_id = ?',
        whereArgs: [exercise['id']],
        orderBy: 'order_index ASC',
      );
      for (final set in sets) {
        await txn.insert('predefined_sets', {
          ...set,
          'id': uuid.v4(),
          'routine_exercise_id': newExerciseId,
        });
      }
    }
    return newDayId;
  }

  Future<Map<String, dynamic>?> getRoutine(String id) async {
    final db = await this.db;
    final result = await db.query('routines', where: 'id = ?', whereArgs: [id]);
    return result.isEmpty ? null : result.first;
  }

  Future<void> updateRoutine(String id, {String? name, String? notes}) async {
    final db = await this.db;
    final updates = <String, dynamic>{};
    if (name != null) updates['name'] = name;
    if (notes != null) updates['notes'] = notes;
    if (updates.isNotEmpty) {
      await db.update('routines', updates, where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<void> deleteRoutine(String id) async {
    final db = await this.db;
    await db.transaction((txn) async {
      // Weekly targets store the routine id in JSON, so clear references
      // before the routine's FK-backed rows are cascaded.
      await PhaseTargetTraining.removeRoutine(txn, id);
      await txn.delete('routines', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<Map<String, dynamic>>> getRoutineDays(String routineId) async {
    final db = await this.db;
    return db.query(
      'routine_days',
      where: 'routine_id = ?',
      whereArgs: [routineId],
      orderBy: 'order_index ASC',
    );
  }

  // Deleting a day can leave gaps, so COUNT(*) may already be taken.
  Future<int> _nextDayIndex(Transaction txn, String routineId) async {
    final rows = await txn.rawQuery(
      'SELECT MAX(order_index) FROM routine_days WHERE routine_id = ?',
      [routineId],
    );
    return (Sqflite.firstIntValue(rows) ?? -1) + 1;
  }

  Future<String> addRoutineDay(String routineId, String name) async {
    final db = await this.db;
    return db.transaction((txn) async {
      final id = const Uuid().v4();
      await txn.insert('routine_days', {
        'id': id,
        'routine_id': routineId,
        'name': name,
        'order_index': await _nextDayIndex(txn, routineId),
      });
      return id;
    });
  }

  /// Accept only a complete permutation of this routine's current days.
  /// Keep the original IDs so existing workouts still point to the same day.
  Future<void> reorderRoutineDays(
    String routineId,
    List<String> orderedIds,
  ) async {
    final ids = List<String>.of(orderedIds);
    final db = await this.db;
    await db.transaction((txn) async {
      final days = await txn.query(
        'routine_days',
        columns: ['id'],
        where: 'routine_id = ?',
        whereArgs: [routineId],
      );
      final remaining = days.map((day) => day['id']).toSet();
      if (days.length != ids.length || !ids.every(remaining.remove)) {
        throw StateError('Routine days changed or invalid day order');
      }
      final batch = txn.batch();
      for (final (index, id) in ids.indexed) {
        batch.update(
          'routine_days',
          {'order_index': index},
          where: 'routine_id = ? AND id = ?',
          whereArgs: [routineId, id],
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> deleteRoutineDay(String id) async {
    final db = await this.db;
    await db.delete('routine_days', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateRoutineDay(
    String id, {
    String? name,
    String? notes,
  }) async {
    final db = await this.db;
    final updates = <String, dynamic>{};
    if (name != null) updates['name'] = name;
    if (notes != null) updates['notes'] = notes;
    if (updates.isNotEmpty) {
      await db.update(
        'routine_days',
        updates,
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }

  Future<List<Map<String, dynamic>>> getRoutineExercises(
    String routineDayId,
  ) async {
    final db = await this.db;
    return db.rawQuery(
      '''
      SELECT re.*, e.name as exercise_name, e.locale_key as exercise_locale_key, e.category_id,
      ec.name as category_name, ec.color as category_color,
      ec.energy_system as category_energy, e.type as exercise_type,
      e.weight_increment
      FROM routine_exercises re
      JOIN exercises e ON re.exercise_id = e.id
      LEFT JOIN exercise_categories ec ON e.category_id = ec.id
      WHERE re.routine_day_id = ?
      ORDER BY re.order_index ASC
    ''',
      [routineDayId],
    );
  }

  Future<String> addRoutineExercise(
    String routineDayId,
    String exerciseId, {
    int? restTimeSeconds,
  }) async {
    final db = await this.db;
    final id = const Uuid().v4();
    final count =
        Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM routine_exercises WHERE routine_day_id = ?',
            [routineDayId],
          ),
        ) ??
        0;
    await db.insert('routine_exercises', {
      'id': id,
      'routine_day_id': routineDayId,
      'exercise_id': exerciseId,
      'order_index': count,
      'rest_time_seconds': restTimeSeconds,
    });
    return id;
  }

  Future<void> removeRoutineExercise(String id) async {
    final db = await this.db;
    await db.delete('routine_exercises', where: 'id = ?', whereArgs: [id]);
  }

  /// Persists a new ordering of routine exercises for a routine day.
  /// The list [orderedIds] must contain the IDs of every routine_exercise
  /// currently belonging to [routineDayId] in the desired order.
  /// Performed in a single batch transaction.
  Future<void> reorderRoutineExercises(
    String routineDayId,
    List<String> orderedIds,
  ) async {
    final db = await this.db;
    final batch = db.batch();
    for (int i = 0; i < orderedIds.length; i++) {
      batch.update(
        'routine_exercises',
        {'order_index': i},
        where: 'id = ? AND routine_day_id = ?',
        whereArgs: [orderedIds[i], routineDayId],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> updateRoutineExerciseRestTime(
    String routineExerciseId,
    int restTimeSeconds,
  ) async {
    final db = await this.db;
    await db.update(
      'routine_exercises',
      {'rest_time_seconds': restTimeSeconds},
      where: 'id = ?',
      whereArgs: [routineExerciseId],
    );
  }

  /// Preset sets of every exercise of a day in one query, keyed by routine
  /// exercise id (replaces one `getPredefinedSets` call per exercise).
  Future<Map<String, List<Map<String, dynamic>>>> getPredefinedSetsForDay(
    String routineDayId,
  ) async {
    final db = await this.db;
    final rows = await db.rawQuery(
      '''
      SELECT ps.* FROM predefined_sets ps
      JOIN routine_exercises re ON re.id = ps.routine_exercise_id
      WHERE re.routine_day_id = ?
      ORDER BY ps.routine_exercise_id, ps.order_index ASC
      ''',
      [routineDayId],
    );
    final result = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      (result[row['routine_exercise_id'] as String] ??= []).add(row);
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> getPredefinedSets(
    String routineExerciseId,
  ) async {
    final db = await this.db;
    return db.query(
      'predefined_sets',
      where: 'routine_exercise_id = ?',
      whereArgs: [routineExerciseId],
      orderBy: 'order_index ASC',
    );
  }

  Future<String> addPredefinedSet(
    String routineExerciseId, {
    double? weight,
    int? reps,
    double? distance,
    int? timeSeconds,
    bool isWarmup = false,
  }) async {
    final db = await this.db;
    final id = const Uuid().v4();
    final count =
        Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM predefined_sets WHERE routine_exercise_id = ?',
            [routineExerciseId],
          ),
        ) ??
        0;
    await db.insert('predefined_sets', {
      'id': id,
      'routine_exercise_id': routineExerciseId,
      'weight': weight,
      'reps': reps,
      'distance': distance,
      'time_seconds': timeSeconds,
      'is_warmup': isWarmup ? 1 : 0,
      'order_index': count,
    });
    return id;
  }

  Future<void> updatePredefinedSet(
    String id, {
    double? weight,
    int? reps,
    double? distance,
    int? timeSeconds,
    bool? isWarmup,
  }) async {
    final db = await this.db;
    final updates = <String, dynamic>{};
    if (weight != null) {
      updates['weight'] = _normalizeRoutineDecimal(weight, 2);
    }
    if (reps != null) updates['reps'] = reps;
    if (distance != null) {
      updates['distance'] = _normalizeRoutineDecimal(distance, 2);
    }
    if (timeSeconds != null) updates['time_seconds'] = timeSeconds;
    if (isWarmup != null) updates['is_warmup'] = isWarmup ? 1 : 0;
    if (updates.isNotEmpty) {
      await db.update(
        'predefined_sets',
        updates,
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }

  Future<void> deletePredefinedSet(String id) async {
    final db = await this.db;
    await db.delete('predefined_sets', where: 'id = ?', whereArgs: [id]);
  }
}
