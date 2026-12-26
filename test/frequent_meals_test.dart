import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/food_lookup.dart';
import 'package:workout_notes/models/nutrition/food_serving.dart';
import 'package:workout_notes/models/nutrition/frequent_meal.dart';
import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/models/nutrition/nutrition_values.dart';
import 'package:workout_notes/models/nutrition/saved_meal_item_draft.dart';
import 'package:workout_notes/repositories/frequent_meals.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/nutrition_day_detail_screen.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/nutrition_conversion.dart';

import 'support/sql_capture.dart';
import 'support/test_db.dart';

void main() {
  final repo = DatabaseHelper.instance.nutritionRepo;
  final target = DateTime(2026, 9, 21);
  String date(int ago) => dateKey(addDays(target, -ago));
  late SqlLog sql;
  late FoodWithDetails oats, yogurt, fruit;

  Future<FoodWithDetails> create(String name, double kcal) async {
    final food = await repo.createManualFood(
      name: name,
      referenceUnit: 'g',
      referenceAmount: 100,
      referenceValues: NutritionValues(
        calories: kcal,
        proteinG: 4,
        sodiumMg: 10,
        vitaminCMg: 5,
      ),
    );
    return (await repo.getFoodWithDetails(food.id))!;
  }

  Future<MealLogItem> log(
    int ago,
    FoodWithDetails food, {
    double amount = 100,
    String type = 'breakfast',
  }) => repo.addMealLogItem(
    date: date(ago),
    mealType: type,
    food: food.food,
    variant: food.variants.first,
    conversion: NutritionConversion(
      quantity: amount,
      unit: 'g',
      referenceAmount: 100,
      referenceUnit: 'g',
    ),
  );

  setUp(() async {
    (_, sql) = await installCountingTestDb(seedMealTypes: true);
    oats = await create('Oats', 380);
    yogurt = await create('Yogurt', 60);
    fruit = await create('Banana', 90);
  });
  tearDown(uninstallTestDb);

  test(
    'six months of multi-meal history rank by days then recency, bounded per type',
    () async {
      for (var ago = -1; ago <= 185; ago++) {
        // Three months of each breakfast, plus a different custom meal.
        await log(ago, oats, amount: 30 + ago.toDouble());
        await log(ago, ago.isEven ? yogurt : fruit);
        await log(ago, yogurt, type: 'pre-run');
        if (ago % 3 == 0) await log(ago, fruit, type: 'pre-run');
      }
      await log(1, oats, amount: 10);
      sql.clear();
      final history = await repo.getFrequentMeals(date(0));
      expect(sql.reads, 2);
      expect(sql.writes, 0);
      final meals = history['breakfast']!;
      expect(meals.map((m) => m.days), [90, 90]);
      expect(meals.first.lastDate, addDays(target, -1));
      expect(meals.first.items.map((i) => i.quantity), [31, 100, 10]);
      expect(meals.last.lastDate, addDays(target, -2));
      expect(history['pre-run']!.single.days, 60);
      expect(history['pre-run']!.single.items.first.foodId, yogurt.food.id);
    },
  );

  test(
    'caps suggestions and rejects malformed snapshots without blocking other meals',
    () async {
      for (var i = 1; i <= 7; i++) {
        final topping = await create('Fruit $i', 65);
        for (final ago in [i, i + 7]) {
          await log(ago, oats);
          await log(ago, topping);
        }
      }
      final list = (await repo.getFrequentMeals(date(0)))['breakfast']!;
      expect(list, hasLength(5));
      expect(list.last.lastDate, addDays(target, -5));
      await (await repo.db).update(
        'meal_log_items',
        {'nutrition_snapshot_json': 'invalid'},
        where: 'id = ?',
        whereArgs: [list.first.items.first.id],
      );
      final refreshed = (await repo.getFrequentMeals(date(0)))['breakfast']!;
      expect(refreshed.first.lastDate, addDays(target, -2));
    },
  );

  test(
    'changes in order and quantity match, variants and single-food logs stay separate',
    () async {
      final other = oats.variants.first.copyWith(id: 'other', label: 'Instant');
      await repo.upsertFoodWithDetails(food: oats.food, variants: [other]);
      for (final ago in [12, 95, 180]) {
        await log(ago, yogurt);
        await log(ago, oats);
      }
      for (final ago in [2, 4]) {
        await log(ago, fruit);
        await log(ago, yogurt);
      }
      await log(9, oats, amount: 47);
      await log(9, yogurt);
      await log(
        1,
        FoodWithDetails(food: oats.food, variants: [other], servings: const {}),
      );
      await log(1, yogurt);
      for (final ago in [3, 5]) {
        await log(ago, fruit);
        await log(ago, fruit);
      }
      final list = (await repo.getFrequentMeals(date(0)))['breakfast']!;
      expect(list.map((m) => m.days), [4, 2]);
      expect(list.first.items.first.quantity, 47);
      expect(list.first.items.first.foodVariantId, oats.variants.first.id);
      expect(list.last.lastDate, addDays(target, -2));
    },
  );

  test(
    'saved recipes learn from logged ingredients, deletion never teaches a subset or partially writes',
    () async {
      final ingredients = [
        await log(3, oats),
        await log(3, yogurt),
        await log(3, fruit),
      ];
      final saved = await repo.saveSavedMeal(
        name: 'Bowl',
        items: ingredients.map(SavedMealItemDraft.fromMealLogItem).toList(),
      );
      await repo.addSavedMealToDate(
        date: date(2),
        mealType: 'breakfast',
        savedMealId: saved.id,
      );
      await repo.deleteSavedMeal(saved.id);
      final meal = (await repo.getFrequentMeals(date(0)))['breakfast']!.single;
      expect(meal.days, 2);
      await repo.deleteManualFood(fruit.food.id);
      expect(await repo.getFrequentMeals(date(0)), isEmpty);
      await expectLater(
        repo.copyItemsToMeal(
          date: date(0),
          mealType: 'breakfast',
          items: meal.items,
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(await repo.getDayMeals(date(0)), isEmpty);
    },
  );

  test(
    'resizing preserves snapshot and all known and unknown nutrients',
    () async {
      final original = await log(1, oats, amount: 50);
      final resized = FrequentMeal.resize(original, 12.5);
      expect(resized.snapshot.quantity, 12.5);
      expect(resized.values.calories, 47.5);
      expect(resized.values.sodiumMg, 1.25);
      expect(resized.values.vitaminCMg, 0.625);
      expect(resized.values.carbsG, isNull);
      expect(resized.values.toMap(), resized.snapshot.consumed.toMap());
      expect(original.snapshot.quantity, 50);
      for (final invalid in [double.nan, double.infinity, -1.0, 0.0]) {
        expect(
          () => FrequentMeal.resize(original, invalid),
          throwsA(isA<NutritionConversionException>()),
        );
      }
    },
  );

  test(
    'a catalog edit never changes the weight or nutrients of a historical serving',
    () async {
      final variant = oats.variants.first;
      for (final ago in [2, 4]) {
        await repo.addMealLogItem(
          date: date(ago),
          mealType: 'breakfast',
          food: oats.food,
          variant: variant,
          conversion: NutritionConversion(
            quantity: 2,
            unit: 'serving',
            referenceAmount: 100,
            referenceUnit: 'g',
            serving: FoodServing(
              id: 'scoop',
              foodVariantId: variant.id,
              label: 'Scoop',
              unit: 'serving',
              gramsEquivalent: 25,
            ),
          ),
        );
        await log(ago, yogurt);
      }
      await repo.updateManualFood(
        foodId: oats.food.id,
        name: 'New label',
        referenceAmount: 100,
        referenceUnit: 'g',
        referenceValues: const NutritionValues(calories: 320),
      );
      final meal = (await repo.getFrequentMeals(date(0)))['breakfast']!.single;
      final portion = FrequentMeal.resize(meal.items.first, 1.5);
      expect(portion.foodNameSnapshot, 'Oats');
      expect(portion.unit, 'serving');
      expect(portion.snapshot.gramsEquivalent, 25);
      expect(portion.values.calories, 142.5);
    },
  );

  testWidgets(
    'narrow diary previews edits, supports cancellation and appends only confirmed items',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        for (final ago in [2, 6]) {
          await log(ago, oats);
          await log(ago, yogurt);
        }
        await log(0, fruit);
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: NutritionDayDetailScreen(initialDate: target),
          ),
        );
      });
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 50 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(finder, findsOneWidget);
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      final shortcut = find.byKey(
        const Key('nutrition-diary-frequent-breakfast'),
      );
      await waitFor(shortcut);
      await tap(shortcut);
      await tap(find.text('2 days'));
      expect(find.text('Existing items will be kept.'), findsOneWidget);
      expect(find.text('440 kcal'), findsOneWidget);
      final confirm = find.byKey(const Key('frequent-confirm'));
      await tester.enterText(find.byType(TextFormField).first, '0');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.text('2 days'));
      await tap(find.text('Yogurt'));
      await tap(find.text('Oats'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tap(find.text('Oats'));
      await tester.enterText(find.byType(TextFormField).first, '12,5');
      await tester.pump();
      expect(find.text('48 kcal'), findsNWidgets(2));
      await tester.runAsync(() async {
        expect((await repo.getDayMeals(date(0))).single.items, hasLength(1));
      });
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await waitFor(shortcut);
      await tester.runAsync(() async {
        final result = (await repo.getDayMeals(date(0))).single;
        expect(result.log.mealType, 'breakfast');
        expect(result.items.map((i) => i.foodNameSnapshot), ['Banana', 'Oats']);
        expect(result.items.last.quantity, 12.5);
        expect(result.items.last.snapshot.consumed.calories, 47.5);
        expect(
          (await repo.getDayMeals(date(2))).single.items.first.quantity,
          100,
        );
      });
    },
  );
}
