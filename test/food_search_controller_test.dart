import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/models/nutrition/food_lookup.dart';
import 'package:workout_notes/models/nutrition/nutrition_values.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/food_search_controller.dart';
import 'package:workout_notes/services/open_food_facts_gateway.dart';

import 'support/sql_capture.dart';
import 'support/test_db.dart';

class _DelayedSearch extends NutritionRepository {
  final pending = <String, Completer<List<FoodWithDetails>>>{};

  @override
  Future<List<FoodWithDetails>> searchLocalFoods(
    String query, {
    int limit = 30,
  }) => (pending[query] = Completer()).future;
}

void main() {
  test('extracts digits from a barcode or a product URL and rejects text', () {
    expect(
      FoodSearchController.extractProductCode(' 789-1234 5678 '),
      '78912345678',
    );
    expect(
      FoodSearchController.extractProductCode(
        'https://world.openfoodfacts.org/product/3017620422003/nutella2',
      ),
      '3017620422003',
    );
    expect(FoodSearchController.extractProductCode('hello'), isNull);
  });

  group('query handling', () {
    late FoodSearchController controller;
    late int requests;

    setUp(() {
      requests = 0;
      controller = FoodSearchController(
        gateway: OpenFoodFactsGateway(
          client: MockClient((request) async {
            requests++;
            return http.Response('''{"products": [
            {"code": "123", "product_name": "Oats", "serving_quantity_g": 50}
          ]}''', 200);
          }),
        ),
        repository: NutritionRepository(),
        date: '2026-03-11',
      );
    });

    tearDown(() => controller.dispose());

    test(
      'typing resets the filter and short queries never reach the provider',
      () async {
        await controller.setFilter(FoodSearchFilter.favorites);
        controller.onQueryChanged('a');
        await controller.searchRemote(' a ');
        expect(controller.activeFilter, FoodSearchFilter.all);
        expect(controller.showQueryTooShort, isTrue);
        expect(controller.isSearchingRemote, isFalse);
        expect(controller.localResults, isEmpty);
        expect(requests, 0);
        controller.onQueryChanged('');
        expect(controller.showQueryTooShort, isFalse);
        expect(controller.query, isEmpty);
      },
    );

    testWidgets(
      'clearing cancels pending reads and late errors cannot clear newer results',
      (tester) async {
        final repo = _DelayedSearch();
        final search = FoodSearchController(
          gateway: controller.gateway,
          repository: repo,
        );
        addTearDown(search.dispose);
        const debounce = Duration(milliseconds: 250);
        search.onQueryChanged('rice');
        search.onQueryChanged('');
        await tester.pump(debounce);
        expect(repo.pending, isEmpty);
        search.onQueryChanged('tea');
        await tester.pump(debounce);
        search.onQueryChanged('milk');
        await tester.pump(debounce);
        final milk = Food(
          id: '1',
          source: FoodSource.manual,
          externalId: '1',
          name: 'Milk',
          searchName: 'milk',
          fetchedAt: DateTime(2026),
        );
        repo.pending['milk']!.complete([
          FoodWithDetails(food: milk, variants: const [], servings: const {}),
        ]);
        await tester.pump();
        repo.pending['tea']!.completeError(StateError('stale'));
        await tester.pump();
        expect(search.localResults.single.food, milk);
      },
    );

    test(
      'a cached product appears once and a barcode scan reuses its serving',
      () async {
        await installTestDb();
        addTearDown(uninstallTestDb);
        await controller.setFilter(FoodSearchFilter.myFoods);
        controller.onQueryChanged(' oats ');
        await controller.searchRemote(' oats ');
        final local = controller.localResults.single;
        expect(controller.remoteResults, isEmpty);
        final scan = await controller.lookupScannedCode('123');
        expect(requests, 1);
        expect(scan.kind, BarcodeLookupKind.found);
        expect(scan.selection!.food.id, local.food.id);
        expect(scan.selection!.servings.single.gramsEquivalent, 50);
        controller.onQueryChanged('');
        await controller.setFilter(FoodSearchFilter.myFoods);
        expect(
          controller.emptyQuerySections.allFoods.single.food.id,
          local.food.id,
        );
      },
    );

    test('a failed write restores the favorite flag immediately', () async {
      final db = await installTestDb();
      addTearDown(uninstallTestDb);
      await controller.repository.createManualFood(
        name: 'Oats',
        referenceAmount: 100,
        referenceUnit: 'g',
        referenceValues: const NutritionValues(calories: 350),
      );
      await controller.loadSuggestions();
      await db.execute('''
        CREATE TRIGGER reject_favorite BEFORE UPDATE OF is_favorite ON foods
        BEGIN SELECT RAISE(ABORT, 'write failed'); END
      ''');
      final recent = controller.emptyQuerySections.recents.single;
      final write = controller.toggleFavorite(recent);
      expect(
        controller.emptyQuerySections.recents.single.food.isFavorite,
        isTrue,
      );
      await write;
      expect(
        controller.emptyQuerySections.recents.single.food.isFavorite,
        isFalse,
      );
    });

    test(
      'library and recipes load once on demand, even for empty lists',
      () async {
        final (_, sql) = await installCountingTestDb(seedMealTypes: true);
        addTearDown(uninstallTestDb);
        await controller.loadSuggestions();
        expect(sql.reads, 3, reason: 'favorites, recents and meal types');
        expect(controller.emptyQuerySections.savedMeals, isNull);
        sql.clear();
        final library = controller.setFilter(FoodSearchFilter.myFoods);
        expect(controller.suggestionsLoading, isTrue);
        final recipes = controller.setFilter(FoodSearchFilter.meals);
        await controller.setFilter(FoodSearchFilter.favorites);
        expect(controller.suggestionsLoading, isFalse);
        await Future.wait([
          library,
          recipes,
          controller.setFilter(FoodSearchFilter.myFoods),
        ]);
        expect(controller.activeFilter, FoodSearchFilter.myFoods);
        expect(controller.emptyQuerySections.savedMeals, isNull);
        await controller.setFilter(FoodSearchFilter.meals);
        expect(controller.emptyQuerySections.savedMeals, isEmpty);
        expect(controller.emptyQuerySections.hasSuggestions, isFalse);
        expect(
          sql.statements,
          unorderedEquals(['query foods', 'query saved_meals']),
        );
      },
    );
  });
}
