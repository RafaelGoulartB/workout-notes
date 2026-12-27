import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';
import 'package:workout_notes/database/database_seed.dart';
import 'package:workout_notes/database/migrations/database_migrations.dart';
import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/repositories/base_repository.dart';
import 'package:workout_notes/services/run_route_codec.dart';

typedef _Rows = List<Map<String, Object?>>;

/// Reads and restores a consistent snapshot of the portable user data.
class ExportImportRepository extends BaseRepository {
  static const int currentBackupVersion = 19;
  static const int minimumSupportedBackupVersion = 2;
  static const String backupType = 'workout_notes_full_backup';

  // Parents precede children for restore. Clear in reverse order. Clearing
  // history keeps the exercise catalog, workout goals and app settings.
  static const _history = [
    'workouts',
    'exercise_entries',
    'sets',
    'routines',
    'routine_days',
    'routine_exercises',
    'predefined_sets',
    'body_measurements',
    'sleep_entries',
    'sleep_monitor_sessions',
    'traditional_alarms',
    'periodization_plans',
    'periodization_phases',
    'phase_targets',
    'periodization_checkins',
    'run_gear',
    'run_activities',
    'run_route_data',
    'run_splits',
    'run_laps',
    'run_plans',
    'run_plan_workouts',
    'run_workout_steps',
    'scheduled_runs',
    'run_activity_steps',
    'run_plan_adaptations',
    'medications',
    'medication_doses',
    'foods',
    'food_variants',
    'food_servings',
    'meal_types',
    'meal_logs',
    'meal_log_items',
    'nutrition_goals',
    'saved_meals',
    'saved_meal_items',
  ];

  /// Only these collections can become table names, never arbitrary input
  /// keys. Strict backups must include empty collections as well.
  static const currentCollectionKeys = [
    'categories',
    'exercises',
    ..._history,
    'user_goals',
    'settings',
  ];

  static String _table(String key) => switch (key) {
    'categories' => 'exercise_categories',
    'settings' => 'app_settings',
    _ => key,
  };

  /// Backup version that first exported each collection added after the
  /// strict v15 manifest. Older backups legitimately lack these keys.
  static const Map<String, int> _collectionIntroducedIn = {
    'run_route_data': 16,
    'run_splits': 16,
    'run_plan_adaptations': 17,
    'run_gear': 18,
    'run_laps': 18,
    'medications': 19,
    'medication_doses': 19,
  };

  /// Collections a backup of [version] is expected to carry.
  static List<String> collectionKeysForVersion(int version) =>
      currentCollectionKeys
          .where((key) => (_collectionIntroducedIn[key] ?? 0) <= version)
          .toList(growable: false);

  final Future<Database> Function()? _databaseProvider;

  ExportImportRepository({this._databaseProvider});

  @override
  Future<Database> get db => _databaseProvider?.call() ?? super.db;

  // ------------------------------------------------------------------
  // Export
  // ------------------------------------------------------------------

  /// Exports all user-modifiable data as a JSON-serialisable map.
  ///
  /// Every table is read inside one transaction so the snapshot is consistent
  /// even if a background import (sleep spool, run spool) writes meanwhile.
  Future<Map<String, dynamic>> exportAllData() async {
    final db = await this.db;
    return db.transaction(_readSnapshot);
  }

  static Future<Map<String, dynamic>> _readSnapshot(DatabaseExecutor db) async {
    final collections = <String, _Rows>{
      for (final key in currentCollectionKeys)
        key: await switch (key) {
          'sleep_monitor_sessions' => _exportSleepSessions(db),
          'run_route_data' => _exportRunRoutes(db),
          _ => db.query(_table(key)),
        },
    };
    _omitUnusedFoods(collections);
    return {
      'backup_type': backupType,
      'version': currentBackupVersion,
      'exported_at': DateTime.now().toIso8601String(),
      ...collections,
      'record_counts': {
        for (final entry in collections.entries) entry.key: entry.value.length,
      },
      // Platform preferences and portable file bytes are filled by
      // ExportService. Empty defaults keep this envelope valid for repository
      // callers and database-only tests.
      'preferences': const <String, Object>{},
      'preference_count': 0,
      'media_files': const <Map<String, Object?>>[],
      'media_count': 0,
      'excluded_data': const [
        'api_tokens',
        'runtime_permissions',
        'active_background_sessions',
        'ai_chat_threads',
        'ai_chat_messages',
        'ai_chat_thread_summaries',
        'ai_proposals',
        'ai_memories',
        'unused_remote_food_cache',
      ],
    };
  }

  // ------------------------------------------------------------------
  // Full restore (clear + import)
  // ------------------------------------------------------------------

