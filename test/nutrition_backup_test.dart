import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations_en.dart';
import 'package:workout_notes/repositories/export_import_repository.dart';
import 'package:workout_notes/services/export_service.dart';

import 'support/sql_capture.dart';
import 'support/test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database database;

  late SqlLog sql;
  final repository = DatabaseHelper.instance.exportImportRepo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    (database, sql) = await installCountingTestDb();
  });

  tearDown(uninstallTestDb);

  test(
    'round-trip preserves workout goals and consolidated sleep data',
    () async {
      const now = '2026-07-26T08:00:00.000';
      final rows = <String, Map<String, Object?>>{
        'user_goals': {
          'id': 'goal-1',
          'title': 'Weekly volume',
          'scope': 'workouts',
          'metric': 'workoutCount',
          'period': 'weekly',
          'target_value': 3.0,
          'created_at': now,
        },
        'sleep_entries': {
          'id': 'sleep-1',
          'date': '2026-07-25',
          'sleep_minutes': 450,
          'created_at': now,
        },
        'sleep_monitor_sessions': {
          'id': 'session-1',
          'status': 'completed',
          'started_at': now,
          'utc_offset_start_minutes': -180,
          'algorithm_version': '1',
          'created_at': now,
        },
        'traditional_alarms': {
          'id': 'alarm-1',
          'hour': 7,
          'minute': 30,
          'created_at': now,
          'updated_at': now,
        },
      };

      for (final entry in rows.entries) {
        await database.insert(entry.key, entry.value);
      }

      final backup = await repository.exportAllData();

      expect(backup['version'], ExportImportRepository.currentBackupVersion);
      for (final entry in rows.entries) {
        expect((backup[entry.key] as List).map((row) => (row as Map)['id']), [
          entry.value['id'],
        ]);
        await database.delete(entry.key);
      }

      final restoredRows = await repository.restoreFromBackup(backup);

      expect(restoredRows, greaterThanOrEqualTo(rows.length));
      for (final entry in rows.entries) {
        final restored = await database.query(entry.key);
        expect(restored.map((row) => row['id']), [entry.value['id']]);
      }
    },
  );

  test('backup keeps personal foods and linked remote rows only', () async {
    const now = '2026-07-26T08:00:00.000';
    const expected = [
      'manual',
      'ai_vision',
      'ai_coach',
      'favorite',
      'logged',
      'recipe',
    ];
    for (final id in [...expected, 'unused']) {
      await database.insert('foods', {
        'id': id,
        'source': ['favorite', 'logged', 'recipe', 'unused'].contains(id)
            ? 'open_food_facts'
            : id,
        'external_id': id,
        'name': id,
        'search_name': id,
        'fetched_at': now,
        'is_favorite': id == 'favorite' ? 1 : 0,
      });
      await database.insert('food_variants', {
        'id': 'v-$id',
        'food_id': id,
        'reference_amount': 100,
        'reference_unit': 'g',
        'calories': 52,
      });
      await database.insert('food_servings', {
        'id': 's-$id',
        'food_variant_id': 'v-$id',
        'label': 'Medium',
        'quantity': 1,
        'unit': 'unit',
        'grams_equivalent': 120,
      });
    }
    await database.insert('saved_meals', {
      'id': 'recipe',
      'name': 'Recipe',
      'created_at': now,
      'updated_at': now,
    });
    // A saved ingredient can refer to the variant alone.
    await database.insert('saved_meal_items', {
      'id': 'ingredient',
      'saved_meal_id': 'recipe',
      'food_variant_id': 'v-recipe',
      'food_name_snapshot': 'Oats',
      'quantity': 100,
      'unit': 'g',
    });
    await database.insert('meal_logs', {
      'id': 'ml1',
      'date': '2026-07-26',
      'meal_type': 'lunch',
      'created_at': now,
    });
    await database.insert('meal_log_items', {
      'id': 'mli1',
      'meal_log_id': 'ml1',
      'food_id': 'logged',
      'food_name_snapshot': 'Apple',
      'quantity': 100,
      'unit': 'g',
      'calories': 52,
      'nutrition_snapshot_json': '{"version":1}',
      'created_at': now,
    });
    sql.clear();
    final export = await repository.exportAllData();
    final reads = sql.reads;
    final count = await repository.restoreFromBackup(export);
    for (final (table, column, ids) in [
      ('foods', 'id', expected),
      ('food_variants', 'food_id', expected),
      ('food_servings', 'food_variant_id', expected.map((id) => 'v-$id')),
    ]) {
      expect(
        (await database.query(table)).map((r) => r[column]),
        unorderedEquals(ids),
        reason: table,
      );
    }
    // Each food has one variant and one serving. Add two meals, two items
    // and the missing sleep defaults.
    expect(count, expected.length * 3 + 4 + 7);
    expect(reads, ExportImportRepository.currentCollectionKeys.length);
    final item = (await database.query('meal_log_items')).single;
    expect(item['food_id'], 'logged');
    expect(item['food_name_snapshot'], 'Apple');
    expect(item['nutrition_snapshot_json'], '{"version":1}');
    expect(
      (await database.query('saved_meal_items')).single['food_variant_id'],
      'v-recipe',
    );
    expect(await database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('backup v4 without nutrition is accepted', () async {
    final backup = <String, dynamic>{
      'version': 4,
      'settings': [
        {'key': 'restored', 'value': 'yes'},
        {'key': 'sleep_mission_enabled', 'value': 'true'},
      ],
    };
    final count = await repository.restoreFromBackup(backup);
    expect(count, 2 + 6); // Only missing sleep settings are added.
    expect(
      (await database.query(
        'app_settings',
        where: "key = 'sleep_mission_enabled'",
      )).single['value'],
      'true',
    );
    final items = await database.query('meal_logs');
    expect(items, isEmpty);
  });

  test(
    'the JSON backup and the shared CSV preserve detailed nutrients',
    () async {
      final dir = await Directory.systemTemp.createTemp('wn_nutrition_');
      addTearDown(() => dir.delete(recursive: true));
      final now = DateTime.now().toIso8601String();
      const nutrients = {
        'calories': 62.4,
        'protein_g': 0.4,
        'carbs_g': 17.0,
        'fat_g': 0.2,
        'saturated_fat_g': 0.05,
        'monounsaturated_fat_g': 0.08,
        'polyunsaturated_fat_g': 0.06,
        'trans_fat_g': 0.0,
      };
      await database.insert('meal_logs', {
        'id': 'ml1',
        'date': '2026-07-26',
        'meal_type': 'snacks',
        'created_at': now,
      });
      await database.insert('meal_log_items', {
        'id': 'mli1',
        'meal_log_id': 'ml1',
        'food_name_snapshot': 'Maçã, verde',
        'quantity': 120,
        'unit': 'g',
        ...nutrients,
        'nutrition_snapshot_json': jsonEncode({
          'version': 1,
          'consumed': nutrients,
          'is_estimated': false,
          'has_missing_values': true,
        }),
        'created_at': now,
      });
      final loc = AppLocalizationsEn();
      late String csv;
      final service = ExportService(
        temporaryDirectoryProvider: () async => dir,
        shareFile: (file, text) async {
          expect(file.mimeType, 'text/csv');
          expect(text, loc.exportNutritionShareText);
          csv = await file.readAsString();
        },
      );
      final bytes = await service.exportBackupBytes();
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final exportedItem = (json['meal_log_items'] as List).single as Map;
      for (final nutrient in nutrients.entries) {
        expect(
          exportedItem[nutrient.key],
          nutrient.value,
          reason: nutrient.key,
        );
      }

      await service.shareNutritionCsv(loc: loc);
      final lines = const LineSplitter().convert(csv);
      expect(lines, hasLength(2));
      expect(lines.first, contains(loc.exportNutritionHeaderSaturatedFat));
      expect(
        lines.last,
        startsWith(
          '2026-07-26,Snacks,"Maçã, verde",,120,g,62.4,0.40,17.00,0.20,0.05,0.08,0.06,0.00,',
        ),
      );
    },
  );
}
