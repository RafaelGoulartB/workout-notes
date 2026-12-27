import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/body_tracker_utils.dart';
import 'package:workout_notes/widgets/body_tracker/body_tracker_badges.dart';
import 'package:workout_notes/widgets/body_tracker/summary_card.dart';

/// Hero card showing current values for both left and right sides.
class BodyBilateralSummaryCard extends StatelessWidget {
  final MeasureType type;
  final double? leftValue;
  final double? rightValue;
  final double? leftDelta;
  final double? rightDelta;
  final List<Map<String, dynamic>> leftMeasurements;
  final List<Map<String, dynamic>> rightMeasurements;

  const BodyBilateralSummaryCard({
    super.key,
    required this.type,
    required this.leftValue,
    required this.rightValue,
    required this.leftDelta,
    required this.rightDelta,
    required this.leftMeasurements,
    required this.rightMeasurements,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return MeasurementSummaryFrame(
      type: type,
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _BilateralSidePanel(
                sideLabel: loc.bodyTrackerLeft,
                value: leftValue,
                delta: leftDelta,
                type: type,
                color: Colors.blue,
                measurements: leftMeasurements,
                icon: Icons.arrow_back,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _BilateralSidePanel(
                sideLabel: loc.bodyTrackerRight,
                value: rightValue,
                delta: rightDelta,
                type: type,
                color: Colors.red,
                measurements: rightMeasurements,
                icon: Icons.arrow_forward,
              ),
            ),
          ],
        ),
        if (leftValue != null &&
            rightValue != null &&
            leftValue != rightValue) ...[
          const SizedBox(height: 12),
          _AsymmetryIndicator(
            leftValue: leftValue!,
            rightValue: rightValue!,
            unit: type.unit,
          ),
        ],
      ],
    );
  }
}

/// Panel showing one side's value in the bilateral summary card.
class _BilateralSidePanel extends StatelessWidget {
  final String sideLabel;
  final double? value;
  final double? delta;
  final MeasureType type;
  final Color color;
  final List<Map<String, dynamic>> measurements;
  final IconData icon;

  const _BilateralSidePanel({
    required this.sideLabel,
    required this.value,
    required this.delta,
    required this.type,
    required this.color,
    required this.measurements,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: color.withAlpha(12),
        border: Border.all(color: color.withAlpha(40)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                sideLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value != null ? AppNumberFormat.decimal(value!, 1) : '--',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: -1,
                  color: theme.colorScheme.onSurface,
                  fontSize: 32,
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  type.unit,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (delta != null && delta != 0) ...[
            const SizedBox(height: 4),
            MeasurementDelta(
              delta: delta!,
              typeId: type.id,
              style: MeasurementDeltaStyle.inline,
            ),
          ],
          if (measurements.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              formatDate(measurements.first['date'] as String? ?? ''),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 10,
                color: theme.colorScheme.onSurfaceVariant.withAlpha(160),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shows the difference between left and right, highlighting asymmetry.
class _AsymmetryIndicator extends StatelessWidget {
  final double leftValue;
  final double rightValue;
  final String unit;

  const _AsymmetryIndicator({
    required this.leftValue,
    required this.rightValue,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) {
    final diff = (leftValue - rightValue).abs();
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final larger = leftValue > rightValue
        ? loc.bodyTrackerLeftAbbr
        : loc.bodyTrackerRightAbbr;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(100),
      ),
      child: Row(
        children: [
          Icon(
            Icons.compare_arrows,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Text(
            loc.bodyTrackerAsymmetry(
              AppNumberFormat.decimal(diff, 1),
              larger,
              unit,
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
