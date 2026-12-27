import 'package:flutter/foundation.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/meal_type.dart';
import 'package:workout_notes/models/nutrition/nutrition_goal.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/services/effective_nutrition_goal_service.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/nutrition_goal_suggest.dart';

enum NutritionMacro { protein, carbs, fat }

extension NutritionObjectiveLabel on NutritionObjective {
  String label(AppLocalizations loc) => switch (this) {
    NutritionObjective.cut => loc.nutritionSuggestObjectiveCut,
    NutritionObjective.maintenance => loc.nutritionSuggestObjectiveMaintenance,
    NutritionObjective.bulk => loc.nutritionSuggestObjectiveBulk,
  };
}

/// State and persistence of the nutrition settings screen: the stored daily
/// goal (TDEE + adjustment + macros), the plan override that may replace it,
/// and the meal-type catalog. Methods that write throw on failure; the screen
/// decides how to report it.
class NutritionSettingsController extends ChangeNotifier {
  NutritionSettingsController({required this.repository});

  final NutritionRepository repository;

  bool _isLoading = true;
  bool _loadFailed = false;
  NutritionGoal? _current;
  EffectiveNutritionGoal _effective = const EffectiveNutritionGoal();
  List<MealTypeDefinition> _mealTypes = const [];
  bool _disposed = false;

  bool get isLoading => _isLoading;
  bool get loadFailed => _loadFailed;
  NutritionGoal? get current => _current;
  EffectiveNutritionGoal get effective => _effective;
  List<MealTypeDefinition> get mealTypes => _mealTypes;

  Future<void> load() async {
    if (_loadFailed) {
      _loadFailed = false;
      _isLoading = true;
      notifyListeners();
    }
    try {
      final (goal, types) = await (
        repository.getActiveGoal(),
        repository.getMealTypes(),
      ).wait;
      final effective = await EffectiveNutritionGoalService.applyPlan(
        goal,
        date: DateTime.now(),
      );
      if (_disposed) return;
      _current = goal;
      _mealTypes = types;
      _effective = effective;
      _isLoading = false;
      notifyListeners();
    } catch (error, stack) {
      debugPrint(
        'Nutrition settings failed to load: ${error.runtimeType}\n$stack',
      );
      if (_disposed) return;
      _isLoading = false;
      _loadFailed = true;
      notifyListeners();
    }
  }

  /// Editing a single macro leaves the other manually entered values alone.
  Future<void> saveMacro(NutritionMacro macro, double? value) async {
    final current = _current;
    final goal = await repository.saveGoal(
      calories: current?.calories,
      proteinG: macro == NutritionMacro.protein ? value : current?.proteinG,
      carbsG: macro == NutritionMacro.carbs ? value : current?.carbsG,
      fatG: macro == NutritionMacro.fat ? value : current?.fatG,
      tdee: current?.tdee,
      adjustmentKind: current?.adjustmentKind,
      adjustmentPercent: current?.adjustmentPercent,
    );
    _setCurrent(goal);
  }

  Future<void> updateTdee(double? value) => _saveTdeeGoal(
    tdee: value,
    adjustmentKind: _current == null
        ? NutritionObjective.maintenance.name
        : _current?.adjustmentKind,
    adjustmentPercent: _current == null ? 0 : _current?.adjustmentPercent,
  );

  Future<void> updateAdjustment(double percent) => _saveTdeeGoal(
    tdee: _current?.tdee,
    adjustmentKind: NutritionObjective.fromPercent(percent).name,
    adjustmentPercent: percent,
  );

  /// The profile estimates maintenance. Keep any user-selected adjustment.
  Future<void> applySuggestion(
    NutritionGoalSuggestion suggestion,
    Map<String, String> profile,
  ) => _saveTdeeGoal(
    tdee: suggestion.tdee,
    adjustmentKind:
        _current?.adjustmentKind ?? NutritionObjective.maintenance.name,
    adjustmentPercent: _current?.adjustmentPercent ?? 0,
    suggestion: suggestion,
    profile: profile,
  );

  /// Carbohydrates always absorb the energy left by protein and fat, so a TDEE
  /// or adjustment change re-derives them to keep the macro split consistent
  /// with the goal. Falls back to [carbsG] when the goal cannot be computed.
  static double? resolveCarbs({
    required double? tdee,
    required double? adjustmentPercent,
    required double? proteinG,
    required double? fatG,
    required double? carbsG,
  }) {
    final calories = NutritionGoal.adjustedCalories(tdee, adjustmentPercent);
    return (calories != null && proteinG != null && fatG != null)
        ? remainingCarbs(calories, proteinG, fatG)
        : carbsG;
  }

  Future<void> _saveTdeeGoal({
    required double? tdee,
    required String? adjustmentKind,
    required double? adjustmentPercent,
    NutritionGoalSuggestion? suggestion,
    Map<String, String>? profile,
  }) async {
    final proteinG = suggestion?.proteinG ?? _current?.proteinG;
    final fatG = suggestion?.fatG ?? _current?.fatG;
    final goal = await repository.saveGoal(
      tdee: tdee,
      adjustmentKind: adjustmentKind,
      adjustmentPercent: adjustmentPercent,
      proteinG: proteinG,
      carbsG: resolveCarbs(
        tdee: tdee,
        adjustmentPercent: adjustmentPercent,
        proteinG: proteinG,
        fatG: fatG,
        carbsG: suggestion?.carbsG ?? _current?.carbsG,
      ),
      fatG: fatG,
      profile: profile,
    );
    _setCurrent(goal);
  }

  Future<void> clearGoal() async {
    await repository.clearActiveGoal();
    _setCurrent(null);
  }

  void _setCurrent(NutritionGoal? goal) {
    if (_disposed) return;
    _current = goal;
    notifyListeners();
  }

  Future<void> _loadMealTypes() async {
    final types = await repository.getMealTypes();
    if (_disposed) return;
    _mealTypes = types;
    notifyListeners();
  }

  Future<void> addMealType(String name) async {
    await repository.createMealType(name);
    await _loadMealTypes();
  }

  Future<void> renameMealType(MealTypeDefinition type, String name) async {
    await repository.renameMealType(type.id, name);
    await _loadMealTypes();
  }

  Future<void> deleteMealType(MealTypeDefinition type) async {
    await repository.deleteMealType(type.id);
    await _loadMealTypes();
  }

  /// Moves [type] by [delta] positions, updating the list optimistically and
  /// reloading it if persisting the order fails.
  Future<void> moveMealType(MealTypeDefinition type, int delta) async {
    final index = _mealTypes.indexWhere((t) => t.id == type.id);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= _mealTypes.length) return;
    final reordered = [..._mealTypes];
    final item = reordered.removeAt(index);
    reordered.insert(target, item);
    _mealTypes = reordered;
    notifyListeners();
    try {
      await repository.reorderMealTypes([for (final t in reordered) t.id]);
    } catch (_) {
      await _loadMealTypes();
    }
  }

  static String formatPercent(double percent) {
    if (percent == 0) return '0%';
    final sign = percent > 0 ? '+' : '';
    return '$sign${AppNumberFormat.exact(percent)}%';
  }

  static NutritionObjective parseAdjustmentKind(String? raw) {
    return NutritionObjective.values.firstWhere(
      (o) => o.name == raw,
      orElse: () => NutritionObjective.maintenance,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
