import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/services/open_food_facts_gateway.dart';

OpenFoodFactsGateway _gateway(
  Object body, {
  void Function(Uri)? onRequest,
  int status = 200,
}) => OpenFoodFactsGateway(
  client: MockClient((request) async {
    onRequest?.call(request.url);
    return http.Response(
      body is String ? body : jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }),
);

void main() {
  test(
    'search requests localized products and maps all nutrients per 100 g',
    () async {
      late Uri url;
      final gateway = _gateway({
        'products': [
          {
            'code': '7891234567890',
            'product_name_pt_br': 'Arroz integral',
            'product_name_en': 'Brown rice',
            'brands': 'Tio João',
            'url': 'https://world.openfoodfacts.org/product/7891234567890',
            'nutriments': {
              'energy-kcal_100g': 350,
              'proteins_100g': 7.2,
              'carbohydrates_100g': 77,
              'fat_100g': 2.4,
              'saturated-fat_100g': 0.6,
              'monounsaturated-fat_100g': 0.8,
              'polyunsaturated-fat_100g': 0.7,
              'trans-fat_100g': 0.1,
              'fiber_100g': 4,
              'sugars_100g': 0.5,
              'sodium_100g': 0.3,
              'potassium_100g': 0.42,
              'calcium_100g': 0.12,
              'iron_100g': 0.0025,
              'magnesium_100g': 0.019,
              'zinc_100g': 0.004,
              'vitamin-a_100g': 0.00009,
              'vitamin-c_100g': 0.018,
              'vitamin-d_100g': 0.0000025,
              'vitamin-b12_100g': 0.0000006,
            },
            'serving_quantity_g': 50,
            'serving_size': '1/2 xícara (50 g)',
          },
        ],
      }, onRequest: (uri) => url = uri);
      final result = await gateway.search('arroz integral', limit: 5);
      expect(url.path, '/cgi/search.pl');
      expect(url.queryParameters['search_terms'], 'arroz integral');
      expect(url.queryParameters['json'], '1');
      expect(url.queryParameters['lc'], 'pt');
      expect(url.queryParameters['cc'], 'br');
      expect(url.queryParameters['page_size'], '5');
      expect(url.queryParameters['fields'], contains('nutriments'));
      expect(result.ok, isTrue);
      expect(result.data, hasLength(1));
      final row = result.data!.first;
      expect(row.food.name, 'Arroz integral');
      expect(row.food.source, FoodSource.openFoodFacts);
      expect(row.food.externalId, '7891234567890');
      expect(row.food.barcode, '7891234567890');
      expect(row.food.brand, 'Tio João');
      expect(row.food.sourceUrl, contains('7891234567890'));
      final variant = row.primaryVariant!;
      expect(variant.foodId, row.food.id);
      expect(variant.referenceAmount, 100);
      expect(variant.referenceUnit, 'g');
      expect(variant.values.calories, 350);
      expect(variant.values.proteinG, 7.2);
      expect(variant.values.carbsG, 77);
      expect(variant.values.fatG, 2.4);
      expect(variant.values.saturatedFatG, 0.6);
      expect(variant.values.monounsaturatedFatG, 0.8);
      expect(variant.values.polyunsaturatedFatG, 0.7);
      expect(variant.values.transFatG, 0.1);
      expect(variant.values.fiberG, 4);
      expect(variant.values.sugarsG, 0.5);
      // OFF reports sodium per 100 g in grams; the model stores mg.
      expect(variant.values.sodiumMg, 300);
      expect(variant.values.potassiumMg, 420);
      expect(variant.values.calciumMg, 120);
      expect(variant.values.ironMg, 2.5);
      expect(variant.values.magnesiumMg, 19);
      expect(variant.values.zincMg, 4);
      expect(variant.values.vitaminAUg, closeTo(90, 0.001));
      expect(variant.values.vitaminCMg, 18);
      expect(variant.values.vitaminDUg, closeTo(2.5, 0.001));
      expect(variant.values.vitaminB12Ug, closeTo(0.6, 0.001));
      expect(variant.isEstimated, isFalse);
      final serving = row.servings[variant.id]!.single;
      expect(serving.foodVariantId, variant.id);
      expect(serving.gramsEquivalent, 50);
      expect(serving.label, '1/2 xícara (50 g)');
    },
  );

  test(
    'product-scoped keys remain compatible with cached diary entries',
    () async {
      final gateway = _gateway({
        'products': [
          for (final code in ['111', '222'])
            {
              'code': code,
              'product_name': 'Produto $code',
              'serving_quantity_g': 30,
            },
        ],
      });
      final rows = (await gateway.search('produto')).data!;
      expect(rows.map((row) => row.food.externalId), ['111', '222']);
      for (final row in rows) {
        final code = row.food.externalId;
        final variantId = 'open_food_facts::$code::variant::off_${code}_100g';
        expect(row.primaryVariant!.id, variantId);
        expect(
          row.servings[variantId]!.single.id,
          'open_food_facts::$code::serving_0::off_${code}_serving',
        );
      }
    },
  );

  test(
    'keeps valid results, falls back to English and converts kJ to kcal',
    () async {
      final result = await _gateway({
        'products': [
          null,
          {'code': '2'},
          {'product_name': 'Sem código'},
          {'code': '1', 'product_name': 'Válido'},
          {
            'code': '3',
            'product_name_pt_br': ' ',
            'product_name_en': 'Greek yogurt',
            'nutriments': {
              'energy_100g': '209.2',
              'fat_100g': -1,
              'sodium_100g': 'NaN',
            },
            'serving_quantity_g': 0,
          },
        ],
      }).search('yogurt');
      expect(result.data!.map((row) => row.food.name), [
        'Válido',
        'Greek yogurt',
      ]);
      final yogurt = result.data!.last;
      final values = yogurt.primaryVariant!.values;
      expect(values.calories, closeTo(50, 0.01));
      expect(values.fatG, isNull);
      expect(values.sodiumMg, isNull);
      expect(yogurt.servings, isEmpty);
    },
  );

  test(
    'barcode lookup uses the product endpoint and the same food mapping',
    () async {
      late Uri url;
      final product = await _gateway({
        'status': 1,
        'product': {
          'code': '7891234567890',
          'product_name': 'Leite integral',
          'nutriments': {'proteins_100g': 3.2},
        },
      }, onRequest: (uri) => url = uri).lookupBarcode(' 7891234567890 ');
      expect(url.path, '/api/v2/product/7891234567890.json');
      expect(product.ok, isTrue);
      expect(product.data!.food.name, 'Leite integral');
      expect(product.data!.primaryVariant!.values.proteinG, 3.2);
    },
  );

  test('distinguishes an unknown barcode from a broken response', () async {
    final missing = await _gateway({'status': 0}).lookupBarcode('999');
    expect(missing.ok, isFalse);
    expect(missing.error?.code, 'not_found');
    final invalid = await _gateway({
      'status': 1,
      'product': {'code': '999'},
    }).lookupBarcode('999');
    expect(invalid.error?.code, 'malformed_response');
  });

  test('maps HTTP and decoding errors to the gateway contract', () async {
    for (final (status, code) in const [
      (429, 'rate_limited'),
      (503, 'rate_limited'),
      (404, 'not_found'),
      (500, 'http_error'),
      (200, 'malformed_response'),
    ]) {
      final result = await _gateway('not json', status: status).search('rice');
      expect(result.error?.code, code, reason: 'HTTP $status');
    }
  });

  test('reports network failures separately', () async {
    final gateway = OpenFoodFactsGateway(
      client: MockClient((request) async {
        throw http.ClientException('connection refused', request.url);
      }),
    );
    expect((await gateway.search('rice')).error?.code, 'network');
  });
}
