import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/daily_nutrition_summary.dart';
import 'package:workout_notes/models/nutrition/frequent_meal.dart';
import 'package:workout_notes/models/nutrition/meal_log.dart';
import 'package:workout_notes/models/nutrition/meal_log_with_items.dart';
import 'package:workout_notes/models/nutrition/meal_type.dart';
import 'package:workout_notes/repositories/frequent_meals.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';

/// The dashboard and the detailed diary share the same set of meals.
class DiaryDay {
  final DailyNutritionSummary summary;
  final List<DiarySection> sections;
  final Map<String, MealLogWithItems> previous;

  const DiaryDay._(this.summary, this.sections, this.previous);
  static const empty = DiaryDay._(DailyNutritionSummary.empty, [], {});

  int get itemCount =>
      sections.fold(0, (sum, section) => sum + section.meal.items.length);

  static Future<DiaryDay> load(
    NutritionRepository repository,
    String date,
  ) async {
    final (summary, types, meals, previous, frequent) = await (
      repository.getDailySummary(date),
      repository.getMealTypes(),
      repository.getDayMeals(date),
      repository.getPreviousMeals(date),
      repository.getFrequentMeals(date),
    ).wait;
    // There is at most one log per (date, type). Consume configured types in
    // catalog order, then keep the remaining history under its stored name.
    final byType = {for (final meal in meals) meal.log.mealType: meal};
    DiarySection section(MealLogWithItems meal, [MealTypeDefinition? type]) =>
        DiarySection(
          meal: meal,
          type: type,
          previous: previous[meal.log.mealType],
          frequent: frequent[meal.log.mealType],
        );
    return DiaryDay._(summary, [
      for (final type in types)
        section(
          byType.remove(type.key) ??
              MealLogWithItems(
                log: MealLog(
                  id: '',
                  date: date,
                  mealType: type.key,
                  createdAt: type.createdAt,
                ),
                items: const [],
              ),
          type,
        ),
      for (final meal in byType.values) section(meal),
    ], previous);
  }
}

class DiarySection {
  final MealLogWithItems meal;
  final MealTypeDefinition? type;
  final MealLogWithItems? previous;
  final List<FrequentMeal>? frequent;

  const DiarySection({
    required this.meal,
    required this.type,
    required this.previous,
    required this.frequent,
  });

  String title(AppLocalizations loc) =>
      type?.displayName(loc) ?? meal.log.displayName(loc);
}
