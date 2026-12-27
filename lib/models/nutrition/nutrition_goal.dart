/// User-defined nutrition goal. At most one [NutritionGoal] is active
/// at a time. When no goal exists, the daily screen shows the
/// consumption totals and a CTA to configure one — we never invent
/// defaults.
///
/// The aim of the goal is to derive the daily consumption target
/// (calories / protein / carbs / fat) from the user's daily calorie
/// expenditure (TDEE) and a deficit/maintenance/surplus adjustment.
/// The relation is:
///
///   goal = TDEE × factor
///   factor = 1.0 ± adjustmentPercent / 100
///
/// `calories` (and the gram fields) keep representing the *goal*
/// because every existing consumer (dashboard, progress, AI coach,
/// export) reads from there. The TDEE + adjustment values are the
/// user-facing inputs that drive the goal; the goal is recomputed
/// from them whenever the user saves.
class NutritionGoal {
  final String id;
  final double? calories;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;

  /// Daily calories the user spends (TDEE). When set, the goal lives
  /// in [calories] and is recomputed from this field plus the
  /// adjustment when [adjustmentKind] / [adjustmentPercent] change.
  final double? tdee;

  /// One of `cut`, `maintenance`, `bulk`. The factor is derived from
  /// the matching percentage (`-20%`, `0%`, `+10%` by default).
  final String? adjustmentKind;

  /// Percentage applied to TDEE to produce the goal. Positive for
  /// surplus, negative for deficit, zero for maintenance.
  final double? adjustmentPercent;

  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isActive;

  const NutritionGoal({
    required this.id,
    this.calories,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.tdee,
    this.adjustmentKind,
    this.adjustmentPercent,
    required this.createdAt,
    required this.updatedAt,
    this.isActive = true,
  });

  static bool isValidAdjustment(double percent) =>
      percent > -100 && percent < 100;

  /// The consumption target for a TDEE-based goal.
  static double? adjustedCalories(double? tdee, double? percent) =>
      tdee != null && tdee > 0 && percent != null
      ? tdee * (1 + percent / 100)
      : null;

  double? get effectiveCalories =>
      calories ?? adjustedCalories(tdee, adjustmentPercent);

  Map<String, dynamic> toMap() => {
    'id': id,
    'calories': calories,
    'protein_g': proteinG,
    'carbs_g': carbsG,
    'fat_g': fatG,
    'tdee': tdee,
    'adjustment_kind': adjustmentKind,
    'adjustment_percent': adjustmentPercent,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'is_active': isActive ? 1 : 0,
  };

  factory NutritionGoal.fromMap(Map<String, dynamic> map) {
    return NutritionGoal(
      id: map['id'] as String,
      calories: (map['calories'] as num?)?.toDouble(),
      proteinG: (map['protein_g'] as num?)?.toDouble(),
      carbsG: (map['carbs_g'] as num?)?.toDouble(),
      fatG: (map['fat_g'] as num?)?.toDouble(),
      tdee: (map['tdee'] as num?)?.toDouble(),
      adjustmentKind: map['adjustment_kind'] as String?,
      adjustmentPercent: (map['adjustment_percent'] as num?)?.toDouble(),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      isActive: (map['is_active'] as int? ?? 1) == 1,
    );
  }
}
