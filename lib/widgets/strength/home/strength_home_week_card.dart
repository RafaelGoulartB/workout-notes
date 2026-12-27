import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/strength_workout_summary.dart';
import 'package:workout_notes/services/strength_today_service.dart';
import 'package:workout_notes/utils/strength_week_analytics.dart';
import 'package:workout_notes/widgets/progress/weekly_goal.dart';
import 'package:workout_notes/widgets/strength/home/strength_home_format.dart';
import 'package:workout_notes/widgets/strength/home/strength_home_week_strip.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// "This week": sessions against the weekly goal (ring), the Monday-to-Sunday
/// strip with planned strength days, working sets against the plan's range
/// and one comparison line with last week.
class StrengthWeekCard extends StatelessWidget {
  final StrengthWeekAnalytics analytics;
  final StrengthHomeSnapshot? snapshot;
  final Map<String, StrengthCategoryInfo> categories;

  /// Called to edit the weekly goal (null hides the edit affordance).
  final VoidCallback? onEditGoal;

  const StrengthWeekCard({
    super.key,
    required this.analytics,
    required this.snapshot,
    this.categories = const {},
    this.onEditGoal,
  });

  static String comparisonLabel(
    AppLocalizations loc,
    StrengthWeekAnalytics analytics,
  ) {
    final last = analytics.lastWeekVolumeKg;
    final now = analytics.thisWeekVolumeKg;
    if (last > 0 && now > 0) {
      final ratio = now / last - 1;
      final percent = (ratio.abs() * 100).round();
      if (percent == 0) return loc.strengthHomeWeekVolumeFlat;
      return ratio > 0
          ? loc.strengthHomeWeekVolumeUp(percent)
          : loc.strengthHomeWeekVolumeDown(percent);
    }
    return loc.strengthHomeWeekLastWeek(
      loc.strengthHomeWorkoutsCount(analytics.lastWeekSessions),
      StrengthHomeFormat.volume(analytics.lastWeekVolumeKg),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final done = analytics.thisWeekSessions;
    final goal = StrengthWeekGoal.resolve(
      planSessions: snapshot?.planSessionsPerWeek,
      userSessions: snapshot?.userWeeklyGoalSessions,
      averageSessions: analytics.avgWeeklySessions,
    );
    final ratio = goal == null ? null : done / goal.sessions;
    final editable =
        onEditGoal != null && goal?.source != StrengthWeekGoalSource.plan;
    final setsRange = StrengthHomeFormat.setsRange(
      snapshot?.planMinSetsPerWeek,
      snapshot?.planMaxSetsPerWeek,
    );

    return AppSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppValueUnit(
                      value: '$done',
                      unit: loc.strengthHomeWorkoutsUnit(done),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      done == 0
                          ? loc.strengthHomeWeekCount(0)
                          : [
                              loc.strengthHomeSetsCount(analytics.thisWeekSets),
                              StrengthHomeFormat.volume(
                                analytics.thisWeekVolumeKg,
                              ),
                            ].join(' · '),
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
          StrengthWeekStrip(
            days: analytics.thisWeekDays,
            today: analytics.now,
            plannedWeekdays: snapshot?.plannedStrengthDays ?? const [],
            categories: categories,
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
                label: Text(loc.strengthHomeWeekGoalEdit),
              ),
            ),
          if (setsRange != null) ...[
            const SizedBox(height: 10),
            _SetsTarget(
              done: analytics.thisWeekSets,
              range: setsRange,
              min: snapshot?.planMinSetsPerWeek,
              max: snapshot?.planMaxSetsPerWeek,
            ),
          ],
          if (analytics.hasWeekComparison) ...[
            const SizedBox(height: 8),
            Text(
              comparisonLabel(loc, analytics),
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
    StrengthWeekGoal goal,
    int done,
    VoidCallback? onEdit,
  ) {
    final source = switch (goal.source) {
      StrengthWeekGoalSource.plan => loc.strengthHomeWeekGoalPlan,
      StrengthWeekGoalSource.user => loc.strengthHomeWeekGoalUser,
      StrengthWeekGoalSource.average => loc.strengthHomeWeekGoalAverage,
    };
    final remaining = (goal.sessions - done).clamp(0, 99);
    final reached = done >= goal.sessions;
    return WeeklyGoalLine(
      progress: loc.strengthHomeWeekGoalOf(done, goal.sessions),
      detail: reached
          ? '$source · ${loc.strengthHomeWeekGoalReached}'
          : '$source · ${loc.strengthHomeWeekGoalRemaining(remaining)}',
      reached: reached,
      editLabel: loc.strengthHomeWeekGoalEdit,
      onEdit: onEdit,
    );
  }
}

/// Working sets so far against the plan's weekly range.
class _SetsTarget extends StatelessWidget {
  final int done;
  final String range;
  final int? min;
  final int? max;

  const _SetsTarget({
    required this.done,
    required this.range,
    required this.min,
    required this.max,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scale = (max ?? min ?? 1).clamp(1, 1 << 20);
    final inRange =
        (min == null || done >= min!) && (max == null || done <= max!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                loc.strengthHomeWeekSetsLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              loc.strengthHomeWeekSetsOf(done, range),
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: AppUi.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (done / scale).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: colors.surfaceContainerHighest,
            color: inRange ? colors.tertiary : colors.primary,
          ),
        ),
      ],
    );
  }
}

/// Result of [showStrengthWeeklyGoalDialog]: [sessions] null means "remove".
class StrengthWeeklyGoalEdit {
  final int? sessions;

  const StrengthWeeklyGoalEdit(this.sessions);
}

/// Small dialog to set (or clear) the weekly workouts goal. Returns null
/// when cancelled.
Future<StrengthWeeklyGoalEdit?> showStrengthWeeklyGoalDialog(
  BuildContext context, {
  int? current,
}) {
  final loc = AppLocalizations.of(context)!;
  return showWeeklyGoalDialog(
    context,
    fieldKey: const Key('strength-weekly-goal-field'),
    title: loc.strengthHomeWeekGoalEdit,
    initialValue: current?.toString(),
    decoration: InputDecoration(
      labelText: loc.strengthHomeWeekGoalField,
      hintText: loc.strengthHomeWeekGoalHint,
    ),
    invalidMessage: loc.strengthHomeWeekGoalInvalid,
    clearLabel: loc.strengthHomeWeekGoalClear,
    clearResult: const StrengthWeeklyGoalEdit(null),
    tryParse: (text) {
      final sessions = int.tryParse(text);
      return sessions != null && sessions >= 1 && sessions <= 14
          ? StrengthWeeklyGoalEdit(sessions)
          : null;
    },
  );
}
