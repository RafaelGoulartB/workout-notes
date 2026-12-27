import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/utils/body_tracker_utils.dart';
import 'package:workout_notes/widgets/body_tracker/body_tracker_badges.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// A single measurement entry in the history list.
class BodyMeasurementCard extends StatelessWidget {
  final Map<String, dynamic> measurement;
  final MeasureType type;
  final double? delta;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const BodyMeasurementCard({
    super.key,
    required this.measurement,
    required this.type,
    required this.delta,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final date = measurement['date'] as String? ?? '';
    final comment = measurement['comment'] as String?;
    final timeOfDay = measurement['time_of_day'] as String?;
    final isFasted = (measurement['is_fasted'] as int?) == 1;
    final side = measurement['side'] as String?;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: AppSectionCard(
        margin: const EdgeInsets.all(4),
        radius: 12,
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onLongPress: onLongPress,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                // Date column
                SizedBox(
                  width: 48,
                  child: Column(
                    children: [
                      Text(
                        DateFormat.d(
                          Intl.defaultLocale,
                        ).format(DateTime.parse(date)),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                        ),
                      ),
                      Text(
                        DateFormat.MMM(
                          Intl.defaultLocale,
                        ).format(DateTime.parse(date)),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Value + metadata
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            formatMeasurementValue(measurement, type),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (side != null && type.isBilateral)
                            SideBadge(side: side),
                          if (timeOfDay != null && timeOfDay.isNotEmpty)
                            TimeOfDayBadge(tod: timeOfDay),
                          if (isFasted) const FastedBadge(),
                        ],
                      ),
                      if (comment != null && comment.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          comment,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant.withAlpha(
                              180,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),

                // Delta badge
                if (delta != null && delta != 0) ...[
                  MeasurementDelta(
                    delta: delta!,
                    typeId: type.id,
                    style: MeasurementDeltaStyle.history,
                  ),
                  const SizedBox(width: 4),
                ],

                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(100),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
