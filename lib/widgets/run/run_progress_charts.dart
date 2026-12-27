import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/utils/run_progress_analytics.dart';
import 'package:workout_notes/widgets/progress/activity_chart.dart';
import 'package:workout_notes/widgets/progress/period_bar_chart.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Weekly (or monthly) distance bars. The last bar is the period in progress
/// and is highlighted; [averageMeters] draws a dashed reference line whose
/// legend is [averageLabel].
class RunWeeklyDistanceChart extends StatelessWidget {
  final List<RunWeekBucket> buckets;
  final String emptyLabel;
  final double? averageMeters;
  final String? averageLabel;

  const RunWeeklyDistanceChart({
    super.key,
    required this.buckets,
    required this.emptyLabel,
    this.averageMeters,
    this.averageLabel,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final labels = PeriodLabels.of(context);
    return PeriodBarChart(
      items: buckets,
      emptyLabel: emptyLabel,
      unit: loc.runStatsChartUnitKm,
      scale: BarScale.distance,
      valueOf: (b) => b.distanceMeters / 1000,
      labelOf: (b) => labels.label(b.weekStart, monthly: b.isMonthly),
      tooltipOf: (b) => [
        labels.heading(b.weekStart, monthly: b.isMonthly),
        RunFormatters.distanceWithUnit(b.distanceMeters),
        loc.runHomeWeekRunCount(b.runCount),
        if (b.movingTimeSeconds > 0)
          RunFormatters.durationHoursMinutes(b.movingTimeSeconds),
      ].join('\n'),
      average: (averageMeters ?? 0) / 1000,
      averageLabel: averageLabel,
    );
  }
}

/// Pace over time: a real date axis, faster pace higher, a dashed linear
/// trend line and a legend.
class RunPaceTrendChart extends StatelessWidget {
  final List<RunPacePoint> points;
  final String emptyLabel;

  /// Fit of the points in days since the first point; null hides the line.
  final RunLinearFit? trend;

  const RunPaceTrendChart({
    super.key,
    required this.points,
    required this.emptyLabel,
    this.trend,
  });

  /// Pace steps in seconds, chosen so at most ~4 gridlines are drawn.
  static double _nicePaceInterval(double range) {
    const steps = <double>[10, 15, 30, 60, 120, 300, 600];
    for (final step in steps) {
      if (range / step <= 4) return step;
    }
    return (range / 4).ceilToDouble();
  }

  static const _dayMs = 86400000.0;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return ChartEmpty(label: emptyLabel);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loc = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();

    final originMs = points.first.date.millisecondsSinceEpoch.toDouble();
    double xOf(DateTime date) =>
        (date.millisecondsSinceEpoch - originMs) / _dayMs;
    final spanDays = xOf(points.last.date);
    // A single day of history would collapse the axis.
    final maxX = spanDays < 1 ? 1.0 : spanDays;
    final xPad = maxX * 0.03;

    var minPace = points.first.paceSecPerKm;
    var maxPace = points.first.paceSecPerKm;
    for (final p in points) {
      if (p.paceSecPerKm < minPace) minPace = p.paceSecPerKm;
      if (p.paceSecPerKm > maxPace) maxPace = p.paceSecPerKm;
    }
    final fit = trend;
    if (fit != null) {
      for (final x in [0.0, maxX]) {
        final v = fit.at(x);
        if (v < minPace) minPace = v;
        if (v > maxPace) maxPace = v;
      }
    }
    final pad = ((maxPace - minPace) * 0.15).clamp(10.0, 60.0);
    final chartMin = (minPace - pad).clamp(30.0, maxPace);
    final chartMax = maxPace + pad;
    final range = (chartMax - chartMin).abs();
    final paceInterval = _nicePaceInterval(range);
    final edgeGuard = range * 0.08;
    final dateFormat = maxX > 200
        ? DateFormat.yMMM(locale)
        : maxX > 45
        ? DateFormat.MMM(locale)
        : DateFormat.Md(locale);

