import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/utils/progress_helpers.dart' show niceInterval;
import 'package:workout_notes/utils/strength_insights_format.dart';
import 'package:workout_notes/widgets/progress/activity_chart.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Format only the labels a chart displays. Each pattern is parsed once.
class PeriodLabels {
  final AppLocalizations _loc;
  final String _locale;

  PeriodLabels.of(BuildContext context)
    : _loc = AppLocalizations.of(context)!,
      _locale = Localizations.localeOf(context).toString();

  late final _month = DateFormat.MMM(_locale);
  late final _day = DateFormat.Md(_locale);
  late final _monthYear = DateFormat.yMMM(_locale);
  late final _weekStart = DateFormat.MMMd(_locale);

  String label(DateTime start, {required bool monthly}) =>
      (monthly ? _month : _day).format(start);

  String heading(DateTime start, {required bool monthly}) => monthly
      ? _monthYear.format(start)
      : _loc.runStatsChartTooltipWeek(_weekStart.format(start));
}

/// The y-axis scale depends on the metric, independently of the bar layout.
class BarScale {
  final double maxY;
  final double interval;
  final double width;
  final String? Function(double) label;

  const BarScale._(this.maxY, this.interval, this.width, this.label);

  factory BarScale.distance(double maximum) {
    final maxY = math.max(1.0, maximum * 1.2);
    return BarScale._(
      maxY,
      ActivityChartStyle.niceInterval(maxY),
      34,
      (v) => v < maxY ? ActivityChartStyle.axisNumber(v) : null,
    );
  }

  factory BarScale.count(double maximum) =>
      BarScale._counts(maximum, 26, (v) => v.toInt().toString());

  factory BarScale.strengthCount(double maximum) =>
      BarScale._counts(maximum, 36, StrengthFormat.axis, hideTop: true);

  factory BarScale._counts(
    double maximum,
    double width,
    String Function(double) format, {
    bool hideTop = false,
  }) {
    final maxY = math.max(3.0, maximum.ceilToDouble() + 1);
    return BarScale._(maxY, maxY > 8 ? 2 : 1, width, (v) {
      if (v != v.roundToDouble() || (hideTop && v >= maxY)) return null;
      return format(v);
    });
  }

  factory BarScale.strengthVolume(double maximum) =>
      BarScale.strength(maximum, width: 36, formatter: StrengthFormat.axis);

  factory BarScale.strength(
    double maximum, {
    double minStep = 0,
    double width = 34,
    String Function(double) formatter = ActivityChartStyle.axisNumber,
  }) {
    final maxY = math.max(maximum * 1.2, minStep * 2);
    return BarScale._(
      maxY,
      niceInterval(maxY, lines: 4, minStep: minStep),
      width,
      (v) => v < maxY ? formatter(v) : null,
    );
  }
}

/// Include empty weeks but exclude the current, unfinished period.
double? averageCompletedPeriods<T>(List<T> items, double Function(T) valueOf) {
  final count = items.length - 1;
  if (count < 1) return null;
  var sum = 0.0;
  for (var i = 0; i < count; i++) {
    sum += valueOf(items[i]);
  }
  return sum / count;
}

/// One bar per week or month. Highlight the current period and draw the
/// average only when it is inside the visible range.
class PeriodBarChart<T> extends StatelessWidget {
  final List<T> items;
  final String unit;
  final String emptyLabel;
  final BarScale Function(double) scale;
  final double Function(T) valueOf;
  final String Function(T) labelOf;
  final String Function(T) tooltipOf;
  final Color? color;
  final double? average;
  final String? averageLabel;

  /// The year overview uses one initial for every month instead of sparse ticks.
  final bool monthInitials;

  const PeriodBarChart({
    super.key,
    required this.items,
    required this.unit,
    required this.emptyLabel,
    required this.scale,
    required this.valueOf,
    required this.labelOf,
    required this.tooltipOf,
    this.color,
    this.average,
    this.averageLabel,
    this.monthInitials = false,
  });

  @override
  Widget build(BuildContext context) {
    final values = items.map(valueOf).toList(growable: false);
    final maximum = values.fold<double>(0, math.max);
    if (maximum <= 0) return ChartEmpty(label: emptyLabel);

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final axis = scale(maximum);
    final barColor = color ?? colors.primary;
    final previous = barColor.withValues(alpha: monthInitials ? 0.55 : 0.5);
    final width = monthInitials
        ? 14.0
        : ActivityChartStyle.barWidth(items.length);
    final avg = average ?? 0;
    final showAverage = avg > 0 && avg < axis.maxY;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChartUnit(unit),
        SizedBox(
          height: ActivityChartStyle.height,
          child: BarChart(
            BarChartData(
              alignment: BarChartAlignment.spaceAround,
              minY: 0,
              maxY: axis.maxY,
              barGroups: [
                for (final (index, value) in values.indexed)
                  BarChartGroupData(
                    x: index,
                    barRods: [
                      BarChartRodData(
                        toY: value,
                        width: width,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(5),
                        ),
                        color: index == values.length - 1 ? barColor : previous,
                        backDrawRodData: BackgroundBarChartRodData(
                          show: true,
                          toY: axis.maxY,
                          color: ActivityChartStyle.track(colors),
                        ),
                      ),
                    ],
                  ),
              ],
              titlesData: _titles(theme, axis),
              gridData: FlGridData(
                drawVerticalLine: false,
                horizontalInterval: axis.interval,
                getDrawingHorizontalLine: (_) =>
                    ActivityChartStyle.gridLine(colors),
              ),
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => colors.surfaceContainerHighest,
                  getTooltipItem: (_, index, _, _) {
                    if (index < 0 || index >= items.length) return null;
                    return BarTooltipItem(
                      tooltipOf(items[index]),
                      ActivityChartStyle.tooltip(theme),
                    );
                  },
                ),
              ),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  if (showAverage)
                    HorizontalLine(
                      y: avg,
                      color: colors.tertiary.withValues(alpha: 0.8),
                      strokeWidth: 1.4,
                      dashArray: const [5, 4],
                    ),
                ],
              ),
            ),
          ),
        ),
        if (showAverage && averageLabel != null) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: AppLegendItem(
              color: colors.tertiary,
              label: averageLabel!,
              dashed: true,
            ),
          ),
        ],
      ],
    );
  }

  FlTitlesData _titles(ThemeData theme, BarScale axis) {
    final style = ActivityChartStyle.axis(theme);
    return FlTitlesData(
      topTitles: ActivityChartStyle.noSideTitles.topTitles,
      rightTitles: ActivityChartStyle.noSideTitles.rightTitles,
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: axis.width,
          interval: axis.interval,
          getTitlesWidget: (value, meta) {
            final text = value > 0 ? axis.label(value) : null;
            if (text == null) return const SizedBox.shrink();
            return SideTitleWidget(
              meta: meta,
              space: 6,
              child: Text(text, style: style),
            );
          },
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: monthInitials ? 24 : 26,
          getTitlesWidget: (value, meta) {
            final index = value.round();
            if (!ActivityChartStyle.showBucketTick(
              index,
              items.length,
              maxTicks: monthInitials ? items.length : 6,
            )) {
              return const SizedBox.shrink();
            }
            final text = Text(labelOf(items[index]), style: style);
            if (monthInitials) {
              return SideTitleWidget(meta: meta, space: 6, child: text);
            }
            return SideTitleWidget(
              meta: meta,
              space: 6,
              fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
              child: text,
            );
          },
        ),
      ),
    );
  }
}
