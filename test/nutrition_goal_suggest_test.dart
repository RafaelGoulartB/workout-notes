import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/utils/nutrition_goal_suggest.dart';

NutritionGoalSuggestion suggest({
  double weight = 80,
  double height = 175,
  int age = 30,
  bool isMale = true,
  ActivityLevel activity = ActivityLevel.moderate,
  NutritionMacroRatios? ratios,
}) => suggestNutritionGoal(
  weightKg: weight,
  heightCm: height,
  ageYears: age,
  isMale: isMale,
  activity: activity,
  macroRatios: ratios,
);

void main() {
  test('calculates maintenance and macros before rounding', () {
    final goal = suggest();
    expect(goal.bmr, 1749);
    expect(goal.tdee, 2711);
    expect((goal.proteinG, goal.fatG, goal.carbsG), (144, 80, 354));
    expect(suggest(isMale: false).bmr, goal.bmr - 166);
    expect(suggest(activity: ActivityLevel.sedentary).tdee, 2099);
    expect(suggest(activity: ActivityLevel.active).tdee, 3017);
  });

  test('custom protein and fat leave the remaining energy for carbs', () {
    final goal = suggest(
      ratios: const NutritionMacroRatios(proteinPerKg: 2.1, fatPerKg: 0.7),
    );
    expect((goal.proteinG, goal.fatG, goal.carbsG), (168, 56, 384));
    expect(
      goal.proteinG * 4 + goal.fatG * 9 + goal.carbsG * 4,
      closeTo(goal.tdee, 2),
    );
  });

  test('distinguishes zero carbs from an over-budget split', () {
    NutritionGoalSuggestion split(double proteinPerKg) => suggest(
      height: 176,
      activity: ActivityLevel.sedentary,
      ratios: NutritionMacroRatios(proteinPerKg: proteinPerKg, fatPerKg: 1.025),
    );
    // 342 g protein and 82 g fat exactly account for 2106 kcal.
    final exact = split(4.275);
    expect(exact.carbsG, 0);
    expect(exact.hasMacroEnergyConflict, isFalse);
    final excess = split(4.5);
    expect(excess.carbsG, 0);
    expect(excess.hasMacroEnergyConflict, isTrue);
  });

  test('rejects invalid profiles, energy estimates and macro ratios', () {
    expect(() => suggest(weight: 0), throwsArgumentError);
    expect(() => suggest(height: -10), throwsArgumentError);
    expect(() => suggest(age: 0), throwsArgumentError);
    expect(() => suggest(age: 500), throwsArgumentError);
    expect(() => suggest(weight: double.nan), throwsArgumentError);
    for (final invalid in [0.0, -1.0, double.infinity, double.nan]) {
      expect(
        () => suggest(
          ratios: NutritionMacroRatios(proteinPerKg: invalid, fatPerKg: 1),
        ),
        throwsArgumentError,
      );
      expect(
        () => suggest(
          ratios: NutritionMacroRatios(proteinPerKg: 2, fatPerKg: invalid),
        ),
        throwsArgumentError,
      );
    }
  });

  test('presets and custom adjustments use the sign of the percent', () {
    for (final kind in NutritionObjective.values) {
      expect(NutritionObjective.fromPercent(kind.defaultPercent), kind);
    }
    expect(NutritionObjective.fromPercent(-15), NutritionObjective.cut);
    expect(NutritionObjective.fromPercent(12.5), NutritionObjective.bulk);
  });
}
