import 'dart:convert';

import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/utils/nutrition_conversion.dart';

/// A recurring combination, with portions from its most recent occurrence.
class FrequentMeal {
  static const historyDays = 180;

  final int days;
  final DateTime lastDate;
  final List<MealLogItem> items;

  const FrequentMeal({
    required this.days,
    required this.lastDate,
    required this.items,
  });

  /// Scale the logged portion in its original unit. In particular, a serving
  /// might have changed or disappeared from the catalog since this date.
  /// Keep both the indexed nutrient columns and the snapshot in sync.
  static MealLogItem resize(MealLogItem item, double quantity) {
    final values = NutritionConversion(
      quantity: quantity,
      unit: item.unit,
      referenceAmount: item.quantity,
      referenceUnit: item.unit,
    ).apply(item.values);
    final nutrients = values.toMap();
    final snapshot = jsonDecode(item.snapshotJson) as Map<String, dynamic>;
    return MealLogItem.fromMap({
      ...item.toMap(),
      ...nutrients,
      'quantity': quantity,
      'nutrition_snapshot_json': jsonEncode({
        ...snapshot,
        'quantity': quantity,
        'consumed': nutrients,
      }),
    });
  }
}
