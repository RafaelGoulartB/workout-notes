part of 'nutrition_repository.dart';

/// Saved meals (templates): persistence, previews and logging them.
extension NutritionRepositorySavedMeals on NutritionRepository {
  /// Creates a new saved meal or updates the one identified by [id]
  /// (when provided). Items are replaced wholesale — they carry no
  /// history links, mirroring the servings upsert pattern.
  Future<SavedMeal> saveSavedMeal({
    String? id,
    required String name,
    String? mealType,
    double portions = 1,
    List<SavedMealItemDraft> items = const [],
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const NutritionValidationException('saved_meal_name_required');
    }
    if (portions <= 0 || portions.isNaN || portions.isInfinite) {
      throw const NutritionValidationException('saved_meal_portions_invalid');
    }
    final now = DateTime.now();
    final db = await this.db;
    return db.transaction((txn) async {
      Map<String, dynamic>? existingRow;
      if (id != null) {
        final rows = await txn.query(
          'saved_meals',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw const NutritionValidationException('saved_meal_not_found');
        }
        existingRow = rows.first;
      }
      final meal = SavedMeal(
        id: id ?? _uuid.v4(),
        name: trimmed,
        mealType: mealType,
        portions: portions,
        // Preserve the original creation date when editing; only the
        // `updated_at` moves forward.
        createdAt: existingRow == null
            ? now
            : SavedMeal.fromMap(existingRow).createdAt,
        updatedAt: now,
      );
      if (id == null) {
        await txn.insert('saved_meals', meal.toMap());
      } else {
        await txn.update(
          'saved_meals',
          meal.toMap(),
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'saved_meal_items',
          where: 'saved_meal_id = ?',
          whereArgs: [id],
        );
      }
      final batch = txn.batch();
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        batch.insert('saved_meal_items', {
          'id': _uuid.v4(),
          'saved_meal_id': meal.id,
          'food_id': item.foodId,
          'food_variant_id': item.foodVariantId,
          'food_name_snapshot': item.foodNameSnapshot,
          'brand_snapshot': item.brandSnapshot,
          'quantity': item.quantity,
          'unit': item.unit,
          'serving_label': item.servingLabel,
          'serving_grams_equivalent': item.servingGramsEquivalent,
          'serving_ml_equivalent': item.servingMlEquivalent,
          'order_index': i,
        });
      }
      await batch.commit(noResult: true);
      return meal;
    });
  }

  /// Returns a saved meal with its items and live-computed totals, or
  /// null when it does not exist.
  Future<SavedMealWithItems?> getSavedMeal(String id) async =>
      getSavedMealIn(await db, id);

  /// All saved meals, alphabetically, with items and live totals. Items,
  /// variants and servings are loaded in batch for every meal at once.
  Future<List<SavedMealWithItems>> getSavedMeals() async {
    final db = await this.db;
    final rows = await db.query('saved_meals', orderBy: 'name ASC');
    if (rows.isEmpty) return const [];
    final meals = rows.map(SavedMeal.fromMap).toList();
    final itemRows = await _selectIn(db, 'saved_meal_items', 'saved_meal_id', [
      for (final meal in meals) meal.id,
    ], orderBy: 'order_index ASC');
    final itemsByMeal = <String, List<SavedMealItem>>{};
    for (final row in itemRows) {
      final item = SavedMealItem.fromMap(row);
      itemsByMeal.putIfAbsent(item.savedMealId, () => []).add(item);
    }
    final context = await _loadVariantContext(db, [
      for (final item in itemRows)
        if (item['food_variant_id'] != null) item['food_variant_id'] as String,
    ]);
    return [
      for (final meal in meals)
        _savedMealFrom(meal, itemsByMeal[meal.id] ?? const [], context),
    ];
  }

  /// Deletes a saved meal; its items cascade.
  Future<void> deleteSavedMeal(String id) async {
    final db = await this.db;
    await db.delete('saved_meals', where: 'id = ?', whereArgs: [id]);
  }

  /// Logs every ingredient of [savedMealId] into the (date, mealType)
  /// section, scaling quantities by the meal's portion count. [mealName]
  /// snapshots the meal type's display name onto a newly created log.
  /// Returns the number of items added and the number skipped because
  /// their food was deleted from the cache.
  ///
  /// Atomic: foods, variants and servings are resolved in batch first, then
  /// the section and every item are written in one transaction. A write
  /// failure rolls everything back and is rethrown (never counted as
  /// "skipped"), so retrying cannot duplicate ingredients.
  Future<({int added, int skipped})> addSavedMealToDate({
    required String date,
    required String mealType,
    String? mealName,
    required String savedMealId,
  }) async {
    final db = await this.db;
    return db.transaction(
      (txn) => addSavedMealToDateIn(
        txn,
        date: date,
        mealType: mealType,
        mealName: mealName,
        savedMealId: savedMealId,
      ),
    );
  }

  /// [addSavedMealToDate] on an explicit executor, so callers can fold it into
  /// their own transaction. [itemIdFor] derives the primary key of the n-th
  /// logged item (a repeated call then fails instead of duplicating them).
  Future<({int added, int skipped})> addSavedMealToDateIn(
    DatabaseExecutor executor, {
    required String date,
    required String mealType,
    String? mealName,
    required String savedMealId,
    String Function(int index)? itemIdFor,
  }) async {
    _validateDate(date);
    final saved = await _readSavedMeal(executor, savedMealId);
    if (saved == null) {
      throw const NutritionValidationException('saved_meal_not_found');
    }
    final details = await _detailsByFoodId(executor, [
      for (final item in saved.items)
        if (item.foodId != null && item.foodVariantId != null) item.foodId!,
    ]);

    final planned = <MealLogEntryDraft>[];
    var skipped = 0;
    for (final item in saved.items) {
      final food = details[item.foodId];
      if (food == null || item.foodVariantId == null || food.variants.isEmpty) {
        skipped++;
        continue;
      }
      final variants = food.variants;
      final variant = variants.firstWhere(
        (v) => v.id == item.foodVariantId,
        orElse: () => variants.first,
      );
      final servings = food.servings[variant.id] ?? const <FoodServing>[];
      final conversion = _ingredientConversion(
        item,
        variant,
        servings,
        saved.meal.portions,
      );
      try {
        conversion.resolveMultiplier();
      } on NutritionConversionException {
        skipped++;
        continue;
      }
      planned.add((
        food: food.food,
        variant: variant,
        conversion: conversion,
        servings: servings,
      ));
    }

    await addMealLogItemsIn(
      executor,
      date: date,
      mealType: mealType,
      mealName: mealName,
      entries: planned,
      itemIdFor: itemIdFor,
    );
    return (added: planned.length, skipped: skipped);
  }

  /// [getSavedMeal] on an explicit executor.
  Future<SavedMealWithItems?> getSavedMealIn(
    DatabaseExecutor executor,
    String id,
  ) async {
    final saved = await _readSavedMeal(executor, id);
    if (saved == null) return null;
    final context = await _loadVariantContext(executor, [
      for (final item in saved.items) ?item.foodVariantId,
    ]);
    return _savedMealFrom(saved.meal, saved.items, context);
  }

  // Logging needs the ingredients, but already resolves food details in
  // batch. Only readers that display totals need a separate variant lookup.
  Future<({SavedMeal meal, List<SavedMealItem> items})?> _readSavedMeal(
    DatabaseExecutor executor,
    String id,
  ) async {
    final rows = await executor.query(
      'saved_meals',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    final items = await executor.query(
      'saved_meal_items',
      where: 'saved_meal_id = ?',
      whereArgs: [id],
      orderBy: 'order_index ASC',
    );
    return (
      meal: SavedMeal.fromMap(rows.single),
      items: items.map(SavedMealItem.fromMap).toList(),
    );
  }

  SavedMealWithItems _savedMealFrom(
    SavedMeal meal,
    List<SavedMealItem> items,
    _VariantContext context,
  ) {
    final computed = _ingredientTotals(context, items, meal.portions);
    return SavedMealWithItems(
      meal: meal,
      items: items,
      totals: computed.totals,
      consumedByItem: {
        for (final (i, item) in items.indexed) item.id: ?computed.byItem[i],
      },
    );
  }

  /// Variants and servings of [variantIds], two queries in total.
  Future<_VariantContext> _loadVariantContext(
    DatabaseExecutor db,
    List<String> variantIds,
  ) async {
    final ids = variantIds.toSet().toList();
    final rows = await _selectIn(db, 'food_variants', 'id', ids);
    return _VariantContext({
      for (final row in rows) row['id'] as String: FoodVariant.fromMap(row),
    }, await _loadServings(db, ids));
  }

  /// Keep the preview aligned with the draft, even when an ingredient is
  /// missing or its unit no longer converts.
  Future<({NutritionValues? totals, List<NutritionValues?> byItem})>
  previewSavedMealNutrition({
    required List<SavedMealItemDraft> items,
    required double portions,
  }) async {
    final context = await _loadVariantContext(await db, [
      for (final item in items) ?item.foodVariantId,
    ]);
    return _ingredientTotals(context, items, portions);
  }

  ({NutritionValues? totals, List<NutritionValues?> byItem}) _ingredientTotals(
    _VariantContext context,
    List<SavedMealItemDraft> items,
    double portions,
  ) {
    final byItem = List<NutritionValues?>.filled(items.length, null);
    final totals = <String, double>{};
    for (final (i, item) in items.indexed) {
      final variant = context.variants[item.foodVariantId];
      if (variant == null) continue;
      final servings = context.servingsByVariant[variant.id] ?? const [];
      final conversion = _ingredientConversion(
        item,
        variant,
        servings,
        portions,
      );
      try {
        final consumed = conversion.apply(variant.values);
        byItem[i] = consumed;
        // Saved recipes historically sum missing nutrients as zero. Keep
        // the individual unknowns for consumers that need the distinction.
        consumed.toMap().forEach((key, value) {
          totals[key] = (totals[key] ?? 0) + (value ?? 0);
        });
      } on NutritionConversionException {
        // Unusable ingredients are skipped when the recipe is logged too.
      }
    }
    return (
      totals: totals.isEmpty ? null : NutritionValues.fromMap(totals),
      byItem: byItem,
    );
  }
}

