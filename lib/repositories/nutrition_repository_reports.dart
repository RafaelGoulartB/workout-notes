part of 'nutrition_repository.dart';

/// Daily summaries and the rows behind the CSV export.
extension NutritionRepositoryReports on NutritionRepository {
  // Use the same fixed columns for diary rows, aggregate queries and export.
  static final _nutrients = NutritionValues.empty.toMap().keys;
  static final _sums = _nutrients
      .map((key) => 'SUM(mli.$key) AS $key')
      .join(', ');
  static final _columns = _nutrients.map((key) => 'mli.$key').join(', ');

  /// Sum known values, but flag a day if even one item lacks a required
  /// nutrient. Fat subtypes are optional. MAX is null for an empty day.
  Future<DailyNutritionSummary> getDailySummary(String date) async {
    _validateDate(date);
    final rows = await (await db).rawQuery(
      '''
      SELECT $_sums,
        MAX(
          mli.calories IS NULL OR mli.protein_g IS NULL OR
          mli.carbs_g IS NULL OR mli.fat_g IS NULL OR
          mli.fiber_g IS NULL OR mli.sugars_g IS NULL OR
          mli.sodium_mg IS NULL OR mli.potassium_mg IS NULL OR
          mli.calcium_mg IS NULL OR mli.iron_mg IS NULL OR
          mli.magnesium_mg IS NULL OR mli.zinc_mg IS NULL OR
          mli.vitamin_a_ug IS NULL OR mli.vitamin_c_mg IS NULL OR
          mli.vitamin_d_ug IS NULL OR mli.vitamin_b12_ug IS NULL
        ) AS incomplete
      FROM meal_log_items mli
      JOIN meal_logs ml ON mli.meal_log_id = ml.id
      WHERE ml.date = ?
      ''',
      [date],
    );
    return DailyNutritionSummary(
      date: date,
      consumed: NutritionValues.fromMap(rows.single),
      hasIncompleteData: rows.single['incomplete'] == 1,
    );
  }

  /// Totals for weekly averages. If any logged item lacks a nutrient,
  /// that day's total for that nutrient is unknown, not a partial sum.
  Future<Map<String, ({num? calories, num? protein})>> dailyEnergyAndProtein({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final rows = await (await db).rawQuery(
      '''
      SELECT ml.date,
        CASE WHEN COUNT(i.calories) = COUNT(*) THEN SUM(i.calories) END AS calories,
        CASE WHEN COUNT(i.protein_g) = COUNT(*) THEN SUM(i.protein_g) END AS protein
      FROM meal_logs ml
      JOIN meal_log_items i ON i.meal_log_id = ml.id
      WHERE ml.date BETWEEN ? AND ?
      GROUP BY ml.date
      ''',
      [dateKey(startDate), dateKey(endDate)],
    );
    return {
      for (final row in rows)
        row['date'] as String: (
          calories: row['calories'] as num?,
          protein: row['protein'] as num?,
        ),
    };
  }

  Future<List<Map<String, dynamic>>> getDailyNutritionHistoryForRange({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await this.db;
    final start = dateKey(startDate);
    final end = dateKey(endDate);
    final rows = await db.rawQuery(
      '''
      SELECT ml.date, $_sums
      FROM meal_log_items mli
      JOIN meal_logs ml ON mli.meal_log_id = ml.id
      WHERE ml.date BETWEEN ? AND ?
      GROUP BY ml.date
      ORDER BY ml.date ASC
      ''',
      [start, end],
    );
    return rows;
  }

  /// Returns the rows used by the CSV export. Each row represents a
  /// single [MealLogItem] and includes the original food source so the
  /// user can filter or audit their data later.
  Future<List<NutritionExportRow>> exportRows({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final db = await this.db;
    final where = <String>['1=1'];
    final args = <Object?>[];
    if (startDate != null) {
      where.add('ml.date >= ?');
      args.add(dateKey(startDate));
    }
    if (endDate != null) {
      where.add('ml.date <= ?');
      args.add(dateKey(endDate));
    }
    final rows = await db.rawQuery('''
      SELECT
        ml.date as date,
        ml.meal_type as meal_type,
        ml.name as meal_name,
        mli.food_name_snapshot as food,
        mli.brand_snapshot as brand,
        mli.quantity as quantity,
        mli.unit as unit,
        $_columns,
        f.source as source,
        mli.nutrition_snapshot_json as snapshot
      FROM meal_log_items mli
      JOIN meal_logs ml ON mli.meal_log_id = ml.id
      LEFT JOIN foods f ON mli.food_id = f.id
      WHERE ${where.join(' AND ')}
      ORDER BY ml.date ASC, ml.meal_type ASC, mli.created_at ASC
      ''', args);
    return rows.map(NutritionExportRow.fromMap).toList();
  }
}
