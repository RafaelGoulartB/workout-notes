import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/models/nutrition/food_serving.dart';
import 'package:workout_notes/models/nutrition/food_variant.dart';

/// A food with all its variants and servings loaded.
class FoodWithDetails {
  final Food food;
  final List<FoodVariant> variants;
  final Map<String, List<FoodServing>> servings;

  const FoodWithDetails({
    required this.food,
    required this.variants,
    required this.servings,
  });

  FoodVariant? get primaryVariant => variants.firstOrNull;

  /// A remote refresh can resolve to an existing local food id.
  FoodWithDetails withFood(Food replacement) => FoodWithDetails(
    food: replacement,
    variants: replacement.id == food.id
        ? variants
        : [
            for (final variant in variants)
              variant.copyWith(foodId: replacement.id),
          ],
    servings: servings,
  );
}
