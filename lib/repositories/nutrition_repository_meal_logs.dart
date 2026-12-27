part of 'nutrition_repository.dart';

typedef _MealCopy = ({String mealType, String? name, List<MealLogItem> items});

List<_MealCopy> _copiesOf(Iterable<MealLogWithItems> source) => [
  for (final meal in source)
    if (meal.items.isNotEmpty)
      (mealType: meal.log.mealType, name: meal.log.name, items: meal.items),
];

/// Meal logs and their items: creation, editing, copying and day reads.
extension NutritionRepositoryMealLogs on NutritionRepository {
  /// Returns the [MealLog] for (date, mealType) or creates it lazily.
  /// When a new log is created and [name] is provided it becomes the
  /// section's display name; an existing log is never renamed here.
  Future<MealLog> ensureMealLog({
    required String date,
    required String mealType,
    String? name,
  }) async {
    _validateDate(date);
    final db = await this.db;
    return _ensureMealLogIn(db, date: date, mealType: mealType, name: name);
  }

  /// Same as [ensureMealLog] but runs on an explicit executor so callers
  /// can fold the lookup/insert into their own transaction — a check +
  /// insert outside a transaction can race and violate
  /// `UNIQUE(date, meal_type)`.
  Future<MealLog> _ensureMealLogIn(
    DatabaseExecutor executor, {
    required String date,
    required String mealType,
    String? name,
  }) async {
    final existing = await executor.query(
      'meal_logs',
      where: 'date = ? AND meal_type = ?',
      whereArgs: [date, mealType],
      limit: 1,
    );
    if (existing.isNotEmpty) return MealLog.fromMap(existing.first);
    final log = MealLog(
      id: _uuid.v4(),
      date: date,
      mealType: mealType,
      name: name,
      createdAt: DateTime.now(),
    );
    await executor.insert('meal_logs', log.toMap());
    return log;
  }

  /// Adds a food to a meal, recomputing the consumed nutrition from
  /// the [conversion] provided by the UI. [name] snapshots the meal
  /// type's display name onto a newly created log, so later renames in
  /// the catalog never rewrite past days.
  Future<MealLogItem> addMealLogItem({
    required String date,
    required String mealType,
    required Food food,
    required FoodVariant variant,
    required NutritionConversion conversion,
    List<FoodServing> availableServings = const [],
    String? name,
  }) async {
    _validateDate(date);
    final db = await this.db;
    return db.transaction((txn) async {
      final log = await _ensureMealLogIn(
        txn,
        date: date,
        mealType: mealType,
        name: name,
      );
      final item = _buildMealLogItem(
        log: log,
        food: food,
        variant: variant,
        conversion: conversion,
        availableServings: availableServings,
      );
      await txn.insert('meal_log_items', item.toMap());
      await _touchFoods(txn, [food.id], item.createdAt);
      return item;
    });
  }

  /// Builds the meal-log row (with its nutrition snapshot) for logging
  /// [conversion] of [variant] into [log]. Pure: nothing is written.
  MealLogItem _buildMealLogItem({
    required MealLog log,
    required Food food,
    required FoodVariant variant,
    required NutritionConversion conversion,
    required List<FoodServing> availableServings,
    String? id,
  }) {
    final consumed = conversion.apply(variant.values);
    // The conversion already carries the exact serving chosen in the
    // quantity sheet. Looking it up by the generic `serving` unit is
    // ambiguous when a food defines more than one portion.
    final serving =
        conversion.serving ??
        availableServings.firstWhereOrNull(
          (s) => s.label == conversion.unit || s.unit == conversion.unit,
        );
    final snapshot = NutritionSnapshot(
      version: NutritionSnapshot.currentVersion,
      source: food.source,
      externalId: food.externalId,
      foodName: food.name,
      foodBrand: food.brand,
      variantLabel: variant.label,
      referenceAmount: variant.referenceAmount,
      referenceUnit: variant.referenceUnit,
      quantity: conversion.quantity,
      unit: conversion.unit,
      gramsEquivalent: serving?.gramsEquivalent,
      mlEquivalent: serving?.mlEquivalent,
      consumed: consumed,
      isEstimated: variant.isEstimated,
      hasMissingValues: consumed.hasMissingFields,
    );
    return MealLogItem(
      id: id ?? _uuid.v4(),
      mealLogId: log.id,
      foodId: food.id,
      foodVariantId: variant.id,
      foodNameSnapshot: food.name,
      brandSnapshot: food.brand,
      snapshot: snapshot,
      createdAt: DateTime.now(),
    );
  }

  /// Refresh each distinct food once, respecting SQLite's parameter limit.
  Future<void> _touchFoods(
    DatabaseExecutor executor,
    Iterable<String> foodIds,
    DateTime usedAt,
  ) async {
    final ids = foodIds.where((id) => id.isNotEmpty).toSet();
    for (final chunk in ids.slices(_batchSize)) {
      await executor.rawUpdate(
        'UPDATE foods SET last_used_at = ? '
        'WHERE id IN (${List.filled(chunk.length, '?').join(', ')})',
        [usedAt.toIso8601String(), ...chunk],
      );
    }
  }

