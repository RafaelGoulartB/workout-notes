import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/screens/body/body_tracker_screen.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/body_tracker_utils.dart';
import 'package:workout_notes/utils/progress_helpers.dart';
import 'package:workout_notes/widgets/progress/activity_chart.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Displays body measurement section: summary grid, composition chart,
/// weight-vs-volume chart, and link to body tracker.
class BodySectionCharts extends StatelessWidget {
  final List<Map<String, dynamic>> bodySummary;
  final List<Map<String, dynamic>> bodyComposition;

  const BodySectionCharts({
    super.key,
    required this.bodySummary,
    required this.bodyComposition,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final titleStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600);
    final weighIns = bodyComposition.where((row) {
      final weight = row['weight'] as num?;
      return weight != null && weight.isFinite && weight > 0;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bodySummary.isNotEmpty) ...[
          _BodySummaryGrid(bodySummary),
          const SizedBox(height: 16),
        ],
        if (weighIns.length >= 2) ...[
          Text(loc.progressBodyComposition, style: titleStyle),
          const SizedBox(height: 6),
          _BodyChart(weighIns),
          const SizedBox(height: 16),
        ],
        if (weighIns.isNotEmpty) ...[
          Text(loc.progressBodyWeightVsVolume, style: titleStyle),
          const SizedBox(height: 6),
          _BodyChart(weighIns, showVolume: true),
        ],
        const SizedBox(height: 12),
        _BodyTrackerLink(),
      ],
    );
  }
}

class _BodySummaryGrid extends StatelessWidget {
  final List<Map<String, dynamic>> summary;
  const _BodySummaryGrid(this.summary);

  static final _types = kBodyMeasureTypes
      .where(
        (type) => const {
          'weight',
          'bodyFat',
          'waist',
          'chest',
          'arm',
          'hip',
        }.contains(type.id),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byType = {for (final row in summary) row['type']: row};
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 90,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: _types.length,
      itemBuilder: (context, i) {
        final type = _types[i];
        final row = byType[type.id];
        final current = row?['value'] as num?;
        final previous = row?['previous_value'] as num?;
        var label = AppNumberFormat.decimalOrDash(current, 1, fallback: '--');
        if (current != null &&
            previous != null &&
            previous > 0 &&
            current != previous) {
          final delta = current - previous;
          final unit = row?['unit'] ?? type.unit;
          label +=
              ' ${delta > 0 ? '+' : ''}${AppNumberFormat.decimal(delta, 1)}$unit';
        }
        return Card(
          elevation: 0,
          color: type.color.withAlpha(12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: type.color.withAlpha(40)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(type.icon, size: 16, color: type.color),
                const SizedBox(height: 4),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: current == null
                            ? theme.colorScheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                  ),
                ),
                Text(
                  typeName(type.id, context),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 10,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Use one ordered list for the lines, legend and tooltips. Optional
/// measurements can be missing on any date, including the first weigh-in.
class _BodyChart extends StatelessWidget {
  final List<Map<String, dynamic>> data;
  final bool showVolume;

  const _BodyChart(this.data, {this.showVolume = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();
    final shortDate = DateFormat.Md(locale);
    final longDate = DateFormat.yMd(locale);
    String dateAt(int index, DateFormat format) {
      final raw = data[index]['date'] as String? ?? '';
      final date = DateTime.tryParse(raw);
      return date == null ? raw : format.format(date);
    }

    final series = <({String name, String unit, LineChartBarData line})>[];
    var peak = 0.0;
    void addSeries(
      String key,
      String name,
      String unit,
      Color color, {
      List<int>? dash,
    }) {
      final points = <FlSpot>[];
      final volume = key == 'volume';
      for (final (index, row) in data.indexed) {
        final value = (row[key] as num?)?.toDouble();
        if (value == null ||
            !value.isFinite ||
            value < 0 ||
            (value == 0 && !volume)) {
          continue;
        }
        points.add(FlSpot(index.toDouble(), value));
        if (value > peak) peak = value;
      }
      if (points.isEmpty || (volume && points.every((p) => p.y == 0))) return;
      final weight = key == 'weight';
      series.add((
        name: name,
        unit: unit,
        line: LineChartBarData(
          spots: points,
          isCurved: true,
          preventCurveOverShooting: true,
          color: color,
          barWidth: weight ? 3 : 2,
          dashArray: dash,
          dotData: FlDotData(
            show: weight || volume || points.length == 1,
            getDotPainter: (spot, percent, bar, index) =>
                FlDotCirclePainter(radius: weight ? 4 : 3, color: color),
          ),
        ),
      ));
    }

    addSeries(
      'weight',
      showVolume ? loc.progressBodyWeight : loc.bodyTrackerWeight,
      loc.workoutDetailKg,
      Colors.indigo,
    );
    if (showVolume) {
      addSeries('volume', loc.commonVolume, '', Colors.teal, dash: [6, 3]);
    } else {
      addSeries(
        'bodyFat',
        loc.bodyTrackerBodyFat,
        '%',
        Colors.orange,
        dash: [6, 3],
      );
      addSeries('waist', loc.bodyTrackerWaist, 'cm', Colors.teal, dash: [3, 3]);
      addSeries('chest', loc.bodyTrackerChest, 'cm', Colors.blue, dash: [8, 3]);
    }

    LineTooltipItem tooltip(LineBarSpot spot) {
      final metric = series[spot.barIndex];
      final value = metric.unit.isEmpty
          ? formatVolume(spot.y)
          : '${AppNumberFormat.decimal(spot.y, 1)}${metric.unit}';
      return LineTooltipItem(
        '${dateAt(spot.x.toInt(), longDate)}\n${metric.name}: $value',
        ActivityChartStyle.tooltip(theme),
      );
    }

    final interval = niceInterval(peak, lines: 4);
    return AppSectionCard(
      margin: const EdgeInsets.all(4),
      radius: 12,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final metric in series)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 8, color: metric.line.color),
                    const SizedBox(width: 4),
                    Text(metric.name, style: const TextStyle(fontSize: 10)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: showVolume ? 180 : ActivityChartStyle.height,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: peak * 1.15,
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: interval,
                ),
                titlesData: ActivityChartStyle.noSideTitles.copyWith(
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      interval: interval,
                      getTitlesWidget: (value, _) => Text(
                        formatVolume(value),
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 8),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 20,
                      interval: 1,
                      getTitlesWidget: (value, _) {
                        final index = value.toInt();
                        if (value != index ||
                            !ActivityChartStyle.showBucketTick(
                              index,
                              data.length,
                            )) {
                          return const SizedBox.shrink();
                        }
                        return Text(
                          dateAt(index, shortDate),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 8,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                lineBarsData: [for (final metric in series) metric.line],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipItems: (spots) => spots.map(tooltip).toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Card linking to the Body Tracker full screen.
class _BodyTrackerLink extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    return AppSectionCard(
      margin: const EdgeInsets.all(4),
      radius: 12,
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const BodyTrackerScreen()),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.indigo.withAlpha(20),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.accessibility_new,
                  size: 20,
                  color: Colors.indigo,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.progressBodyMeasurements,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      loc.progressBodyMeasurementsSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
