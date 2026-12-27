/// Macros and key micronutrients for a reference amount.
///
/// Nullable fields are intentional: they represent **unknown** values,
/// not zero. A `null` field means the data source did not report a
/// value; a `0` means the value was reported as exactly zero. This
/// distinction is preserved through the database, snapshots and
/// the user interface so the daily summary can flag incomplete
/// information.
class NutritionValues {
  final double? calories;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final double? saturatedFatG;
  final double? monounsaturatedFatG;
  final double? polyunsaturatedFatG;
  final double? transFatG;
  final double? fiberG;
  final double? sugarsG;
  final double? sodiumMg;
  final double? potassiumMg;
  final double? calciumMg;
  final double? ironMg;
  final double? magnesiumMg;
  final double? zincMg;
  final double? vitaminAUg;
  final double? vitaminCMg;
  final double? vitaminDUg;
  final double? vitaminB12Ug;

  const NutritionValues({
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.saturatedFatG,
    this.monounsaturatedFatG,
    this.polyunsaturatedFatG,
    this.transFatG,
    this.fiberG,
    this.sugarsG,
    this.sodiumMg,
    this.potassiumMg,
    this.calciumMg,
    this.ironMg,
    this.magnesiumMg,
    this.zincMg,
    this.vitaminAUg,
    this.vitaminCMg,
    this.vitaminDUg,
    this.vitaminB12Ug,
  });

  /// True when one of the primary calorie/macro fields is missing.
  /// Secondary nutrients are optional and do not make a food incomplete.
  bool get hasMissingFields =>
      calories == null || proteinG == null || carbsG == null || fatG == null;

  /// True when at least one detailed fat value was supplied.
  bool get hasFatBreakdown =>
      saturatedFatG != null ||
      monounsaturatedFatG != null ||
      polyunsaturatedFatG != null ||
      transFatG != null;

  /// All-null instance used when the data source cannot provide any
  /// nutrition values for a food.
  static const empty = NutritionValues();

  Map<String, double?> toMap() => {
    'calories': calories,
    'protein_g': proteinG,
    'carbs_g': carbsG,
    'fat_g': fatG,
    'saturated_fat_g': saturatedFatG,
    'monounsaturated_fat_g': monounsaturatedFatG,
    'polyunsaturated_fat_g': polyunsaturatedFatG,
    'trans_fat_g': transFatG,
    'fiber_g': fiberG,
    'sugars_g': sugarsG,
    'sodium_mg': sodiumMg,
    'potassium_mg': potassiumMg,
    'calcium_mg': calciumMg,
    'iron_mg': ironMg,
    'magnesium_mg': magnesiumMg,
    'zinc_mg': zincMg,
    'vitamin_a_ug': vitaminAUg,
    'vitamin_c_mg': vitaminCMg,
    'vitamin_d_ug': vitaminDUg,
    'vitamin_b12_ug': vitaminB12Ug,
  };

  factory NutritionValues.fromMap(Map<String, dynamic> map) {
    return NutritionValues(
      calories: _toDouble(map['calories']),
      proteinG: _toDouble(map['protein_g']),
      carbsG: _toDouble(map['carbs_g']),
      fatG: _toDouble(map['fat_g']),
      saturatedFatG: _toDouble(map['saturated_fat_g']),
      monounsaturatedFatG: _toDouble(map['monounsaturated_fat_g']),
      polyunsaturatedFatG: _toDouble(map['polyunsaturated_fat_g']),
      transFatG: _toDouble(map['trans_fat_g']),
      fiberG: _toDouble(map['fiber_g']),
      sugarsG: _toDouble(map['sugars_g']),
      sodiumMg: _toDouble(map['sodium_mg']),
      potassiumMg: _toDouble(map['potassium_mg']),
      calciumMg: _toDouble(map['calcium_mg']),
      ironMg: _toDouble(map['iron_mg']),
      magnesiumMg: _toDouble(map['magnesium_mg']),
      zincMg: _toDouble(map['zinc_mg']),
      vitaminAUg: _toDouble(map['vitamin_a_ug']),
      vitaminCMg: _toDouble(map['vitamin_c_mg']),
      vitaminDUg: _toDouble(map['vitamin_d_ug']),
      vitaminB12Ug: _toDouble(map['vitamin_b12_ug']),
    );
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}