    final spots = [
      for (final p in points) FlSpot(xOf(p.date), -p.paceSecPerKm),
    ];
    final primary = colors.primary;
    final trendColor = colors.tertiary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ChartUnit('min/km'),
        SizedBox(
          height: ActivityChartStyle.height,
          child: LineChart(
            LineChartData(
              minX: -xPad,
              maxX: maxX + xPad,
              minY: -chartMax,
              maxY: -chartMin,
              clipData: const FlClipData.all(),
              lineTouchData: LineTouchData(
                handleBuiltInTouches: true,
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => colors.surfaceContainerHighest,
                  getTooltipItems: (touched) {
                    return touched.map((t) {
                      if (t.barIndex != 0) return null;
                      final i = t.spotIndex;
                      if (i < 0 || i >= points.length) return null;
                      final p = points[i];
                      return LineTooltipItem(
                        '${DateFormat.yMMMd(locale).format(p.date)}\n'
                        '${RunFormatters.paceWithUnit(p.paceSecPerKm)}\n'
                        '${RunFormatters.distanceWithUnit(p.distanceMeters)}',
                        ActivityChartStyle.tooltip(theme),
                      );
                    }).toList();
                  },
                ),
              ),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: paceInterval,
                getDrawingHorizontalLine: (_) =>
                    ActivityChartStyle.gridLine(colors),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: ActivityChartStyle.noSideTitles.topTitles,
                rightTitles: ActivityChartStyle.noSideTitles.rightTitles,
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    interval: paceInterval,
                    getTitlesWidget: (value, meta) {
                      final pace = -value;
                      if (pace < chartMin + edgeGuard ||
                          pace > chartMax - edgeGuard) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        space: 6,
                        child: Text(
                          RunFormatters.paceShort(pace),
                          style: ActivityChartStyle.axis(theme),
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 26,
                    interval: maxX / 4,
                    getTitlesWidget: (value, meta) {
                      if (value < -0.001 || value > maxX + 0.001) {
                        return const SizedBox.shrink();
                      }
                      final date = points.first.date.add(
                        Duration(minutes: (value * 24 * 60).round()),
                      );
                      return SideTitleWidget(
                        meta: meta,
                        space: 6,
                        fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                        child: Text(
                          dateFormat.format(date),
                          style: ActivityChartStyle.axis(theme),
                        ),
                      );
                    },
                  ),
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: true,
                  curveSmoothness: 0.2,
                  preventCurveOverShooting: true,
                  color: primary,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: points.length <= 24,
                    getDotPainter: (spot, percent, bar, index) =>
                        FlDotCirclePainter(
                          radius: 3.5,
                          color: primary,
                          strokeWidth: 1.5,
                          strokeColor: colors.surface,
                        ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        primary.withValues(alpha: 0.2),
                        primary.withValues(alpha: 0.02),
                      ],
                    ),
                  ),
                ),
                if (fit != null)
                  LineChartBarData(
                    spots: [FlSpot(0, -fit.at(0)), FlSpot(maxX, -fit.at(maxX))],
                    color: trendColor.withValues(alpha: 0.9),
                    barWidth: 1.6,
                    dashArray: const [6, 4],
                    dotData: const FlDotData(show: false),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            AppLegendItem(color: primary, label: loc.runStatsChartRunsLegend),
            if (fit != null)
              AppLegendItem(
                color: trendColor,
                label: loc.runStatsChartTrendLine,
                dashed: true,
              ),
          ],
        ),
      ],
    );
  }
}

/// Weekly (or monthly) run-count bars.
class RunWeeklyFrequencyChart extends StatelessWidget {
  final List<RunWeekBucket> buckets;
  final String emptyLabel;
  final double? averageRuns;
  final String? averageLabel;

  const RunWeeklyFrequencyChart({
    super.key,
    required this.buckets,
    required this.emptyLabel,
    this.averageRuns,
    this.averageLabel,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final labels = PeriodLabels.of(context);
    return PeriodBarChart(
      items: buckets,
      emptyLabel: emptyLabel,
      unit: loc.runStatsChartUnitRuns,
      scale: BarScale.count,
      color: Theme.of(context).colorScheme.secondary,
      valueOf: (b) => b.runCount.toDouble(),
      labelOf: (b) => labels.label(b.weekStart, monthly: b.isMonthly),
      tooltipOf: (b) => [
        labels.heading(b.weekStart, monthly: b.isMonthly),
        loc.runHomeWeekRunCount(b.runCount),
      ].join('\n'),
      average: averageRuns,
      averageLabel: averageLabel,
    );
  }
}