NutritionConversion _ingredientConversion(
  SavedMealItemDraft item,
  FoodVariant variant,
  List<FoodServing> servings,
  double portions,
) => NutritionConversion(
  quantity: item.quantity * portions,
  unit: item.unit,
  referenceAmount: variant.referenceAmount,
  referenceUnit: variant.referenceUnit,
  serving: _resolveSavedMealServing(
    servings: servings,
    variantId: variant.id,
    unit: item.unit,
    servingLabel: item.servingLabel,
    gramsEquivalent: item.servingGramsEquivalent,
    mlEquivalent: item.servingMlEquivalent,
  ),
);

/// Resolves the precise serving selected for a saved-meal ingredient.
///
/// New rows carry both a label and an equivalence snapshot. The current
/// library serving wins when its label still exists, keeping saved-meal
/// totals live. The snapshot is the safe fallback when the serving was
/// edited or deleted. Legacy rows are used only when their old unit match
/// identifies exactly one serving; choosing the first of several would
/// silently calculate the wrong calories and macros.
FoodServing? _resolveSavedMealServing({
  required List<FoodServing> servings,
  required String variantId,
  required String unit,
  String? servingLabel,
  double? gramsEquivalent,
  double? mlEquivalent,
}) {
  final normalizedUnit = NutritionConversion.normalizeUnit(unit);
  if (normalizedUnit != 'serving' && normalizedUnit != 'unit') return null;

  if (servingLabel != null && servingLabel.isNotEmpty) {
    final byLabel = servings.where((s) => s.label == servingLabel);
    if (byLabel.isNotEmpty) return byLabel.first;
  }

  if (gramsEquivalent != null || mlEquivalent != null) {
    final byEquivalence = servings.where(
      (s) =>
          _sameNullableDouble(s.gramsEquivalent, gramsEquivalent) &&
          _sameNullableDouble(s.mlEquivalent, mlEquivalent),
    );
    if (byEquivalence.isNotEmpty) return byEquivalence.first;

    return FoodServing(
      id: 'saved-meal-snapshot',
      foodVariantId: variantId,
      label: servingLabel ?? unit,
      unit: unit,
      gramsEquivalent: gramsEquivalent,
      mlEquivalent: mlEquivalent,
    );
  }

  final legacyMatches = servings
      .where((s) => s.label == unit || s.unit == unit)
      .toList();
  if (legacyMatches.length == 1) return legacyMatches.first;
  // Items saved from older meal logs carry only the generic `serving`
  // unit (no label, no equivalence). When the variant defines exactly
  // one portion there is nothing ambiguous to pick.
  return servings.length == 1 ? servings.first : null;
}

bool _sameNullableDouble(double? a, double? b) {
  if (a == null || b == null) return a == b;
  return (a - b).abs() < 0.000001;
}

/// Variants and their servings, loaded together for saved-meal maths.
class _VariantContext {
  final Map<String, FoodVariant> variants;
  final Map<String, List<FoodServing>> servingsByVariant;

  const _VariantContext(this.variants, this.servingsByVariant);
}
