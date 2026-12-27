import 'package:sqflite/sqflite.dart';
import 'package:workout_notes/repositories/base_repository.dart';

class SettingsRepository extends BaseRepository {
  Future<String?> getSetting(String key) async =>
      (await getSettings(keys: [key]))[key];

  /// Read a group of preferences together, or all preferences if omitted.
  Future<Map<String, String>> getSettings({List<String>? keys}) async {
    if (keys != null && keys.isEmpty) return {};
    final rows = await (await db).query(
      'app_settings',
      where: keys == null
          ? null
          : 'key IN (${List.filled(keys.length, '?').join(',')})',
      whereArgs: keys,
    );
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  Future<void> setSetting(String key, String value) =>
      setSettings({key: value});

  /// Replace a related group of settings atomically. A caller can include
  /// the group in a larger transaction by passing its executor.
  Future<void> setSettings(
    Map<String, String> values, {
    DatabaseExecutor? executor,
  }) async {
    if (values.isEmpty) return;
    final placeholders = List.filled(values.length, '(?, ?)').join(',');
    await (executor ?? await db).rawInsert(
      'INSERT OR REPLACE INTO app_settings (key, value) VALUES $placeholders',
      [
        for (final entry in values.entries) ...[entry.key, entry.value],
      ],
    );
  }

  Future<bool> getIsDistanceKm() async =>
      await getSetting('distance_unit') != 'mi';
}
