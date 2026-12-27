import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/progress_helpers.dart' show niceInterval;
import 'package:workout_notes/widgets/ui/ui.dart';

/// Full-size trend chart for the selected measurement type.
class BodyChartCard extends StatelessWidget {
  final List<Map<String, dynamic>> measurements;
  final MeasureType type;

  const BodyChartCard({
    super.key,
    required this.measurements,
    required this.type,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final bilateral = type.isBilateral;
    final dates = <String>[];
    final first = <FlSpot>[];
    final second = <FlSpot>[];
    var minValue = double.infinity;
    var maxValue = double.negativeInfinity;
    var dayStart = 0;

    // Rows arrive newest first. Share an x coordinate only when both the day
    // and the reading number within that day match across sides.
    for (final row in measurements.reversed) {
      final side = row['side'];
      if (bilateral && side != 'left' && side != 'right') continue;
      final spots = bilateral && side == 'right' ? second : first;
      final date = row['date'] as String? ?? '';
      if (dates.lastOrNull != date) dayStart = dates.length;
      final next = (spots.lastOrNull?.x.toInt() ?? -1) + 1;
      final x = next > dayStart ? next : dayStart;
      if (x == dates.length) dates.add(date);
      final value = (row['value'] as num).toDouble();
      spots.add(FlSpot(x.toDouble(), value));
      if (value < minValue) minValue = value;
      if (value > maxValue) maxValue = value;
    }
    if (dates.isEmpty) return const SizedBox.shrink();
    final range = maxValue - minValue;
    final padding = range == 0 ? 1.0 : range * 0.15;
    final series = [
      if (first.isNotEmpty)
        (
          spots: first,
          color: bilateral ? Colors.blue : type.color,
          prefix: bilateral ? '${loc.bodyTrackerLeft}: ' : '',
        ),
      if (second.isNotEmpty)
        (spots: second, color: Colors.red, prefix: '${loc.bodyTrackerRight}: '),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AppSectionCard(
        margin: const EdgeInsets.all(4),
        padding: const EdgeInsets.fromLTRB(8, 16, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                loc.bodyTrackerTrendLine,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (bilateral) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    _legendDot(Colors.blue, loc.bodyTrackerLeft),
                    const SizedBox(width: 16),
                    _legendDot(Colors.red, loc.bodyTrackerRight),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ] else
              const SizedBox(height: 12),
            SizedBox(
              height: 200,
              child: LineChart(
                LineChartData(
                  minY: minValue - padding,
                  maxY: maxValue + padding,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: niceInterval(range / 4),
                    getDrawingHorizontalLine: (v) => FlLine(
                      color: theme.colorScheme.outlineVariant.withAlpha(40),
                      strokeWidth: 0.5,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        getTitlesWidget: (v, _) => Text(
                          AppNumberFormat.decimal(v, v >= 100 ? 0 : 1),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 9,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: dates.length > 10 ? 2 : 1,
                        getTitlesWidget: (v, _) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= dates.length) {
                            return const SizedBox.shrink();
                          }
                          final d = dates[idx];
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              d.length >= 10 ? d.substring(5) : d,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 9,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    for (final line in series)
                      _line(line.spots, line.color, bilateral: bilateral),
                  ],
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipItems: (spots) => [
                        for (final spot in spots)
                          LineTooltipItem(
                            '${dates[spot.x.toInt()]}\n'
                            '${series[spot.barIndex].prefix}'
                            '${AppNumberFormat.decimal(spot.y, 1)} ${type.unit}',
                            TextStyle(
                              color: theme.colorScheme.onSurface,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  LineChartBarData _line(
    List<FlSpot> spots,
    Color color, {
    required bool bilateral,
  }) => LineChartBarData(
    spots: spots,
    isCurved: true,
    color: color,
    barWidth: 3,
    dotData: FlDotData(
      show: bilateral ? spots.length == 1 : spots.length <= 30,
      getDotPainter: (_, _, _, _) =>
          FlDotCirclePainter(radius: 3, color: color),
    ),
    belowBarData: BarAreaData(
      show: !bilateral,
      gradient: LinearGradient(
        colors: [color.withAlpha(40), color.withAlpha(0)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
    ),
  );

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
