import 'package:flutter/material.dart';
import 'package:workout_notes/utils/strength_week_analytics.dart';
import 'package:workout_notes/widgets/progress/period_bar_chart.dart';

/// Bars per weekly (or monthly) bucket in the same style as the running
/// charts: the last bar (the period in progress) is highlighted, a dashed
/// line marks the [average] whose legend is [averageLabel], and a touch shows
/// the [tooltipLines] of the bucket. Buckets without a value draw no bar.
class StrengthBucketBarChart extends StatelessWidget {
  final List<StrengthTrendBucket> buckets;
  final String emptyLabel;
  final String unit;

  /// Height of a bar in chart units (tonnes, workouts, minutes...).
  final double Function(StrengthTrendBucket bucket) valueOf;
  final List<String> Function(StrengthTrendBucket bucket) tooltipLines;
  final double? average;
  final String? averageLabel;

  /// Smallest gridline step (1 for whole workouts).
  final double minStep;

  const StrengthBucketBarChart({
    super.key,
    required this.buckets,
    required this.emptyLabel,
    required this.unit,
    required this.valueOf,
    required this.tooltipLines,
    this.average,
    this.averageLabel,
    this.minStep = 0,
  });

  @override
  Widget build(BuildContext context) {
    final labels = PeriodLabels.of(context);
    return PeriodBarChart(
      items: buckets,
      emptyLabel: emptyLabel,
      unit: unit,
      scale: (maximum) => BarScale.strength(maximum, minStep: minStep),
      valueOf: valueOf,
      labelOf: (b) => labels.label(b.start, monthly: b.isMonthly),
      tooltipOf: (b) => [
        labels.heading(b.start, monthly: b.isMonthly),
        ...tooltipLines(b),
      ].join('\n'),
      average: average,
      averageLabel: averageLabel,
    );
  }
}
