import 'package:workout_notes/models/nutrition/nutrition_values.dart';
import 'package:workout_notes/models/nutrition/saved_meal_item_draft.dart';

/// A user-defined meal template (e.g. "Vitamina pós-treino").
///
/// Items reference the food cache live (food + variant + quantity), so
/// the computed nutrition always reflects the current cached values —
/// editing an ingredient in the food cache automatically "recalculates"
/// the saved meal's totals on the next read.
class SavedMeal {
  final String id;
  final String name;
  final String? mealType;
  final double portions;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SavedMeal({
    required this.id,
    required this.name,
    this.mealType,
    this.portions = 1,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'meal_type': mealType,
    'portions': portions,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory SavedMeal.fromMap(Map<String, dynamic> map) {
    return SavedMeal(
      id: map['id'] as String,
      name: map['name'] as String,
      mealType: map['meal_type'] as String?,
      portions: (map['portions'] as num?)?.toDouble() ?? 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

/// One ingredient of a [SavedMeal]. [foodId] and [foodVariantId] may
/// be null when the cached food was deleted (FK `ON DELETE SET NULL`);
/// [foodNameSnapshot] keeps the label visible either way.
class SavedMealItem extends SavedMealItemDraft {
  final String id;
  final String savedMealId;

  SavedMealItem.fromMap(Map<String, dynamic> map)
    : id = map['id'] as String,
      savedMealId = map['saved_meal_id'] as String,
      super(
        foodId: map['food_id'] as String?,
        foodVariantId: map['food_variant_id'] as String?,
        foodNameSnapshot: map['food_name_snapshot'] as String,
        brandSnapshot: map['brand_snapshot'] as String?,
        quantity: (map['quantity'] as num).toDouble(),
        unit: map['unit'] as String,
        servingLabel: map['serving_label'] as String?,
        servingGramsEquivalent: (map['serving_grams_equivalent'] as num?)
            ?.toDouble(),
        servingMlEquivalent: (map['serving_ml_equivalent'] as num?)?.toDouble(),
      );
}

/// A [SavedMeal] with its ingredients and the computed nutrition totals.
/// [totals] is null when the meal has no items; [consumedByItem] maps
/// each item id to its live-computed values for list/editor display.
class SavedMealWithItems {
  final SavedMeal meal;
  final List<SavedMealItem> items;
  final NutritionValues? totals;
  final Map<String, NutritionValues> consumedByItem;

  const SavedMealWithItems({
    required this.meal,
    this.items = const [],
    this.totals,
    this.consumedByItem = const {},
  });
}
