import 'dart:convert';

import 'package:workout_notes/models/nutrition/nutrition_values.dart';

/// CSV export row.
class NutritionExportRow {
  final String date;
  final String mealType;

  /// Custom display name of the meal section (null for legacy rows).
  final String? mealName;
  final String food;
  final String? brand;
  final double quantity;
  final String unit;
  final NutritionValues values;
  final String? source;
  final bool isEstimated;
  final bool hasMissingValues;

  const NutritionExportRow({
    required this.date,
    required this.mealType,
    this.mealName,
    required this.food,
    this.brand,
    required this.quantity,
    required this.unit,
    required this.values,
    this.source,
    this.isEstimated = false,
    this.hasMissingValues = false,
  });

  factory NutritionExportRow.fromMap(Map<String, dynamic> map) {
    final rawSnapshot = map['snapshot'] as String?;
    bool isEstimated = false;
    bool hasMissing = false;
    if (rawSnapshot != null && rawSnapshot.isNotEmpty) {
      try {
        final snapshot = jsonDecode(rawSnapshot);
        if (snapshot is Map) {
          isEstimated = (snapshot['is_estimated'] as bool?) ?? false;
          hasMissing = (snapshot['has_missing_values'] as bool?) ?? false;
        }
      } catch (_) {
        // Corrupt snapshot: keep the default flags.
      }
    }
    return NutritionExportRow(
      date: (map['date'] as String?) ?? '',
      mealType: (map['meal_type'] as String?) ?? '',
      mealName: map['meal_name'] as String?,
      food: (map['food'] as String?) ?? '',
      brand: map['brand'] as String?,
      quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
      unit: (map['unit'] as String?) ?? '',
      values: NutritionValues.fromMap(map),
      source: map['source'] as String?,
      isEstimated: isEstimated,
      hasMissingValues: hasMissing,
    );
  }
}
