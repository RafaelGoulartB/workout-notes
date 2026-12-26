import 'dart:convert';

import 'package:workout_notes/models/nutrition/frequent_meal.dart';
import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/utils/date_utils.dart';

typedef _Occurrence = ({String logId, String date, String type});

extension FrequentMeals on NutritionRepository {
  /// One narrow scan for all meal types. Only fetch the full item snapshots
  /// of the five highest-ranked combinations per type.
  Future<Map<String, List<FrequentMeal>>> getFrequentMeals(
    String beforeDate,
  ) async {
    final start = addDays(
      DateTime.parse(beforeDate),
      -FrequentMeal.historyDays,
    );
    final database = await db;
    return database.transaction((txn) async {
      // Variant ids are globally unique. Verify ownership and keep a null
      // sentinel for a stale ingredient so we never learn a partial recipe.
      final rows = await txn.rawQuery(
        '''
        SELECT DISTINCT m.id, m.date, m.meal_type, v.id AS variant
        FROM meal_logs m
        JOIN meal_log_items i ON i.meal_log_id = m.id
        LEFT JOIN food_variants v ON v.id = i.food_variant_id AND v.food_id = i.food_id
        WHERE m.date >= ? AND m.date < ?
        ORDER BY m.date DESC, variant
      ''',
        [dateKey(start), beforeDate],
      );
      final variants = <_Occurrence, List<String?>>{};
      for (final row in rows) {
        final key = (
          logId: row['id'] as String,
          date: row['date'] as String,
          type: row['meal_type'] as String,
        );
        (variants[key] ??= []).add(row['variant'] as String?);
      }

      // UNIQUE(date, meal_type) makes one occurrence exactly one day.
      // DISTINCT + the SQL ordering give a canonical set even when a food
      // was logged in multiple portions or the order changed.
      final groups = <String, Map<String, List<_Occurrence>>>{};
      for (final entry in variants.entries) {
        if (entry.value.length < 2 || entry.value.contains(null)) continue;
        final byType = groups[entry.key.type] ??= {};
        (byType[jsonEncode(entry.value)] ??= []).add(entry.key);
      }
      final winners = <List<_Occurrence>>[];
      for (final byType in groups.values) {
        final ranked = byType.values
            .where((group) => group.length >= 2)
            .toList();
        ranked.sort((a, b) {
          final count = b.length.compareTo(a.length);
          return count != 0 ? count : b.first.date.compareTo(a.first.date);
        });
        winners.addAll(ranked.take(5));
      }
      final items = <String, List<MealLogItem>>{};
      final ids = winners.map((group) => group.first.logId).toList();
      for (var offset = 0; offset < ids.length; offset += 500) {
        final chunk = ids.skip(offset).take(500).toList();
        final itemRows = await txn.query(
          'meal_log_items',
          where: 'meal_log_id IN (${List.filled(chunk.length, '?').join(',')})',
          whereArgs: chunk,
          orderBy: 'created_at, rowid',
        );
        for (final row in itemRows) {
          final item = MealLogItem.fromMap(row);
          (items[item.mealLogId] ??= []).add(item);
        }
      }
      final result = <String, List<FrequentMeal>>{};
      for (final group in winners) {
        final latest = group.first;
        final portions = items[latest.logId]!;
        if (!portions.every(_usable)) continue;
        (result[latest.type] ??= []).add(
          FrequentMeal(
            days: group.length,
            lastDate: DateTime.parse(latest.date),
            items: portions,
          ),
        );
      }
      return result;
    });
  }
}

bool _usable(MealLogItem item) {
  try {
    return item.quantity.isFinite &&
        item.quantity > 0 &&
        item.unit.trim().isNotEmpty &&
        item.snapshot.quantity == item.quantity &&
        item.values.toMap().values.whereType<num>().every(
          (v) => v.isFinite && v >= 0,
        );
  } catch (_) {
    // A malformed historical snapshot should not break today's diary.
    return false;
  }
}
