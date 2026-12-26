import 'dart:math' as math;

import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/models/run_activity.dart';
import 'package:workout_notes/models/sleep_entry.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/repositories/run_repository.dart';
import 'package:workout_notes/repositories/sleep_repository.dart';
import 'package:workout_notes/repositories/strength_records_repository.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Two equal Monday-based windows. Only the current week ends before Sunday.
class WeeklyReview {
  final ReviewPeriod current;
  final ReviewPeriod previous;
  WeeklyReview._(this.current, this.previous);

  static Future<WeeklyReview> load(DateTime date, {DateTime? today}) async {
    final now = dayOf(today ?? DateTime.now());
    final monday = mondayOf(date.isAfter(now) ? now : date);
    final count = math.min(7, daysBetween(monday, now) + 1);
    final from = addDays(monday, -7);
    final to = addDays(monday, count - 1);
    final database = DatabaseHelper.instance;
    // Four bounded reads, regardless of how many days have elapsed. Omit the
    // unmatched tail of last week when assigning rows to the two windows.
    final sets = await database.strengthRecordsRepo.loadSets(
      from: from,
      to: to,
      includeUnweighted: true,
      useWorkoutDate: true,
    );
    final runs = await database.runRepo.listActivities(
      activityTypes: RunRepository.runningTypes,
      startedFrom: from,
      startedBefore: addDays(to, 1),
      limit: null,
    );
    final sleep = await database.sleepRepo.getEntries(from: from, to: to);
    final meals = await database.nutritionRepo.dailyEnergyAndProtein(
      startDate: from,
      endDate: to,
    );

    ReviewDay day(DateTime date) {
      final meal = meals[dateKey(date)];
      return ReviewDay(
        date: date,
        sets: sets.where((s) => isSameDay(s.date, date)).toList(),
        runs: runs.where((r) => isSameDay(r.startedAt, date)).toList(),
        sleep: sleep.where((s) => isSameDay(s.date, date)).firstOrNull,
        hasMeals: meal != null,
        calories: meal?.calories,
        protein: meal?.protein,
      );
    }

    ReviewPeriod period(DateTime start) => ReviewPeriod._([
      for (var i = 0; i < count; i++) day(addDays(start, i)),
    ]);
    return WeeklyReview._(period(monday), period(from));
  }

  /// Largest load increase at the same rep count for the same exercise.
  /// Compare the heaviest qualifying set in each window, never a lifetime PR.
  late final LiftGain? liftGain = _liftGain();

  LiftGain? _liftGain() {
    final baseline = <(String, int), double>{};
    for (final set in previous.sets) {
      final key = (set.exerciseId, set.reps);
      if (set.weight > (baseline[key] ?? 0)) baseline[key] = set.weight;
    }
    LiftGain? best;
    for (final set in current.sets) {
      final before = baseline[(set.exerciseId, set.reps)];
      if (before == null || set.reps <= 0) continue;
      if (set.weight - before > (best?.gain ?? 0)) {
        best = LiftGain(set, before);
      }
    }
    return best;
  }
}

class LiftGain {
  final StrengthSetSample set;
  final double previousWeight;
  const LiftGain(this.set, this.previousWeight);
  double get gain => set.weight - previousWeight;
}

class ReviewDay {
  final DateTime date;
  final List<StrengthSetSample> sets;
  final List<RunActivity> runs;
  final SleepEntry? sleep;
  final bool hasMeals;
  final num? calories;
  final num? protein;

  const ReviewDay({
    required this.date,
    required this.sets,
    required this.runs,
    required this.sleep,
    required this.hasMeals,
    required this.calories,
    required this.protein,
  });

  bool get trained => sets.isNotEmpty || runs.isNotEmpty;
  bool get logged => trained || sleep != null || hasMeals;
}

class ReviewPeriod {
  final List<ReviewDay> days;
  ReviewPeriod._(this.days);

  DateTime get start => days.first.date;
  DateTime get end => days.last.date;
  int get trainingDays => days.where((d) => d.trained).length;
  int get loggedDays => days.where((d) => d.logged).length;
  late final sets = days.expand((d) => d.sets).toList();
  late final runs = days.expand((d) => d.runs).toList();
  late final nights = days.map((d) => d.sleep).nonNulls.toList();
  late final timedNights = nights
      .where((n) => n.bedtimeMinutes != null && n.wakeTimeMinutes != null)
      .toList();
  late final calories = days.map((d) => d.calories).nonNulls.toList();
  late final protein = days.map((d) => d.protein).nonNulls.toList();

  int get workouts => sets.map((s) => s.workoutId).toSet().length;
  late final volume = _sum(sets.map((s) => s.volume).where((v) => v > 0));
  late final distance = _sum(
    runs.map((r) => r.distanceMeters).where((v) => v > 0),
  );
  late final runSeconds = _sum(
    runs.map((r) => r.durationSeconds).where((s) => s > 0),
  )?.toInt();
  RunActivity? get longestRun => distance == null
      ? null
      : runs.reduce((a, b) => a.distanceMeters >= b.distanceMeters ? a : b);
  late final sleepMinutes = _mean(nights.map((n) => n.effectiveSleepMinutes));
  late final regularity = SleepRepository.regularityScore(timedNights);
  late final averageCalories = _mean(calories);
  late final averageProtein = _mean(protein);

  static double? _sum(Iterable<num> values) =>
      values.isEmpty ? null : values.fold<double>(0, (sum, v) => sum + v);
  static double? _mean(Iterable<num> values) =>
      values.isEmpty ? null : _sum(values)! / values.length;
}