  /// Replace portable data with the contents of [data].
  ///
  /// This is a destructive operation – existing rows are deleted before
  /// the backup rows are inserted. The whole process runs inside a
  /// single transaction so that an error rolls back everything.
  ///
  /// Returns the total number of rows inserted.
  Future<int> restoreFromBackup(Map<String, dynamic> data) async {
    validateBackup(data);
    final db = await this.db;
    return db.transaction((txn) async {
      // Repair older backups with dangling references before the commit.
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      // Conversations refer to the replaced records. Keep coach memories,
      // which describe the user independently of this backup.
      await _clear(txn, [
        'ai_proposals',
        'ai_chat_thread_summaries',
        'ai_chat_messages',
        'ai_chat_threads',
        ...currentCollectionKeys.reversed.map(_table),
      ]);

      var inserted = 0;
      for (final key in currentCollectionKeys) {
        inserted += await _insertCollection(txn, key, data[key]);
      }
      // Backups made before v57 hold native runs as UTC instants.
      await DatabaseMigrations.normalizeRunTimestamps(txn);
      return inserted - await _resolveDanglingRefs(txn);
    });
  }

  /// Older app versions could leave child rows whose parent was already gone
  /// (e.g. exercise entries of a deleted workout). The UI never reached them,
  /// but with foreign keys enforced they would abort the whole restore. Each
  /// dangling reference is resolved as its key's ON DELETE action would have:
  /// SET NULL keys are cleared, every other orphan row is deleted.
  ///
  /// Returns the number of rows deleted.
  static Future<int> _resolveDanglingRefs(Transaction txn) async {
    var deleted = 0;
    // Deleting an orphan can orphan its own children (entry -> sets) when
    // cascades are off, so repeat until the check is clean. Anything left
    // after the cap fails the commit as a regular FK violation.
    for (var pass = 0; pass < 8; pass++) {
      final violations = await txn.rawQuery('PRAGMA foreign_key_check');
      if (violations.isEmpty) break;
      final keysByTable = <String, Set<Object?>>{};
      for (final row in violations) {
        keysByTable
            .putIfAbsent(row['table'] as String, () => {})
            .add(row['fkid']);
      }
      for (final MapEntry(key: table, value: keyIds) in keysByTable.entries) {
        // Identifiers come from SQLite's own catalog, never from the backup.
        final keys = await txn.rawQuery('PRAGMA foreign_key_list("$table")');
        for (final key in keys.where((k) => keyIds.contains(k['id']))) {
          final from = key['from'];
          final orphan =
              '"$from" IS NOT NULL AND "$from" NOT IN '
              '(SELECT "${key['to']}" FROM "${key['table']}")';
          if (key['on_delete'] == 'SET NULL') {
            await txn.rawUpdate(
              'UPDATE "$table" SET "$from" = NULL WHERE $orphan',
            );
          } else {
            deleted += await txn.rawDelete(
              'DELETE FROM "$table" WHERE $orphan',
            );
          }
        }
      }
    }
    return deleted;
  }

  /// Validates the envelope and all row collections before any data is
  /// deleted. Version 15 introduced a strict manifest; older backups retain
  /// their historical optional-table compatibility.
  static void validateBackup(Map<String, dynamic> data) {
    final version = data['version'];
    if (version is! int ||
        version < minimumSupportedBackupVersion ||
        version > currentBackupVersion) {
      throw FormatException('Unsupported backup version: $version.');
    }

    final keys = collectionKeysForVersion(version);
    // Legacy tables are individually optional, but a version number alone
    // must never turn an unrelated JSON object into a database wipe.
    if (version < 15 && !keys.any((key) => data[key] is List)) {
      throw const FormatException('Backup has no recognized collections.');
    }

    if (version >= 15) {
      if (data['backup_type'] != backupType) {
        throw const FormatException('This is not a Workout Notes backup.');
      }
      final counts = data['record_counts'];
      if (counts is! Map) {
        throw const FormatException('Backup record counts are missing.');
      }
      for (final key in keys) {
        final rows = data[key];
        if (rows is! List) {
          throw FormatException('Backup collection "$key" is missing.');
        }
        if (counts[key] is! int || counts[key] != rows.length) {
          throw FormatException('Backup collection "$key" is incomplete.');
        }
      }
    }

    for (final key in keys) {
      final rows = data[key];
      if (rows == null) continue;
      if (rows is! List || rows.any((row) => row is! Map)) {
        throw FormatException('Invalid rows in backup collection "$key".');
      }
    }
  }

  /// Preserves the monitored-night record and alarm metadata without carrying
  /// the low-priority sleep-stage analysis. The database defaults the restored
  /// session to `legacy_unavailable`, matching the intentionally absent epochs.
  static Future<_Rows> _exportSleepSessions(DatabaseExecutor database) async {
    final rows = await database.query('sleep_monitor_sessions');
    const stageAnalysisColumns = {
      'analysis_status',
      'sleep_onset_at',
      'final_wake_at',
      'sleep_latency_minutes',
      'awake_minutes',
      'sleeping_minutes',
      'deep_sleep_minutes',
      'unknown_minutes',
      'restless_sleep_minutes',
      'snore_minutes',
      'awakening_count',
      'sleep_efficiency',
      'stage_confidence',
      'stage_algorithm_version',
      'stage_timeline',
    };
    return rows
        .map((raw) {
          final row = Map<String, Object?>.from(raw);
          for (final column in stageAnalysisColumns) {
            row.remove(column);
          }
          return row;
        })
        .toList(growable: false);
  }

