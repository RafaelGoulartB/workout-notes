part of 'nutrition_repository.dart';

extension NutritionRepositoryRecentPortions on NutritionRepository {
  /// Most recently logged first, even when logging for a different diary day.
  /// Read in batches so duplicates and stale servings don't crowd out earlier
  /// choices or require loading an entire food's history into memory.
  Future<List<NutritionConversion>> getRecentPortions({
    required FoodVariant variant,
    required List<FoodServing> servings,
  }) async {
    final database = await db;
    final cursor = await database.queryCursor(
      'meal_log_items',
      columns: ['quantity', 'unit', 'nutrition_snapshot_json'],
      where: 'food_id = ? AND food_variant_id = ? AND quantity > 0',
      whereArgs: [variant.foodId, variant.id],
      orderBy: 'created_at DESC, rowid DESC',
      bufferSize: 32,
    );
    final portions = <NutritionConversion>[];
    final seen = <(double, String, String?)>{};
    try {
      while (portions.length < 3 && await cursor.moveNext()) {
        final portion = _resolvePortion(cursor.current, variant, servings);
        if (portion != null &&
            seen.add((portion.quantity, portion.unit, portion.serving?.id))) {
          portions.add(portion);
        }
      }
    } finally {
      await cursor.close();
    }
    return portions;
  }
}

NutritionConversion? _resolvePortion(
  Map<String, Object?> row,
  FoodVariant variant,
  List<FoodServing> servings,
) {
  final NutritionSnapshot snapshot;
  try {
    snapshot = NutritionSnapshot.decode(
      row['nutrition_snapshot_json'] as String,
    );
  } on FormatException {
    return null;
  } on TypeError {
    // Skip malformed imports without losing older valid portions.
    return null;
  }
  final ref = NutritionConversion.normalizeUnit(variant.referenceUnit);
  final unit = NutritionConversion.normalizeUnit(snapshot.unit);
  if (ref.isEmpty ||
      ref != NutritionConversion.normalizeUnit(snapshot.referenceUnit) ||
      row['quantity'] != snapshot.quantity ||
      row['unit'] != snapshot.unit) {
    return null;
  }

  FoodServing? serving;
  // A per-serving reference can itself be the unit, without a named serving.
  final plainServing =
      ref == 'serving' &&
      servings.isEmpty &&
      snapshot.gramsEquivalent == null &&
      snapshot.mlEquivalent == null;
  if (unit == 'serving' && !plainServing) {
    // Snapshots have no serving id or label. Never infer one from list
    // order or from a label that may have changed since logging.
    final equivalent = switch (ref) {
      'g' => snapshot.gramsEquivalent,
      'ml' => snapshot.mlEquivalent,
      'serving' => snapshot.gramsEquivalent ?? snapshot.mlEquivalent,
      _ => null,
    };
    if (equivalent == null || !equivalent.isFinite || equivalent <= 0) {
      return null;
    }
    serving = servings
        .where(
          (s) =>
              s.foodVariantId == variant.id &&
              s.gramsEquivalent == snapshot.gramsEquivalent &&
              s.mlEquivalent == snapshot.mlEquivalent,
        )
        .singleOrNull;
    if (serving == null) return null;
  } else if (unit != ref) {
    return null;
  }

  final conversion = NutritionConversion(
    quantity: snapshot.quantity,
    unit: switch (unit) {
      'g' || 'ml' || 'unit' || 'serving' => unit,
      _ => variant.referenceUnit.trim(),
    },
    referenceAmount: variant.referenceAmount,
    referenceUnit: variant.referenceUnit,
    serving: serving,
  );
  try {
    conversion.apply(variant.values);
    return conversion;
  } on NutritionConversionException {
    return null;
  }
}
