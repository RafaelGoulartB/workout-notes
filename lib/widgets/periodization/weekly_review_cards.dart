import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/l10n/exercise_locale_helper.dart';
import 'package:workout_notes/screens/run/run_detail_screen.dart';
import 'package:workout_notes/screens/workout/exercise_detail_tabs_screen.dart';
import 'package:workout_notes/services/weekly_review.dart';
import 'package:workout_notes/utils/app_locale.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/utils/strength_workout_format.dart';
import 'package:workout_notes/widgets/sleep/sleep_ui.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

enum _Track {
  strength(Icons.fitness_center_rounded, Colors.deepOrange),
  running(Icons.directions_run_rounded, Colors.teal),
  sleep(Icons.bedtime_rounded, Colors.deepPurple),
  food(Icons.restaurant_rounded, Colors.blue);

  final IconData icon;
  final MaterialColor swatch;
  const _Track(this.icon, this.swatch);
  Color color(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? swatch.shade200
      : swatch.shade800;
  String label(AppLocalizations loc) => switch (this) {
    strength => loc.workoutHomeHubStrengthTitle,
    running => loc.workoutHomeHubRunTitle,
    sleep => loc.tabSleep,
    food => loc.tabNutrition,
  };
  bool logged(ReviewDay day) => switch (this) {
    strength => day.sets.isNotEmpty,
    running => day.runs.isNotEmpty,
    sleep => day.sleep != null,
    food => day.hasMeals,
  };
}

class WeeklyReviewGrid extends StatelessWidget {
  const WeeklyReviewGrid({
    super.key,
    required this.review,
    required this.onDay,
  });
  final WeeklyReview review;
  final ValueChanged<ReviewDay> onDay;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final locale = AppLocale.intlName(loc.localeName);
    final period = review.current;
    final days = period.days;
    final delta = period.trainingDays - review.previous.trainingDays;
    Widget column(int index) {
      final date = addDays(period.start, index);
      final day = index < days.length ? days[index] : null;
      final tracks = [
        for (final track in _Track.values)
          if (day != null && track.logged(day)) track,
      ];
      final today = isSameDay(date, DateTime.now());
      final label = [
        DateFormat.yMMMMEEEEd(locale).format(date),
        if (day != null && tracks.isEmpty) loc.weeklyReviewNoData,
        for (final track in tracks) track.label(loc),
      ].join(', ');
      return Expanded(
        child: Semantics(
          button: day != null,
          label: label,
          child: InkWell(
            onTap: day == null ? null : () => onDay(day),
            borderRadius: BorderRadius.circular(12),
            child: ExcludeSemantics(
              child: Opacity(
                opacity: day == null ? 0.4 : 1,
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        DateFormat.E(
                          locale,
                        ).format(date).replaceAll('.', '').toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: today
                          ? theme.colorScheme.primary
                          : Colors.transparent,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${date.day}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: today
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final track in _Track.values)
                      Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 2,
                        ),
                        height: 25,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: tracks.contains(track)
                              ? track.color(context).withAlpha(34)
                              : theme.colorScheme.onSurface.withAlpha(10),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: tracks.contains(track)
                            ? Icon(
                                track.icon,
                                size: 17,
                                color: track.color(context),
                              )
                            : null,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return AppHeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (period.trainingDays > 0)
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  loc.planningTrainingDaysCount(period.trainingDays),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (review.previous.trainingDays > 0 && delta != 0)
                  AppPill(
                    icon: delta > 0
                        ? Icons.trending_up_rounded
                        : Icons.trending_down_rounded,
                    label:
                        '${delta > 0 ? '+' : '-'}${loc.runInsightsDaysValue(delta.abs())}',
                  ),
              ],
            ),
          Text(
            loc.weeklyReviewCoverage(period.loggedDays, days.length),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(children: [for (var i = 0; i < 7; i++) column(i)]),
          const SizedBox(height: 10),
          Center(
            child: Text(
              loc.weeklyReviewHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WeeklyReviewCards extends StatelessWidget {
  const WeeklyReviewCards({
    super.key,
    required this.review,
    required this.onOpen,
  });
  final WeeklyReview review;
  final ValueChanged<Widget> onOpen;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final now = review.current;
    final before = review.previous;
    final theme = Theme.of(context);
    final longest = now.longestRun;
    final lift = review.liftGain;
    final exercise = lift == null
        ? null
        : ExerciseLocaleHelper.exerciseName(loc, lift.set.exerciseRow);
    String km(double meters) =>
        loc.weeklyReviewDistance(RunFormatters.distanceKm(meters));
    String? count(int n) => n == 0 ? null : n.toString();

    Widget metric(
      String name,
      String? Function(ReviewPeriod) value, {
      String Function(ReviewPeriod)? coverage,
    }) {
      final current = value(now);
      final previous = value(before);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            current ?? '—',
            semanticsLabel: current == null ? loc.weeklyReviewNoData : null,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: AppUi.tabular,
            ),
          ),
          if (coverage != null && current != null)
            Text(coverage(now), style: theme.textTheme.bodySmall),
          if (previous != null)
            Text(
              loc.weeklyReviewBefore(
                [previous, if (coverage != null) coverage(before)].join(' · '),
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      );
    }

    Widget section(_Track track, Widget left, Widget right, {Widget? link}) {
      final color = track.color(context);
      final active = now.days.where(track.logged).length;
      return AppSectionCard(
        margin: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIconBadge(track.icon, color: color),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: Text(
                    track.label(loc),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (active > 0)
                  Expanded(
                    flex: 2,
                    child: Text(
                      switch (track) {
                        _Track.strength => loc.strengthHomeWorkoutsCount(
                          now.workouts,
                        ),
                        _Track.running => loc.runHomeWeekRunCount(
                          now.runs.length,
                        ),
                        _Track.sleep => loc.weeklyReviewNightCount(active),
                        _Track.food => loc.runInsightsDaysValue(active),
                      },
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: color,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) =>
                  box.maxWidth < 240 * MediaQuery.textScalerOf(context).scale(1)
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [left, const SizedBox(height: 12), right],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: left),
                        const SizedBox(width: 8),
                        Expanded(child: right),
                      ],
                    ),
            ),
            if (link != null) ...[const Divider(height: 22), link],
          ],
        ),
      );
    }

    Widget link(String title, String description, Widget screen) => InkWell(
      onTap: () => onOpen(screen),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );

    return Column(
      children: [
        section(
          _Track.strength,
          metric(
            loc.strengthHomeStatVolume,
            (p) => p.volume == null
                ? null
                : StrengthWorkoutFormat.weightKg(p.volume!),
          ),
          metric(loc.strengthHomeStatSets, (p) => count(p.sets.length)),
          link: lift == null || exercise == null
              ? null
              : link(
                  exercise,
                  loc.weeklyReviewLift(
                    lift.set.reps,
                    StrengthWorkoutFormat.weightKg(lift.gain),
                    StrengthWorkoutFormat.weightKg(lift.set.weight),
                  ),
                  ExerciseDetailTabsScreen(
                    exerciseId: lift.set.exerciseId,
                    exerciseName: exercise,
                  ),
                ),
        ),
        section(
          _Track.running,
          metric(
            loc.runRecordDistance,
            (p) => p.distance == null ? null : km(p.distance!),
          ),
          metric(
            loc.runRecordTime,
            (p) => p.runSeconds == null
                ? null
                : RunFormatters.duration(p.runSeconds!),
          ),
          link: longest == null
              ? null
              : link(
                  loc.runAchievementLongestDistance,
                  '${km(longest.distanceMeters)} · ${SleepUi.weekdayDayMonth(longest.startedAt)}',
                  RunDetailScreen(activityId: longest.id),
                ),
        ),
        section(
          _Track.sleep,
          metric(
            loc.sleepAverageSleep,
            (p) => p.sleep.averageMinutes == null
                ? null
                : SleepUi.duration(loc, p.sleep.averageMinutes!.round()),
            coverage: (p) => loc.weeklyReviewNightCount(p.sleep.nights.length),
          ),
          metric(
            loc.sleepRegularity,
            (p) => p.sleep.regularity == null
                ? null
                : loc.weeklyReviewScore(p.sleep.regularity!.round().toString()),
            coverage: (p) =>
                loc.weeklyReviewNightCount(p.sleep.timedNights.length),
          ),
        ),
        section(
          _Track.food,
          metric(
            loc.weeklyReviewAvgCalories,
            (p) => p.averageCalories == null
                ? null
                : loc.weeklyReviewCalories(
                    AppNumberFormat.decimal(p.averageCalories!, 0),
                  ),
            coverage: (p) => loc.runInsightsDaysValue(p.calories.length),
          ),
          metric(
            loc.weeklyReviewAvgProtein,
            (p) => p.averageProtein == null
                ? null
                : loc.weeklyReviewProtein(
                    AppNumberFormat.decimal(
                      p.averageProtein!,
                      1,
                      trimZeros: true,
                    ),
                  ),
            coverage: (p) => loc.runInsightsDaysValue(p.protein.length),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          loc.weeklyReviewNotes,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