  /// Updates the quantity/unit of an existing item, regenerating its
  /// snapshot from the original food/variant.
  Future<MealLogItem> updateMealLogItem({
    required String itemId,
    required NutritionConversion conversion,
    required FoodVariant variant,
  }) async {
    final db = await this.db;
    final rows = await db.query(
      'meal_log_items',
      where: 'id = ?',
      whereArgs: [itemId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const NutritionValidationException('item_not_found');
    }
    final current = MealLogItem.fromMap(rows.first);
    final snapshot = current.snapshot;
    final consumed = conversion.apply(variant.values);
    final newSnapshot = NutritionSnapshot(
      version: NutritionSnapshot.currentVersion,
      source: snapshot.source,
      externalId: snapshot.externalId,
      foodName: snapshot.foodName,
      foodBrand: snapshot.foodBrand,
      variantLabel: snapshot.variantLabel,
      referenceAmount: snapshot.referenceAmount,
      referenceUnit: snapshot.referenceUnit,
      quantity: conversion.quantity,
      unit: conversion.unit,
      gramsEquivalent:
          conversion.serving?.gramsEquivalent ?? snapshot.gramsEquivalent,
      mlEquivalent: conversion.serving?.mlEquivalent ?? snapshot.mlEquivalent,
      consumed: consumed,
      isEstimated: snapshot.isEstimated,
      hasMissingValues: consumed.hasMissingFields,
    );
    final updated = MealLogItem(
      id: current.id,
      mealLogId: current.mealLogId,
      foodId: current.foodId,
      foodVariantId: current.foodVariantId,
      foodNameSnapshot: current.foodNameSnapshot,
      brandSnapshot: current.brandSnapshot,
      snapshot: newSnapshot,
      createdAt: current.createdAt,
    );
    await db.update(
      'meal_log_items',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [itemId],
    );
    return updated;
  }

  /// Deletes a single item from a meal log.
  Future<void> deleteMealLogItem(String itemId) async {
    final db = await this.db;
    await db.delete('meal_log_items', where: 'id = ?', whereArgs: [itemId]);
  }

  /// Re-inserts a previously deleted item with its original id (undo).
  /// The parent meal log is kept by design (deleting an item never
  /// deletes the log), so the foreign key stays valid.
  Future<void> restoreMealLogItem(MealLogItem item) async {
    final db = await this.db;
    await db.insert('meal_log_items', item.toMap());
  }

  /// Empty logs remain after deleting the last food. Skip them so they
  /// never hide an older meal that can actually be repeated.
  Future<Map<String, MealLogWithItems>> getPreviousMeals(
    String beforeDate,
  ) async {
    _validateDate(beforeDate);
    final database = await db;
    final rows = await database.rawQuery(
      '''
      SELECT m.* FROM meal_logs m
      JOIN (
        SELECT meal_type, MAX(date) AS latest
        FROM meal_logs
        WHERE date < ? AND EXISTS (
          SELECT 1 FROM meal_log_items i WHERE i.meal_log_id = meal_logs.id
        )
        GROUP BY meal_type
      ) p ON m.meal_type = p.meal_type AND m.date = p.latest
    ''',
      [beforeDate],
    );
    final meals = await _withItems(
      database,
      rows.map(MealLog.fromMap).toList(),
    );
    return {for (final meal in meals) meal.log.mealType: meal};
  }

  /// Clones [items] into the meal (date, mealType), preserving each
  /// item's snapshot verbatim so past data stays editable and auditable.
  /// New ids are assigned; `created_at` is set to now. [name] is used
  /// only when the target log does not exist yet.
  Future<int> copyItemsToMeal({
    required String date,
    required String mealType,
    required List<MealLogItem> items,
    String? name,
  }) => _copyToDate(date, [
    if (items.isNotEmpty) (mealType: mealType, name: name, items: items),
  ]);

  /// Append the selected snapshots as a single edit. Return the item count.
  Future<int> copyMealsToDate({
    required String date,
    required Iterable<MealLogWithItems> meals,
  }) => _copyToDate(date, _copiesOf(meals));

  Future<int> _copyToDate(String date, List<_MealCopy> meals) async {
    if (meals.isEmpty) return 0;
    _validateDate(date);
    final database = await db;
    await database.transaction((txn) => _copyMealsIn(txn, [date], meals));
    return meals.fold<int>(0, (sum, meal) => sum + meal.items.length);
  }

  /// Replicates every meal with items from [sourceDate] into each distinct
  /// date in [targetDates]. Existing items are preserved and the copied
  /// items are appended, matching [copyItemsToMeal]. All target dates are
  /// handled in one transaction so a partial replication cannot be saved.
  /// Returns the number of target dates that received the day.
  Future<int> replicateDayToDates({
    required String sourceDate,
    required Iterable<String> targetDates,
  }) async {
    _validateDate(sourceDate);
    final dates = <String>{};
    for (final date in targetDates) {
      _validateDate(date);
      if (date != sourceDate) dates.add(date);
    }
    if (dates.isEmpty) return 0;

    final db = await this.db;
    return db.transaction((txn) async {
      final meals = _copiesOf(await _dayMealsIn(txn, sourceDate));
      if (meals.isEmpty) return 0;
      await _copyMealsIn(txn, dates.toList(), meals);
      return dates.length;
    });
  }

  /// Read existing sections once. Each batch holds one day, so copying to
  /// more dates doesn't retain every cloned snapshot until the final write.
  Future<void> _copyMealsIn(
    Transaction txn,
    List<String> dates,
    List<_MealCopy> meals,
  ) async {
    final rows = await _selectIn(txn, 'meal_logs', 'date', dates);
    final existing = {
      for (final row in rows)
        (row['date'] as String, row['meal_type'] as String):
            row['id'] as String,
    };
    final now = DateTime.now();
    final timestamp = now.toIso8601String();
    for (final date in dates) {
      final batch = txn.batch();
      for (final meal in meals) {
        var logId = existing[(date, meal.mealType)];
        if (logId == null) {
          logId = _uuid.v4();
          existing[(date, meal.mealType)] = logId;
          final log = MealLog(
            id: logId,
            date: date,
            mealType: meal.mealType,
            name: meal.name,
            createdAt: DateTime.now(),
          );
          batch.insert('meal_logs', log.toMap());
        }
        for (final item in meal.items) {
          batch.insert('meal_log_items', {
            ...item.toMap(),
            'id': _uuid.v4(),
            'meal_log_id': logId,
            'created_at': timestamp,
          });
        }
      }
      await batch.commit(noResult: true);
    }
    await _touchFoods(
      txn,
      meals.expand((m) => m.items).map((i) => i.foodId).nonNulls,
      now,
    );
  }

  /// Returns all meal logs and their items for the given day, with two
  /// queries however many sections the day has.
  Future<List<MealLogWithItems>> getDayMeals(String date) async {
    _validateDate(date);
    return _dayMealsIn(await db, date);
  }

  Future<List<MealLogWithItems>> _dayMealsIn(
    DatabaseExecutor db,
    String date,
  ) async {
    final logs = (await db.query(
      'meal_logs',
      where: 'date = ?',
      whereArgs: [date],
    )).map(MealLog.fromMap).toList();
    return _withItems(db, logs);
  }

  Future<List<MealLogWithItems>> _withItems(
    DatabaseExecutor db,
    List<MealLog> logs,
  ) async {
    if (logs.isEmpty) return const [];
    final itemRows = await _selectIn(db, 'meal_log_items', 'meal_log_id', [
      for (final log in logs) log.id,
    ], orderBy: 'created_at, rowid');
    final itemsByLog = <String, List<MealLogItem>>{};
    for (final row in itemRows) {
      final item = MealLogItem.fromMap(row);
      itemsByLog.putIfAbsent(item.mealLogId, () => []).add(item);
    }
    final result = [
      for (final log in logs)
        MealLogWithItems(log: log, items: itemsByLog[log.id] ?? const []),
    ];
    // Order by creation so sections appear in the order they were
    // added to the day (custom meal sections have no fixed order).
    result.sort((a, b) {
      final byTime = a.log.createdAt.compareTo(b.log.createdAt);
      if (byTime != 0) return byTime;
      return a.log.id.compareTo(b.log.id);
    });
    return result;
  }

  /// Logs [entries] into the (date, mealType) section on [executor]: the
  /// section is created when missing and every item gets its nutrition
  /// snapshot. [itemIdFor] derives the primary key of the n-th item.
  Future<List<MealLogItem>> addMealLogItemsIn(
    DatabaseExecutor executor, {
    required String date,
    required String mealType,
    String? mealName,
    required List<MealLogEntryDraft> entries,
    String Function(int index)? itemIdFor,
  }) async {
    _validateDate(date);
    final section = await _ensureMealLogIn(
      executor,
      date: date,
      mealType: mealType,
      name: mealName,
    );
    final items = <MealLogItem>[];
    final batch = executor.batch();
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final item = _buildMealLogItem(
        log: section,
        food: entry.food,
        variant: entry.variant,
        conversion: entry.conversion,
        availableServings: entry.servings,
        id: itemIdFor?.call(i),
      );
      batch.insert('meal_log_items', item.toMap());
      items.add(item);
    }
    await batch.commit(noResult: true);
    await _touchFoods(executor, [
      for (final entry in entries) entry.food.id,
    ], DateTime.now());
    return items;
  }
}
