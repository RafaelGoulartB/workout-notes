import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/utils/app_number_format.dart';

/// Row of mini stat cards (min, max, average, total count).
class BodyQuickStats extends StatelessWidget {
  final List<Map<String, dynamic>> measurements;
  final Color typeColor;

  const BodyQuickStats({
    super.key,
    required this.measurements,
    required this.typeColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    if (measurements.isEmpty) return const SizedBox.shrink();
    var minValue = double.infinity;
    var maxValue = double.negativeInfinity;
    var sum = 0.0;
    for (final row in measurements) {
      final value = (row['value'] as num).toDouble();
      if (value < minValue) minValue = value;
      if (value > maxValue) maxValue = value;
      sum += value;
    }
    final statItems = [
      (
        loc.bodyTrackerMin,
        AppNumberFormat.decimal(minValue, 1),
        Icons.trending_down,
        Colors.blueGrey,
      ),
      (
        loc.bodyTrackerMax,
        AppNumberFormat.decimal(maxValue, 1),
        Icons.trending_up,
        typeColor,
      ),
      (
        loc.bodyTrackerAverage,
        AppNumberFormat.decimal(sum / measurements.length, 1),
        Icons.show_chart,
        typeColor.withAlpha(200),
      ),
      (
        loc.bodyTrackerEntries,
        measurements.length.toString(),
        Icons.receipt_long,
        theme.colorScheme.secondary,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: statItems.map((s) {
          final (label, value, icon, color) = s;
          return Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withAlpha(50),
                ),
              ),
              child: Column(
                children: [
                  Icon(icon, size: 14, color: color.withAlpha(200)),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 9,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
