import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/models/nutrition/food_serving.dart';
import 'package:workout_notes/models/nutrition/food_variant.dart';
import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/models/nutrition/nutrition_selection.dart';
import 'package:workout_notes/models/nutrition/nutrition_values.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/food_quantity_sheet.dart';
import 'package:workout_notes/utils/app_locale.dart';
import 'package:workout_notes/utils/nutrition_conversion.dart';

import 'support/test_db.dart';

final _food = Food(
  id: 'yogurt',
  source: FoodSource.manual,
  externalId: 'yogurt',
  name: 'Iogurte natural',
  searchName: 'iogurte natural',
  fetchedAt: DateTime(2026),
);
const _variant = FoodVariant(
  id: 'plain',
  foodId: 'yogurt',
  referenceAmount: 100,
  referenceUnit: 'g',
  values: NutritionValues(calories: 60, proteinG: 5, carbsG: 6, fatG: 2),
);
const _pot = FoodServing(
  id: 'pot',
  foodVariantId: 'plain',
  label: 'Pote',
  unit: 'serving',
  gramsEquivalent: 160,
);
final _cup = _pot.copyWith(id: 'cup', label: 'Xícara', gramsEquivalent: 200.0);
final _servings = [_cup, _pot];

void main() {
  late Database db;
  final repo = NutritionRepository();
  setUp(() async {
    db = await installTestDb();
    await repo.upsertFoodWithDetails(
      food: _food,
      variants: [
        _variant,
        _variant.copyWith(id: 'other'),
      ],
      servings: {_variant.id: _servings},
    );
  });
  tearDown(uninstallTestDb);

  Future<MealLogItem> log(
    double amount, {
    FoodVariant variant = _variant,
    FoodServing? serving,
    String? unit,
  }) => repo.addMealLogItem(
    date: '2026-02-17',
    mealType: 'breakfast',
    food: _food,
    variant: variant,
    conversion: NutritionConversion(
      quantity: amount,
      unit: unit ?? (serving == null ? variant.referenceUnit : 'serving'),
      referenceAmount: variant.referenceAmount,
      referenceUnit: variant.referenceUnit,
      serving: serving,
    ),
  );

  Future<List<NutritionConversion>> recent({
    FoodVariant variant = _variant,
    List<FoodServing>? servings,
  }) =>
      repo.getRecentPortions(variant: variant, servings: servings ?? _servings);

  test(
    'three distinct latest valid portions for the exact food and variant',
    () async {
      expect(await recent(), isEmpty);
      await log(50);
      await log(80);
      await log(1, serving: _pot);
      await log(1, serving: _cup);
      final last = await log(80, unit: 'gramas');
      await log(999, variant: _variant.copyWith(id: 'other'));
      final batch = db.batch();
      for (var i = 0; i < 35; i++) {
        batch.insert('meal_log_items', {...last.toMap(), 'id': 'copy-$i'});
      }
      for (final raw in ['{', '{}']) {
        batch.insert('meal_log_items', {
          ...last.toMap(),
          'id': raw,
          'nutrition_snapshot_json': raw,
        });
      }
      await batch.commit(noResult: true);

      final portions = await recent();
      expect(portions.map((p) => (p.quantity, p.unit, p.serving)), [
        (80, 'g', null),
        (1, 'serving', _cup),
        (1, 'serving', _pot),
      ]);
      expect(
        await recent(variant: _variant.copyWith(foodId: 'another')),
        isEmpty,
      );
    },
  );

  test(
    'requires one current explicit equivalent and unchanged reference unit',
    () async {
      await log(1.5, serving: _pot);
      expect(await recent(servings: [_cup]), isEmpty);
      expect(
        await recent(
          servings: [
            _pot,
            _pot.copyWith(id: 'duplicate'),
          ],
        ),
        isEmpty,
      );
      expect(
        await recent(variant: _variant.copyWith(referenceUnit: 'ml')),
        isEmpty,
      );
      final replaced = _pot.copyWith(id: 'new');
      final current = _variant.copyWith(
        values: const NutritionValues(calories: 90),
      );
      final portion = (await recent(
        variant: current,
        servings: [replaced],
      )).single;
      expect(portion.serving, same(replaced));
      expect(portion.apply(current.values).calories, 216);
    },
  );

  test('skips label-only conversions and preserves custom units', () async {
    final inferred = _pot.copyWith(label: '160 g', gramsEquivalent: null);
    await log(2, serving: inferred);
    expect(await recent(servings: [inferred]), isEmpty);
    final custom = _variant.copyWith(referenceUnit: 'Fatia');
    final item = await log(1.125, variant: custom);
    final portion = (await recent(variant: custom)).single;
    expect(portion.unit, 'Fatia');
    expect(portion.quantity, 1.125);
    await repo.deleteMealLogItem(item.id);
    expect(await recent(variant: custom), isEmpty);
  });

  test('volume servings require the original millilitre equivalent', () async {
    final variant = _variant.copyWith(referenceUnit: 'ml');
    final glass = _cup.copyWith(gramsEquivalent: null, mlEquivalent: 250.0);
    await log(125, variant: variant);
    await log(0.5, variant: variant, serving: glass);
    final portions = await recent(variant: variant, servings: [glass]);
    expect(portions.map((p) => p.unit), ['serving', 'ml']);
    expect(portions.first.apply(variant.values).calories, 75);
    expect((await recent(variant: variant)).single.quantity, 125);
  });

  Future<void> waitForChips(WidgetTester tester) async {
    for (
      var i = 0;
      i < 100 && find.byType(ChoiceChip).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Widget app(Widget child, {String language = 'en'}) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale(language),
    home: Scaffold(body: child),
  );

  String field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets(
    'only a tap applies history and Save returns the current conversion',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await AppLocale.apply('pt');
        await log(72.125);
        await log(1.5, serving: _pot);
      });
      addTearDown(() => AppLocale.apply('en'));
      NutritionQuantitySelection? selection;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selection = await showFoodQuantitySheet(
                  context: context,
                  food: _food,
                  primaryVariant: _variant.copyWith(
                    values: const NutritionValues(calories: 90),
                  ),
                  servings: _servings,
                );
              },
              child: const Text('Open'),
            ),
          ),
          language: 'pt',
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(field(tester), '100');
      await tester.enterText(find.byType(TextField), '55');
      await waitForChips(tester);
      expect(find.text('Porções recentes'), findsOneWidget);
      expect(field(tester), '55');
      await tester.tap(find.text('72,125 g'));
      await tester.pumpAndSettle();
      expect(field(tester), '72,125');
      await tester.tap(find.text('1,5 × Pote'));
      await tester.pumpAndSettle();
      expect(field(tester), '1,5');
      expect(find.text('216'), findsOneWidget);
      expect(selection, isNull);
      await tester.runAsync(() async {
        expect(await db.query('meal_log_items'), hasLength(2));
      });
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(selection!.conversion.serving, same(_pot));
      expect(selection!.conversion.quantity, 1.5);
      expect(selection!.conversion.unit, 'serving');
    },
  );

  testWidgets(
    'distinguishes equal labels and clears the serving on a gram pick',
    (tester) async {
      final large = _cup.copyWith(label: _pot.label);
      await tester.runAsync(() async {
        await log(80.5);
        await log(1, serving: _pot);
        await log(1, serving: large);
      });
      await tester.pumpWidget(
        app(
          FoodQuantitySheet(
            food: _food,
            primaryVariant: _variant,
            servings: [large, _pot],
          ),
        ),
      );
      await waitForChips(tester);
      expect(find.text('Recent portions'), findsOneWidget);
      expect(find.text('1 × Pote · 200 g'), findsOneWidget);
      await tester.tap(find.text('1 × Pote · 160 g'));
      await tester.pumpAndSettle();
      expect(find.text('96'), findsOneWidget);
      await tester.tap(find.text('80.5 g'));
      await tester.pumpAndSettle();
      expect(find.text('Pote'), findsNothing);
      expect(field(tester), '80.5');
      await tester.enterText(find.byType(TextField), '42');
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .any((chip) => chip.selected),
        isFalse,
      );
    },
  );

  testWidgets('existing entries and saved meal ingredients omit history', (
    tester,
  ) async {
    final item = await tester.runAsync(() => log(45));
    for (final existing in [item, null]) {
      await tester.pumpWidget(
        app(
          FoodQuantitySheet(
            key: ValueKey(existing),
            food: _food,
            primaryVariant: _variant,
            servings: _servings,
            existing: existing,
            showRecentPortions: existing != null,
          ),
        ),
      );
      await tester.runAsync(recent);
      await tester.pumpAndSettle();
      expect(find.text('Recent portions'), findsNothing);
      expect(field(tester), existing == null ? '100' : '45');
    }
  });
}
