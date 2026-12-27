import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/models/nutrition/meal_log_with_items.dart';
import 'package:workout_notes/models/nutrition/nutrition_selection.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/diary_day.dart';
import 'package:workout_notes/screens/nutrition/food_quantity_sheet.dart';
import 'package:workout_notes/screens/nutrition/food_search_screen.dart';
import 'package:workout_notes/screens/nutrition/frequent_meals_screen.dart';
import 'package:workout_notes/screens/nutrition/nutrition_progress_screen.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_screen.dart';
import 'package:workout_notes/screens/nutrition/repeat_meal_sheet.dart';
import 'package:workout_notes/screens/nutrition/saved_meals_screen.dart';
import 'package:workout_notes/services/open_food_facts_gateway.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Screen-specific loading and navigation stay with the dashboard and diary.
/// Item actions use the log's date, even if the screen changes while a route is open.
mixin DiaryActions<T extends StatefulWidget> on State<T> {
  final repository = DatabaseHelper.instance.nutritionRepo;
  bool _saving = false;
  bool get savingDiary => _saving;

  Future<void> reloadDiary();

  Future<void> openAndReload(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await reloadDiary();
  }

  Future<void> openNutritionSettings() =>
      openAndReload(NutritionSettingsScreen(repository: repository));

  Future<void> openSavedMeals() =>
      openAndReload(SavedMealsScreen(repository: repository));

  Future<void> openNutritionProgress() => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => const NutritionProgressScreen()),
  );

  VoidCallback? frequentAction(DiarySection section, String title) {
    final meals = section.frequent;
    if (meals == null) return null;
    return () => openFrequentMeals(
      context,
      meals: meals,
      target: section.meal,
      title: title,
      reload: reloadDiary,
    );
  }

  Future<void> repeatSection(DiarySection section, String title) async {
    final changed = await repeatMeal(
      context,
      source: section.previous,
      target: section.meal,
      title: title,
    );
    if (mounted && changed) await reloadDiary();
  }

  Future<void> addDiaryItem(MealLogWithItems target, String title) async {
    final log = target.log;
    final result = await Navigator.of(context).push<NutritionSelection>(
      MaterialPageRoute(
        builder: (_) => FoodSearchScreen(
          gateway: OpenFoodFactsGateway.instance,
          repository: repository,
          mealType: log.mealType,
          mealName: title,
          date: log.date,
        ),
      ),
    );
    if (!mounted) return;
    final selection = result == null
        ? null
        : await showFoodQuantitySheet(
            context: context,
            food: result.food,
            primaryVariant: result.primaryVariant,
            servings: result.servings,
          );
    if (!mounted) return;
    if (result == null || selection == null) {
      // Saved meals can be logged directly in search, even on cancellation.
      await reloadDiary();
      return;
    }

    final loc = AppLocalizations.of(context)!;
    await changeDiary(() async {
      // Scanned foods can reach the sheet even when the cache write failed.
      final food = await repository.upsertFoodWithDetails(
        food: selection.food,
        variants: [selection.variant],
        servings: {selection.variant.id: selection.availableServings},
      );
      await repository.addMealLogItem(
        date: log.date,
        mealType: result.mealType ?? log.mealType,
        name: result.mealName ?? title,
        food: food,
        variant: selection.variant,
        conversion: selection.conversion,
        availableServings: selection.availableServings,
      );
      return loc.nutritionItemSaved;
    });
  }

  Future<void> editDiaryItem(MealLogItem item) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final details = item.foodId == null
          ? null
          : await repository.getFoodWithDetails(item.foodId!);
      if (!mounted) return;
      if (details == null || details.variants.isEmpty) {
        showAppSnack(context, loc.nutritionItemFoodUnavailable);
        return;
      }
      final variant = details.variants.firstWhere(
        (v) => v.id == item.foodVariantId,
        orElse: () => details.variants.first,
      );
      final selection = await showFoodQuantitySheet(
        context: context,
        food: details.food,
        primaryVariant: variant,
        servings: details.servings[variant.id] ?? const [],
        existing: item,
        onRemove: () => _deleteItem(item),
      );
      if (selection == null || !mounted) return;
      await changeDiary(() async {
        await repository.updateMealLogItem(
          itemId: item.id,
          conversion: selection.conversion,
          variant: selection.variant,
        );
        return loc.nutritionItemUpdated;
      });
    } catch (error, stack) {
      _reportFailure(error, stack);
    }
  }

  Future<void> _deleteItem(MealLogItem item) async {
    if (!mounted) return;
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showConfirmDialog(
      context,
      title: loc.nutritionDeleteItem,
      message: loc.nutritionDeleteItemConfirm,
      confirmLabel: loc.commonDelete,
      cancelLabel: loc.nutritionCancel,
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    await changeDiary(
      () async {
        await repository.deleteMealLogItem(item.id);
        return loc.nutritionItemDeleted;
      },
      undo: SnackBarAction(
        label: loc.nutritionUndo,
        onPressed: () async {
          try {
            await repository.restoreMealLogItem(item);
            if (mounted) await reloadDiary();
          } catch (error, stack) {
            _reportFailure(error, stack);
          }
        },
      ),
    );
  }

  Future<void> changeDiary(
    Future<String> Function() save, {
    SnackBarAction? undo,
  }) async {
    if (_saving || !mounted) return;
    setState(() => _saving = true);
    try {
      final message = await save();
      if (mounted) showAppSnack(context, message, action: undo);
    } catch (error, stack) {
      _reportFailure(error, stack);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        await reloadDiary();
      }
    }
  }

  void _reportFailure(Object error, StackTrace stack) {
    debugPrint('Diary action failed: $error\n$stack');
    if (mounted) {
      showAppSnack(
        context,
        AppLocalizations.of(context)!.commonSomethingWentWrong,
      );
    }
  }
}
