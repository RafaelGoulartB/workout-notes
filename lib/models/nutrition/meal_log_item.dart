import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/models/nutrition/food_serving.dart';
import 'package:workout_notes/models/nutrition/food_variant.dart';
import 'package:workout_notes/models/nutrition/nutrition_values.dart';
import 'package:workout_notes/utils/nutrition_conversion.dart';

/// Immutable snapshot of a [Food]/[FoodVariant] at the moment the user
/// logged it. Stored as JSON on the [MealLogItem] row so that future
/// edits to the food cache never change past meals.
class NutritionSnapshot {
  static const int currentVersion = 3;

  final int version;
  final String source;
  final String externalId;
  final String foodName;
  final String? foodBrand;
  final String? variantLabel;
  final double referenceAmount;
  final String referenceUnit;
  final double quantity;
  final String unit;
  final double? gramsEquivalent;
  final double? mlEquivalent;
  final NutritionValues consumed;
  final bool isEstimated;
  final bool hasMissingValues;

  const NutritionSnapshot({
    required this.version,
    required this.source,
    required this.externalId,
    required this.foodName,
    required this.foodBrand,
    required this.variantLabel,
    required this.referenceAmount,
    required this.referenceUnit,
    required this.quantity,
    required this.unit,
    required this.gramsEquivalent,
    required this.mlEquivalent,
    required this.consumed,
    required this.isEstimated,
    required this.hasMissingValues,
  });

  Map<String, dynamic> toMap() => {
    'version': version,
    'source': source,
    'external_id': externalId,
    'food_name': foodName,
    'food_brand': foodBrand,
    'variant_label': variantLabel,
    'reference_amount': referenceAmount,
    'reference_unit': referenceUnit,
    'quantity': quantity,
    'unit': unit,
    'grams_equivalent': gramsEquivalent,
    'ml_equivalent': mlEquivalent,
    'consumed': consumed.toMap(),
    'is_estimated': isEstimated,
    'has_missing_values': hasMissingValues,
  };

  factory NutritionSnapshot.fromMap(Map<String, dynamic> map) {
    final rawConsumed = map['consumed'];
    final consumed = rawConsumed is Map<String, dynamic>
        ? NutritionValues.fromMap(rawConsumed)
        : rawConsumed is Map
        ? NutritionValues.fromMap(rawConsumed.cast<String, dynamic>())
        : NutritionValues.empty;
    return NutritionSnapshot(
      version: (map['version'] as int?) ?? currentVersion,
      source: map['source'] as String,
      externalId: map['external_id'] as String,
      foodName: map['food_name'] as String,
      foodBrand: map['food_brand'] as String?,
      variantLabel: map['variant_label'] as String?,
      referenceAmount: (map['reference_amount'] as num).toDouble(),
      referenceUnit: map['reference_unit'] as String,
      quantity: (map['quantity'] as num).toDouble(),
      unit: map['unit'] as String,
      gramsEquivalent: (map['grams_equivalent'] as num?)?.toDouble(),
      mlEquivalent: (map['ml_equivalent'] as num?)?.toDouble(),
      consumed: consumed,
      isEstimated: (map['is_estimated'] as bool?) ?? false,
      hasMissingValues: (map['has_missing_values'] as bool?) ?? false,
    );
  }

  String encode() => jsonEncode(toMap());

  static NutritionSnapshot decode(String raw) =>
      NutritionSnapshot.fromMap(jsonDecode(raw) as Map<String, dynamic>);
}

/// One consumed item in a [MealLog].
///
/// New rows derive the indexed values and the JSON from the same snapshot.
/// Read the stored columns directly for lists and totals. A historical row
/// can be copied verbatim without decoding its JSON or fetching the food.
class MealLogItem {
  final String id;
  final String mealLogId;
  final String? foodId;
  final String? foodVariantId;
  final String foodNameSnapshot;
  final String? brandSnapshot;
  final double quantity;
  final String unit;
  final NutritionValues values;
  final String snapshotJson;
  final DateTime createdAt;

  MealLogItem({
    required this.id,
    required this.mealLogId,
    required this.foodId,
    required this.foodVariantId,
    required this.foodNameSnapshot,
    required this.brandSnapshot,
    required NutritionSnapshot snapshot,
    required this.createdAt,
  }) : quantity = snapshot.quantity,
       unit = snapshot.unit,
       values = snapshot.consumed,
       snapshotJson = snapshot.encode();

  /// Capture both the converted amounts and the serving selected at log time.
  factory MealLogItem.fromFood({
    required String id,
    required String mealLogId,
    required DateTime createdAt,
    required Food food,
    required FoodVariant variant,
    required NutritionConversion conversion,
    List<FoodServing> availableServings = const [],
  }) {
    final consumed = conversion.apply(variant.values);
    // The conversion already carries the exact serving chosen in the
    // quantity sheet. Looking it up by the generic `serving` unit is
    // ambiguous when a food defines more than one portion.
    final serving =
        conversion.serving ??
        availableServings.firstWhereOrNull(
          (s) => s.label == conversion.unit || s.unit == conversion.unit,
        );
    final snapshot = NutritionSnapshot(
      version: NutritionSnapshot.currentVersion,
      source: food.source,
      externalId: food.externalId,
      foodName: food.name,
      foodBrand: food.brand,
      variantLabel: variant.label,
      referenceAmount: variant.referenceAmount,
      referenceUnit: variant.referenceUnit,
      quantity: conversion.quantity,
      unit: conversion.unit,
      gramsEquivalent: serving?.gramsEquivalent,
      mlEquivalent: serving?.mlEquivalent,
      consumed: consumed,
      isEstimated: variant.isEstimated,
      hasMissingValues: consumed.hasMissingFields,
    );
    return MealLogItem(
      id: id,
      mealLogId: mealLogId,
      foodId: food.id,
      foodVariantId: variant.id,
      foodNameSnapshot: food.name,
      brandSnapshot: food.brand,
      snapshot: snapshot,
      createdAt: createdAt,
    );
  }

  MealLogItem.fromMap(Map<String, dynamic> map)
    : id = map['id'] as String,
      mealLogId = map['meal_log_id'] as String,
      foodId = map['food_id'] as String?,
      foodVariantId = map['food_variant_id'] as String?,
      foodNameSnapshot = map['food_name_snapshot'] as String,
      brandSnapshot = map['brand_snapshot'] as String?,
      quantity = (map['quantity'] as num).toDouble(),
      unit = map['unit'] as String,
      values = NutritionValues.fromMap(map),
      snapshotJson = map['nutrition_snapshot_json'] as String,
      createdAt = DateTime.parse(map['created_at'] as String);

  NutritionSnapshot get snapshot => NutritionSnapshot.decode(snapshotJson);

  Map<String, dynamic> toMap() => {
    'id': id,
    'meal_log_id': mealLogId,
    'food_id': foodId,
    'food_variant_id': foodVariantId,
    'food_name_snapshot': foodNameSnapshot,
    'brand_snapshot': brandSnapshot,
    'quantity': quantity,
    'unit': unit,
    ...values.toMap(),
    'nutrition_snapshot_json': snapshotJson,
    'created_at': createdAt.toIso8601String(),
  };
}
