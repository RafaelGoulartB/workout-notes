import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:workout_notes/models/sleep_entry.dart';

/// Sleep metrics for the nights in a chart or review. Missing measurements
/// do not contribute to their corresponding averages.
class SleepStats {
  final List<SleepEntry> nights;

  SleepStats(this.nights);

  late final double? averageMinutes = nights.isEmpty
      ? null
      : nights.map((n) => n.effectiveSleepMinutes).average;

  late final double? efficiency = _averageEfficiency();

  double? _averageEfficiency() {
    final values = nights.map((n) => n.efficiency).nonNulls;
    return values.isEmpty ? null : values.average;
  }

  late final timedNights = nights
      .where((n) => n.bedtimeMinutes != null && n.wakeTimeMinutes != null)
      .toList();

  /// Mean deviation of both clock times from their circular centers.
  /// At three hours of average drift the consistency score reaches zero.
  late final double? regularity = _regularity();

  double? _regularity() {
    if (timedNights.length < 2) return null;
    double deviation(int Function(SleepEntry) select) {
      final times = timedNights.map(select);
      final center = circularMeanMinutes(times).round() % 1440;
      return times
          .map((value) => circularDistanceMinutes(value, center))
          .average;
    }

    final bedtime = deviation((n) => n.bedtimeMinutes!);
    final wake = deviation((n) => n.wakeTimeMinutes!);
    return (100 * (1 - (bedtime + wake) / 360)).clamp(0, 100);
  }
}

/// Mean clock time in minutes. 23:50 and 00:10 average to midnight.
double circularMeanMinutes(Iterable<num> times) {
  var sinSum = 0.0;
  var cosSum = 0.0;
  for (final minutes in times) {
    final angle = minutes / 1440 * 2 * math.pi;
    sinSum += math.sin(angle);
    cosSum += math.cos(angle);
  }
  var angle = math.atan2(sinSum, cosSum);
  if (angle < 0) angle += 2 * math.pi;
  return angle / (2 * math.pi) * 1440;
}

double circularDistanceMinutes(num first, num second) {
  final direct = (first - second).abs();
  return math.min(direct, 1440 - direct).toDouble();
}
