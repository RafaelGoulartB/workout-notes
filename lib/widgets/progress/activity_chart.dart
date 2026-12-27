import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:workout_notes/utils/run_formatters.dart';

/// Shared presentation for running and strength charts.
abstract final class ActivityChartStyle {
  static const double height = 200;
  static const double emptyHeight = 160;

  static Color grid(ColorScheme colors) =>
      colors.outlineVariant.withValues(alpha: 0.35);

  static Color track(ColorScheme colors) =>
      colors.surfaceContainerHighest.withValues(alpha: 0.35);

  static TextStyle? axis(ThemeData theme) => theme.textTheme.labelSmall
      ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

  static TextStyle tooltip(ThemeData theme) => TextStyle(
    color: theme.colorScheme.onSurface,
    fontWeight: FontWeight.w700,
    fontSize: 12,
  );

  static FlLine gridLine(ColorScheme colors) =>
      FlLine(color: grid(colors), strokeWidth: 1);

  static const FlTitlesData noSideTitles = FlTitlesData(
    topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
  );

  static double barWidth(int count) {
    if (count > 26) return 5;
    if (count > 20) return 6;
    if (count > 12) return 9;
    return 14;
  }

  /// Ticks are spaced counting back from the newest bucket, so the most
  /// recent label is always shown and never collides with its neighbour.
  static bool showBucketTick(int index, int length, {int maxTicks = 6}) {
    if (index < 0 || index >= length) return false;
    final step = (length / maxTicks).ceil().clamp(1, length);
    return (length - 1 - index) % step == 0;
  }

  /// Round gridline step (km, minutes...) with roughly four to six lines.
  static double niceInterval(double maxY) {
    if (maxY <= 2) return 0.5;
    if (maxY <= 5) return 1;
    if (maxY <= 10) return 2;
    if (maxY <= 25) return 5;
    if (maxY <= 60) return 10;
    if (maxY <= 120) return 20;
    if (maxY <= 300) return 50;
    return 100;
  }

  static String axisNumber(double value) => RunFormatters.decimal(
    value,
    value >= 10 || value == value.roundToDouble() ? 0 : 1,
  );
}

/// Placeholder shown by a chart with too little data.
class ChartEmpty extends StatelessWidget {
  final String label;

  const ChartEmpty({super.key, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: ActivityChartStyle.emptyHeight,
      child: Center(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Small unit caption drawn above the plot ("km", "min/km", "corridas").
class ChartUnit extends StatelessWidget {
  final String unit;

  const ChartUnit(this.unit, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Text(
        unit,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
