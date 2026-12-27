import 'package:workout_notes/models/nutrition/food_lookup.dart';

/// A successful provider response or a structured error.
class NutritionGatewayResult<T> {
  final T? data;
  final NutritionGatewayError? error;

  const NutritionGatewayResult._(this.data, this.error);

  bool get ok => error == null;

  factory NutritionGatewayResult.ok(T data) =>
      NutritionGatewayResult<T>._(data, null);
  factory NutritionGatewayResult.error(NutritionGatewayError error) =>
      NutritionGatewayResult<T>._(null, error);
}

class NutritionGatewayError implements Exception {
  final String code;
  final String message;
  const NutritionGatewayError(this.code, this.message);
  @override
  String toString() => 'NutritionGatewayError($code): $message';
}

/// Returns food, variants and servings in one call. Screens borrow the
/// gateway from their owner and never close its HTTP client.
abstract class NutritionGateway {
  Future<NutritionGatewayResult<List<FoodWithDetails>>> search(
    String query, {
    int limit = 20,
  });

  Future<NutritionGatewayResult<FoodWithDetails>> lookupBarcode(String barcode);
}