  /// Reuse the diary and recipe rows already in the snapshot. Older items
  /// may only have a variant link, which must also keep its parent food.
  static void _omitUnusedFoods(Map<String, _Rows> data) {
    final foods = data['foods']!;
    final variants = data['food_variants']!;
    final referencedFoods = <String>{};
    final referencedVariants = <String>{};
    for (final table in ['meal_log_items', 'saved_meal_items']) {
      for (final item in data[table]!) {
        if (item['food_id'] case final String id) referencedFoods.add(id);
        if (item['food_variant_id'] case final String id) {
          referencedVariants.add(id);
        }
      }
    }
    for (final variant in variants) {
      if (referencedVariants.contains(variant['id'])) {
        referencedFoods.add(variant['food_id'] as String);
      }
    }
    data['foods'] = [
      for (final food in foods)
        if (FoodSource.userCreated.contains(food['source']) ||
            food['is_favorite'] == 1 ||
            referencedFoods.contains(food['id']))
          food,
    ];
    final foodIds = data['foods']!.map((food) => food['id']).toSet();
    data['food_variants'] = [
      for (final variant in variants)
        if (foodIds.contains(variant['food_id'])) variant,
    ];
    final variantIds = data['food_variants']!
        .map((variant) => variant['id'])
        .toSet();
    data['food_servings'] = [
      for (final serving in data['food_servings']!)
        if (variantIds.contains(serving['food_variant_id'])) serving,
    ];
  }

  static Future<_Rows> _exportRunRoutes(DatabaseExecutor database) async {
    final rows = await database.query('run_route_data');
    return rows
        .map((row) {
          final copy = Map<String, Object?>.from(row);
          final payload = copy.remove('payload');
          if (payload is List<int>) {
            copy['payload_base64'] = base64Encode(payload);
          } else {
            throw const FormatException('Invalid compact run route payload.');
          }
          return copy;
        })
        .toList(growable: false);
  }

  /// Restore a known collection. Discard fields unknown to the current
  /// schema and keep batches small for the larger route payloads.
  static Future<int> _insertCollection(
    Transaction txn,
    String key,
    Object? data,
  ) async {
    final rows = data is List ? data.cast<Map>() : const <Map>[];
    if (rows.isEmpty && key != 'settings') return 0;
    final table = _table(key);
    final info = await txn.rawQuery('PRAGMA table_info("$table")');
    final columns = info.map((column) => column['name'] as String).toSet();
    final chunkSize = key == 'run_route_data' ? 25 : 200;
    var batch = txn.batch();
    var count = 0;
    final source = key == 'settings' ? _withSleepDefaults(rows) : rows;
    for (final raw in source) {
      final row = <String, Object?>{
        for (final entry in raw.entries)
          if (columns.contains(entry.key)) entry.key as String: entry.value,
      };
      switch (key) {
        case 'run_route_data':
          row['payload'] = _decodeRoute(raw);
        case 'sleep_monitor_sessions':
          // Older backups only stored the alarm, without a monitor mode.
          row['monitor_mode'] ??= row['alarm_at'] == null
              ? 'monitoring_only'
              : 'alarm_without_mission';
      }
      batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
      count++;
      if (batch.length >= chunkSize) {
        await batch.commit(noResult: true);
        batch = txn.batch();
      }
    }
    if (batch.length > 0) await batch.commit(noResult: true);
    return count;
  }

  static Uint8List _decodeRoute(Map row) {
    const invalid = FormatException('Invalid compact run route backup.');
    final encoded = row['payload_base64'];
    if (encoded is! String) throw invalid;
    final Uint8List payload;
    try {
      payload = base64Decode(encoded);
    } on FormatException {
      throw invalid;
    }
    final checksum = row['checksum'];
    if (checksum is! int || RunRouteCodec.checksum(payload) != checksum) {
      throw const FormatException('Invalid compact run route checksum.');
    }
    return payload;
  }

  /// Fill missing pre-v6 sleep settings in the same batch as restored values.
  static Iterable<Map> _withSleepDefaults(List<Map> rows) sync* {
    final missing = Map.of(DatabaseSeed.sleepDefaults);
    for (final row in rows) {
      missing.remove(row['key']);
      yield row;
    }
    for (final entry in missing.entries) {
      yield {'key': entry.key, 'value': entry.value};
    }
  }

  static Future<void> _clear(Transaction txn, Iterable<String> tables) async {
    final batch = txn.batch();
    for (final table in tables) {
      batch.delete(table);
    }
    await batch.commit(noResult: true);
  }

  /// Delete the user's history and restore the diary's default meal types
  /// in the same transaction. Catalogs, workout goals and settings survive.
  Future<void> deleteAllData() async {
    final database = await db;
    await database.transaction((txn) async {
      await _clear(txn, _history.reversed);
      await DatabaseSeed.seedMealTypes(txn);
    });
  }
}
