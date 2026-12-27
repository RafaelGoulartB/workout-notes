import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/services/run_today_service.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/utils/run_progress_analytics.dart';
import 'package:workout_notes/widgets/progress/weekly_goal.dart';
import 'package:workout_notes/widgets/run/run_week_strip.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// "This week": distance so far against the weekly goal (ring), the
/// Monday-to-Sunday strip with planned sessions, and one comparison line.
class RunWeekCard extends StatelessWidget {
  final RunProgressAnalytics analytics;
  final RunHomeSnapshot? snapshot;

  /// Called to edit the weekly goal (null hides the edit affordance).
  final VoidCallback? onEditGoal;

  const RunWeekCard({
    super.key,
    required this.analytics,
    required this.snapshot,
    this.onEditGoal,
  });

  static String comparisonLabel(AppLocalizations loc, double deltaMeters) {
    final abs = RunFormatters.distanceWithUnit(deltaMeters.abs());
    if (deltaMeters > 50) return loc.runStatsWeekUp(abs);
    if (deltaMeters < -50) return loc.runStatsWeekDown(abs);
    return loc.runStatsWeekFlat;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final done = analytics.thisWeekDistanceMeters;
    final goal = RunWeekGoal.resolve(
      planMeters: snapshot?.plan?.weekPlannedMeters,
      userMeters: snapshot?.userWeeklyGoalMeters,
      averageMeters: analytics.avgWeeklyDistanceMeters,
    );
    final ratio = goal == null ? null : done / goal.meters;
    final editable =
        onEditGoal != null && goal?.source != RunWeekGoalSource.plan;

    return AppSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppValueUnit(
                      value: RunFormatters.distanceKm(done),
                      unit: 'km',
                    ),
                    const SizedBox(height: 2),
                    Text(
                      analytics.thisWeekRunCount == 0
                          ? loc.runStatsWeekNoRuns
                          : loc.runHomeWeekRunCount(analytics.thisWeekRunCount),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (analytics.weekStreak > 0) ...[
                      const SizedBox(height: 8),
                      AppPill(
                        label: loc.runStatsStreakWeeks(analytics.weekStreak),
                        icon: Icons.local_fire_department_rounded,
                        color: colors.tertiary,
                      ),
                    ],
                  ],
                ),
              ),
              if (goal != null && ratio != null) WeeklyGoalRing(ratio: ratio),
            ],
          ),
          const SizedBox(height: 16),
          RunWeekStrip(
            days: analytics.thisWeekDays,
            today: analytics.now,
            planned: snapshot?.weekPlan ?? const [],
          ),
          const SizedBox(height: 14),
          if (goal != null)
            _goalLine(loc, goal, done, editable ? onEditGoal : null)
          else if (onEditGoal != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onEditGoal,
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: Text(loc.runHomeWeekGoalEdit),
              ),
            ),
          if (analytics.hasWeekComparison) ...[
            const SizedBox(height: 6),
            Text(
              comparisonLabel(loc, analytics.distanceDeltaVsLastWeek),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _goalLine(
    AppLocalizations loc,
    RunWeekGoal goal,
    double done,
    VoidCallback? onEdit,
  ) {
    final source = switch (goal.source) {
      RunWeekGoalSource.plan => loc.runHomeWeekGoalPlan,
      RunWeekGoalSource.user => loc.runHomeWeekGoalUser,
      RunWeekGoalSource.average => loc.runHomeWeekGoalAverage,
    };
    final remaining = goal.meters - done;
    final reached = done >= goal.meters;
    return WeeklyGoalLine(
      progress: loc.runHomeWeekGoalOf(
        RunFormatters.distanceWithUnit(done),
        RunFormatters.distanceWithUnit(goal.meters),
      ),
      detail: reached
          ? '$source · ${loc.runHomeWeekGoalReached}'
          : '$source · ${loc.runHomeWeekGoalRemaining(RunFormatters.distanceWithUnit(remaining))}',
      reached: reached,
      editLabel: loc.runHomeWeekGoalEdit,
      onEdit: onEdit,
    );
  }
}

/// Result of [showRunWeeklyGoalDialog]: [km] null means "remove the goal".
class RunWeeklyGoalEdit {
  final double? km;

  const RunWeeklyGoalEdit(this.km);
}

/// Small dialog to set (or clear) the weekly distance goal in km. Returns
/// null when cancelled.
Future<RunWeeklyGoalEdit?> showRunWeeklyGoalDialog(
  BuildContext context, {
  double? currentKm,
}) {
  final loc = AppLocalizations.of(context)!;
  return showWeeklyGoalDialog(
    context,
    fieldKey: const Key('run-weekly-goal-field'),
    title: loc.runHomeWeekGoalEdit,
    initialValue: currentKm == null
        ? null
        : RunFormatters.decimal(
            currentKm,
            currentKm == currentKm.roundToDouble() ? 0 : 1,
          ),
    keyboard: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: loc.runHomeWeekGoalField,
      hintText: loc.runHomeWeekGoalHint,
      suffixText: 'km',
    ),
    invalidMessage: loc.runHomeWeekGoalInvalid,
    clearLabel: loc.runHomeWeekGoalClear,
    clearResult: const RunWeeklyGoalEdit(null),
    tryParse: (text) {
      final km = double.tryParse(text.replaceAll(',', '.'));
      return km != null && km > 0 && km <= 1000 ? RunWeeklyGoalEdit(km) : null;
    },
  );
}
