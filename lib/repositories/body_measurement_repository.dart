import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/repositories/workout_sql.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Repository for body measurements CRUD and analytics operations.
class BodyMeasurementRepository extends BaseRepository {
  // Quick-entry rows can share a timestamp. Prefer the last inserted row.
  static const _newestFirst = 'date DESC, created_at DESC, rowid DESC';

  Future<void> addBodyMeasurement(
    String type,
    double value,
    String unit, {
    double? secondaryValue,
    DateTime? date,
    String? comment,
    String? timeOfDay,
    bool isFasted = false,
    List<String>? photosPaths,
    String? side,
  }) => addBodyMeasurementsBatch([
    {
      'type': type,
      'value': value,
      'secondary_value': secondaryValue,
      'unit': unit,
      'date': date == null ? null : dateKey(date),
      'comment': comment,
      'time_of_day': timeOfDay,
      'is_fasted': isFasted,
      if (photosPaths != null && photosPaths.isNotEmpty)
        'photos_paths': photosPaths,
      'side': side,
    },
  ]);

  /// Edit the original row without replacing its identity, unit or photos.
  Future<void> updateBodyMeasurement(
    String id, {
    required double value,
    required double? secondaryValue,
    required DateTime date,
    required String? comment,
    required String? timeOfDay,
    required bool isFasted,
    required String? side,
  }) async {
    final db = await this.db;
    final count = await db.update(
      'body_measurements',
      {
        'value': value,
        'secondary_value': secondaryValue,
        'date': dateKey(date),
        'comment': comment,
        'time_of_day': timeOfDay,
        'is_fasted': isFasted ? 1 : 0,
        'side': side,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count != 1) throw StateError('Measurement no longer exists');
  }

  Future<void> addBodyMeasurementsBatch(
    List<Map<String, dynamic>> measurements,
  ) async {
    if (measurements.isEmpty) return;
    await insertMeasurementsIn(await db, [
      for (final m in measurements) {...m, 'id': const Uuid().v4()},
    ]);
  }

  /// Commit quick entry as one unit, or join the caller's transaction.
  /// Approved coach proposals provide stable IDs so replays fail on conflict.
  Future<void> insertMeasurementsIn(
    DatabaseExecutor executor,
    List<Map<String, dynamic>> measurements,
  ) async {
    final now = DateTime.now();
    final createdAt = now.toIso8601String();

    Map<String, Object?> row(Map<String, dynamic> m) {
      final photos = m['photos_paths'];
      return {
        'id': m['id'] as String,
        'type': m['type'],
        'value': m['value'],
        'secondary_value': m['secondary_value'],
        'unit': m['unit'],
        'date': m['date'] ?? dateKey(now),
        'comment': m['comment'],
        'time_of_day': m['time_of_day'],
        'is_fasted': m['is_fasted'] == true ? 1 : 0,
        'photos_paths': photos == null ? null : jsonEncode(photos),
        'side': m['side'],
        'created_at': createdAt,
      };
    }

    if (measurements.length == 1) {
      await executor.insert('body_measurements', row(measurements.single));
      return;
    }
    final batch = executor.batch();
    for (final m in measurements) {
      batch.insert('body_measurements', row(m));
    }
    await batch.commit(noResult: true);
  }

  /// The most recent measurement of [type] (and [side], when given) on or
  /// before [onOrBefore] (`yyyy-MM-dd`), or null.
  Future<Map<String, dynamic>?> latestMeasurementOf(
    DatabaseExecutor executor, {
    required String type,
    String? side,
    String? onOrBefore,
  }) async {
    final rows = await executor.query(
      'body_measurements',
      where:
          'type = ?${side == null ? '' : ' AND side = ?'}'
          '${onOrBefore == null ? '' : ' AND date <= ?'}',
      whereArgs: [type, ?side, ?onOrBefore],
      orderBy: _newestFirst,
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Measurements of [type] already logged on [date] (`yyyy-MM-dd`).
  Future<List<Map<String, dynamic>>> measurementsOn(
    DatabaseExecutor executor, {
    required String type,
    required String date,
  }) => executor.query(
    'body_measurements',
    where: 'type = ? AND date = ?',
    whereArgs: [type, date],
    orderBy: 'created_at ASC, rowid ASC',
  );

  Future<List<Map<String, dynamic>>> getBodyMeasurements({
    String? type,
    int? limit,
  }) async {
    return (await db).query(
      'body_measurements',
      where: type == null ? null : 'type = ?',
      whereArgs: type == null ? null : [type],
      orderBy: _newestFirst,
      limit: limit,
    );
  }

  /// Returns the most recent body weight normalized to kilograms.
  Future<double?> getLatestWeightKg() async {
    final row = await latestMeasurementOf(await db, type: 'weight');
    if (row == null) return null;
    final value = (row['value'] as num?)?.toDouble();
    if (value == null || value <= 0) return null;

    final unit = (row['unit'] as String? ?? 'kg').toLowerCase();
    if (unit == 'lb' || unit == 'lbs' || unit == 'pound' || unit == 'pounds') {
      return value * 0.45359237;
    }
    if (unit == 'kg' || unit.isEmpty) return value;
    return null;
  }

  Future<void> deleteBodyMeasurement(String id) async {
    final db = await this.db;
    await db.delete('body_measurements', where: 'id = ?', whereArgs: [id]);
  }

  /// Latest measurement per type and the most recent comparable day.
  /// Compare the same side and unit, even on days without a weigh-in.
  Future<List<Map<String, dynamic>>> getBodyMeasurementsSummary() async {
    final db = await this.db;
    return db.rawQuery('''
      SELECT bm.*,
        (SELECT value FROM body_measurements
         WHERE type = bm.type AND side IS bm.side AND unit = bm.unit AND date < bm.date
         ORDER BY $_newestFirst LIMIT 1) AS previous_value
      FROM (SELECT DISTINCT type FROM body_measurements) types
      JOIN body_measurements bm ON bm.rowid = (
        SELECT rowid FROM body_measurements
        WHERE type = types.type
        ORDER BY $_newestFirst LIMIT 1
      )
      ORDER BY bm.type
    ''');
  }

  static final _compositionColumns = ['bodyFat', 'waist', 'chest']
      .map(
        (type) =>
            '''
        (SELECT value FROM body_measurements
         WHERE type = '$type' AND date = bm.date
         ORDER BY created_at DESC, rowid DESC LIMIT 1) AS $type''',
      )
      .join(', ');

  /// One row per weigh-in for both composition and strength-volume charts.
  Future<List<Map<String, dynamic>>> getBodyCompositionTrend({
    int months = 6,
  }) async {
    final db = await this.db;
    final start = dateKey(addDays(DateTime.now(), -(months * 30)));
    return db.rawQuery(
      '''
      SELECT bm.date, bm.value AS weight,
        (SELECT COALESCE(SUM(s.weight * s.reps), 0)
         FROM workouts w
         JOIN exercise_entries ee ON w.id = ee.workout_id
         JOIN sets s ON s.exercise_entry_id = ee.id
         WHERE w.date = bm.date AND ${WorkoutSql.countedSet}) AS volume,
        $_compositionColumns
      FROM body_measurements bm
      WHERE bm.type = 'weight' AND bm.date >= ?
      ORDER BY bm.date ASC, bm.created_at ASC, bm.rowid ASC
    ''',
      [start],
    );
  }
}
