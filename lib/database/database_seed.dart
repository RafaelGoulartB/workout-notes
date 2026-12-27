import 'package:sqflite/sqflite.dart';

import 'package:workout_notes/database/seed_data.dart';

/// Seeds stable catalogs and default application settings.
abstract final class DatabaseSeed {
  /// Also used when restoring backups that predate sleep missions.
  static const sleepDefaults = {
    'sleep_mission_enabled': 'false',
    'sleep_mission_type': 'barcode',
    'sleep_mission_barcode_hash': '',
    'sleep_mission_barcode_salt': '',
    'sleep_mission_barcode_format': '',
    'sleep_mission_registered_at': '',
    'sleep_monitor_default_mode': 'alarm_without_mission',
  };

  /// Preserve user-defined labels on upgrade. Null names use localized defaults.
  static Future<void> seedMealTypes(DatabaseExecutor db) async {
    const keys = ['breakfast', 'lunch', 'dinner', 'snacks'];
    final now = DateTime.now().toIso8601String();
    final batch = db.batch();
    for (final (index, key) in keys.indexed) {
      batch.insert('meal_types', {
        'id': key,
        'key': key,
        'order_index': index,
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  static Future<void> seedInitialData(Database db) async {
    final batch = db.batch();

    for (final category in SeedData.categories) {
      batch.insert('exercise_categories', category);
    }
    for (final exercise in SeedData.exercises) {
      batch.insert('exercises', {
        ...exercise,
        'created_at': DateTime.now().toIso8601String(),
      });
    }

    const settings = {
      'unit_system': 'kg',
      'theme_mode': 'system',
      'keep_screen_on': 'false',
      'default_rest_time': '90',
      'auto_start_rest_timer': 'true',
      'auto_start_workout_timer': 'false',
      'sleep_goal_minutes': '480',
      ...sleepDefaults,
      'alarm_global_max_snoozes': '3',
      'alarm_global_snooze_enabled': 'true',
      'notification_rest_timer_enabled': 'true',
      'notification_rest_timer_sound': 'true',
      'notification_rest_timer_vibration': 'true',
      'notification_workout_timer_enabled': 'true',
      'notification_workout_timer_sound': 'false',
      'notification_workout_timer_vibration': 'false',
    };
    for (final entry in settings.entries) {
      batch.insert('app_settings', {'key': entry.key, 'value': entry.value});
    }
    await batch.commit(noResult: true);
  }
}
