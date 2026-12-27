import 'package:collection/collection.dart';
import 'package:sqflite/sqflite.dart';

import 'package:workout_notes/models/sleep_entry.dart';
import 'package:workout_notes/models/sleep_monitor_session.dart';
import 'package:workout_notes/models/sleep_night_summary.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Persistence and dashboard queries for nightly sleep records.
class SleepRepository extends BaseRepository {
  // Imports and stage refreshes read and write the entry in one transaction.
  Future<SleepEntry?> getByDate(DateTime date, {DatabaseExecutor? executor}) =>
      _find(executor, 'date', dateKey(date));

  Future<SleepEntry?> getById(String id, {DatabaseExecutor? executor}) =>
      _find(executor, 'id', id);

  Future<SleepEntry?> _find(
    DatabaseExecutor? executor,
    String column,
    String value,
  ) async {
    final rows = await (executor ?? await db).query(
      'sleep_entries',
      where: '$column = ?',
      whereArgs: [value],
      limit: 1,
    );
    return rows.isEmpty ? null : SleepEntry.fromMap(rows.first);
  }

  Future<List<SleepEntry>> getEntries({
    DateTime? from,
    DateTime? to,
    int? limit,
    int? offset,
  }) async {
    final where = <String>[];
    final args = <dynamic>[];
    if (from != null) {
      where.add('date >= ?');
      args.add(dateKey(from));
    }
    if (to != null) {
      where.add('date <= ?');
      args.add(dateKey(to));
    }
    final rows = await (await db).query(
      'sleep_entries',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'date DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(SleepEntry.fromMap).toList(growable: false);
  }

  /// Pair each night with the latest recording for that entry. A refresh
  /// can cover many loaded pages, so bound the number of SQL parameters.
  Future<List<SleepNightSummary>> getNightSummaries({
    required int limit,
    int? offset,
  }) async {
    final entries = await getEntries(limit: limit, offset: offset);
    final sessions = <String, SleepMonitorSession>{};
    for (final page in entries.slices(500)) {
      final rows = await (await db).query(
        'sleep_monitor_sessions',
        where: 'sleep_entry_id IN (${List.filled(page.length, '?').join(',')})',
        whereArgs: [for (final entry in page) entry.id],
        orderBy: 'started_at DESC',
      );
      for (final row in rows) {
        sessions.putIfAbsent(
          row['sleep_entry_id'] as String,
          () => SleepMonitorSession.fromMap(row),
        );
      }
    }
    return [
      for (final entry in entries)
        SleepNightSummary(entry: entry, session: sessions[entry.id]),
    ];
  }

  /// Dates only, so the history picker doesn't need to load every night.
  Future<List<DateTime>> recordedDates() async {
    final rows = await (await db).query(
      'sleep_entries',
      columns: ['date'],
      orderBy: 'date ASC',
    );
    return [for (final row in rows) DateTime.parse(row['date'] as String)];
  }

  Future<int> getEntryCount() async {
    final result = await (await db).rawQuery(
      'SELECT COUNT(*) AS count FROM sleep_entries',
    );
    return (result.first['count'] as num?)?.toInt() ?? 0;
  }

  Future<void> delete(String id) async {
    await (await db).delete('sleep_entries', where: 'id = ?', whereArgs: [id]);
  }
}
