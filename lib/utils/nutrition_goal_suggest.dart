/// Default adjustments for the goal picker. Custom percentages retain the
/// objective that corresponds to the sign of the adjustment.
enum NutritionObjective {
  cut(-20),
  maintenance(0),
  bulk(10);

  const NutritionObjective(this.defaultPercent);
  final double defaultPercent;

  static NutritionObjective fromPercent(double percent) {
    if (percent < 0) return cut;
    if (percent > 0) return bulk;
    return maintenance;
  }
}

/// Protein and fat targets used to derive the daily macro split.
/// Carbohydrates always absorb the remaining target calories.
class NutritionMacroRatios {
  final double proteinPerKg;
  final double fatPerKg;

  const NutritionMacroRatios({
    required this.proteinPerKg,
    required this.fatPerKg,
  });

  static const NutritionMacroRatios defaults = NutritionMacroRatios(
    proteinPerKg: 1.8,
    fatPerKg: 1.0,
  );
}

/// Physical activity level used to scale the BMR into TDEE.
enum ActivityLevel {
  sedentary(1.2),
  light(1.375),
  moderate(1.55),
  active(1.725),
  veryActive(1.9);

  final double factor;
  const ActivityLevel(this.factor);
}

/// Result of [suggestNutritionGoal]: the daily calorie expenditure
/// (TDEE = maintenance) and the macro split in grams. The suggestion is
/// always maintenance — the deficit/surplus adjustment is a separate
/// concern configured in the nutrition settings.
class NutritionGoalSuggestion {
  final double bmr;
  final double tdee;
  final double proteinG;
  final double carbsG;
  final double fatG;

  const NutritionGoalSuggestion({
    required this.bmr,
    required this.tdee,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  /// Compare the rounded targets shown to the user.
  bool get hasMacroEnergyConflict => proteinG * 4 + fatG * 9 > tdee;
}

/// Carbohydrates absorb any calories left after protein and fat.
double remainingCarbs(double calories, double proteinG, double fatG) =>
    ((calories - proteinG * 4 - fatG * 9) / 4)
        .clamp(0, double.infinity)
        .roundToDouble();

/// Suggests the maintenance daily calories and macros for [weightKg] kg
/// using the Mifflin-St Jeor equation.
///
/// - BMR = 10×weight + 6.25×height − 5×age + adjustment (5 for males,
///   −161 for females).
/// - TDEE = BMR × the activity factor.
/// - Macros: protein and fat follow g/kg ratios; carbohydrates absorb
///   the remaining energy (clamped at ≥ 0).
///
/// Values are rounded to integers. Throws [ArgumentError] for
/// non-positive inputs.
NutritionGoalSuggestion suggestNutritionGoal({
  required double weightKg,
  required double heightCm,
  required int ageYears,
  required bool isMale,
  required ActivityLevel activity,
  NutritionMacroRatios? macroRatios,
}) {
  final ratios = macroRatios ?? NutritionMacroRatios.defaults;
  final bmr =
      10 * weightKg + 6.25 * heightCm - 5 * ageYears + (isMale ? 5 : -161);
  final tdee = bmr * activity.factor;
  final protein = weightKg * ratios.proteinPerKg;
  final fat = weightKg * ratios.fatPerKg;
  for (final value in [weightKg, heightCm, ageYears, tdee, protein, fat]) {
    if (!value.isFinite || value <= 0) {
      throw ArgumentError(
        'Profile, expenditure and macro ratios must be positive and finite',
      );
    }
  }
  return NutritionGoalSuggestion(
    bmr: bmr.roundToDouble(),
    tdee: tdee.roundToDouble(),
    proteinG: protein.roundToDouble(),
    carbsG: remainingCarbs(tdee, protein, fat),
    fatG: fat.roundToDouble(),
  );
}
