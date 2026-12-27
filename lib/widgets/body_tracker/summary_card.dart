import 'package:flutter/material.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/body_tracker_utils.dart';
import 'package:workout_notes/widgets/body_tracker/body_sparkline.dart';
import 'package:workout_notes/widgets/body_tracker/body_tracker_badges.dart';

/// Hero card showing the current value, delta, and sparkline.
class BodySummaryCard extends StatelessWidget {
  final MeasureType type;
  final double? value;
  final double? delta;
  final List<Map<String, dynamic>> measurements;
  final Map<String, dynamic>? latestMeasurement;

  const BodySummaryCard({
    super.key,
    required this.type,
    required this.value,
    required this.delta,
    required this.measurements,
    this.latestMeasurement,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MeasurementSummaryFrame(
      type: type,
      trailing: delta == null || delta == 0
          ? null
          : MeasurementDelta(
              delta: delta!,
              typeId: type.id,
              style: MeasurementDeltaStyle.summary,
            ),
      children: [
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  latestMeasurement != null && type.id == 'bloodPressure'
                      ? formatMeasurementValue(latestMeasurement!, type)
                      : (value != null
                            ? AppNumberFormat.decimal(value!, 1)
                            : '--'),
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: -2,
                    fontSize: 42,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  latestMeasurement != null && type.id == 'bloodPressure'
                      ? ''
                      : measurements.firstOrNull?['unit'] as String? ??
                            type.unit,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (measurements.length >= 3) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: BodySparkline(
              measurements: measurements,
              lineColor: type.color,
            ),
          ),
        ],
        if (value != null && measurements.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Icon(
                Icons.access_time,
                size: 12,
                color: theme.colorScheme.onSurfaceVariant.withAlpha(140),
              ),
              const SizedBox(width: 4),
              Text(
                formatDate(measurements.first['date'] as String? ?? ''),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(160),
                  fontSize: 11,
                ),
              ),
              if ((measurements.first['time_of_day'] as String?)?.isNotEmpty ==
                  true) ...[
                const SizedBox(width: 8),
                TimeOfDayBadge(
                  tod: measurements.first['time_of_day'] as String,
                ),
              ],
              if ((measurements.first['is_fasted'] as int?) == 1) ...[
                const SizedBox(width: 8),
                const FastedBadge(),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// Header and container shared by the single and bilateral summaries.
class MeasurementSummaryFrame extends StatelessWidget {
  final MeasureType type;
  final Widget? trailing;
  final List<Widget> children;

  const MeasurementSummaryFrame({
    super.key,
    required this.type,
    this.trailing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: theme.colorScheme.surface,
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withAlpha(80),
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: type.color.withAlpha(20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(type.icon, size: 18, color: type.color),
                ),
                const SizedBox(width: 10),
                Text(
                  typeName(type.id, context),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (trailing != null) ...[const Spacer(), trailing!],
              ],
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}
