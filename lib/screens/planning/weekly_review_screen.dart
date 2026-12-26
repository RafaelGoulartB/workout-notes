import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/screens/nutrition/nutrition_day_detail_screen.dart';
import 'package:workout_notes/screens/run/run_detail_screen.dart';
import 'package:workout_notes/screens/workout/calendar_screen.dart';
import 'package:workout_notes/screens/workout/workout_detail_screen.dart';
import 'package:workout_notes/services/weekly_review.dart';
import 'package:workout_notes/utils/app_locale.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/widgets/periodization/weekly_review_cards.dart';
import 'package:workout_notes/widgets/sleep/sleep_ui.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

class WeeklyReviewScreen extends StatefulWidget {
  const WeeklyReviewScreen({super.key, this.initialDate});
  final DateTime? initialDate;

  @override
  State<WeeklyReviewScreen> createState() => _WeeklyReviewScreenState();
}

class _WeeklyReviewScreenState extends State<WeeklyReviewScreen>
    with GuardedLoad {
  late DateTime _start;
  WeeklyReview? _review;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final date = widget.initialDate ?? now;
    _start = mondayOf(date.isAfter(now) ? now : date);
    _load();
  }

  Future<void> _load() => guardedLoad(() async {
    final token = loadToken;
    final result = await WeeklyReview.load(_start);
    if (mounted && isLoadCurrent(token)) setState(() => _review = result);
  }, showSpinner: true);

  void _changeWeek(DateTime date) {
    setState(() => _start = mondayOf(date));
    _load();
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _load();
  }

  Future<void> _day(ReviewDay day) async {
    final screen = await showModalBottomSheet<Widget>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _DaySheet(day),
    );
    if (mounted && screen != null) await _open(screen);
  }

  Future<void> _info() async {
    final loc = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(loc.weeklyReviewInfo),
        content: Text(
          [
            loc.weeklyReviewDetail,
            loc.sleepRegularityInfo,
            loc.weeklyReviewNotes,
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(loc.commonClose),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final now = DateTime.now();
    final current = !_start.isBefore(mondayOf(now));
    final locale = AppLocale.intlName(loc.localeName);
    final theme = Theme.of(context);
    final review = _review;
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(loc.weeklyReviewTitle),
        ),
        actions: [
          IconButton(
            tooltip: loc.weeklyReviewInfo,
            onPressed: _info,
            icon: const Icon(Icons.info_outline_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: loc.commonPreviousWeek,
                  onPressed: () => _changeWeek(addDays(_start, -7)),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      children: [
                        Text(
                          _range(
                            _start,
                            current ? now : addDays(_start, 6),
                            locale,
                          ),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (review != null && !isLoading && !loadFailed)
                          Text(
                            loc.weeklyReviewCompare(
                              _range(
                                review.previous.start,
                                review.previous.end,
                                locale,
                                showYear: false,
                              ),
                            ),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: loc.commonNextWeek,
                  onPressed: current
                      ? null
                      : () => _changeWeek(addDays(_start, 7)),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Expanded(
              child: loadFailed
                  ? LoadErrorView(onRetry: _load)
                  : isLoading || review == null
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        key: ValueKey(_start),
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                        children: [
                          WeeklyReviewGrid(review: review, onDay: _day),
                          if (review.current.loggedDays == 0)
                            AppEmptyState(
                              compact: true,
                              icon: Icons.calendar_month_outlined,
                              title: loc.weeklyReviewEmpty,
                              subtitle: loc.weeklyReviewEmptyBody,
                              actionLabel: loc.commonPreviousWeek,
                              onAction: () => _changeWeek(addDays(_start, -7)),
                            ),
                          if (review.current.loggedDays > 0 ||
                              review.previous.loggedDays > 0)
                            WeeklyReviewCards(review: review, onOpen: _open),
                          if (!current)
                            TextButton.icon(
                              onPressed: () => _changeWeek(DateTime.now()),
                              icon: const Icon(Icons.today_rounded),
                              label: Text(loc.planningThisWeek),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _range(
    DateTime start,
    DateTime end,
    String locale, {
    bool showYear = true,
  }) {
    final monthDay = DateFormat.MMMd(locale);
    final full = DateFormat.yMMMd(locale);
    final last = (showYear ? full : monthDay).format(end);
    if (isSameDay(start, end)) return last;
    final first = start.year != end.year
        ? full.format(start)
        : monthDay.format(start);
    return '$first – $last';
  }
}

class _DaySheet extends StatelessWidget {
  final ReviewDay day;
  const _DaySheet(this.day);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final workouts = day.sets.map((s) => s.workoutId).toSet();
    final meal = [
      if (day.calories case final value?)
        loc.weeklyReviewCalories(AppNumberFormat.decimal(value, 0)),
      if (day.protein case final value?)
        '${loc.nutritionProgressProtein} · ${loc.weeklyReviewProtein(AppNumberFormat.decimal(value, 1, trimZeros: true))}',
    ];
    Widget tile(IconData icon, String title, String? subtitle, Widget? route) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          trailing: route == null
              ? null
              : const Icon(Icons.chevron_right_rounded),
          onTap: route == null ? null : () => Navigator.pop(context, route),
        );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              DateFormat.yMMMMEEEEd(
                AppLocale.intlName(loc.localeName),
              ).format(day.date),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            for (final id in workouts)
              tile(
                Icons.fitness_center_rounded,
                loc.workoutHomeHubStrengthTitle,
                loc.strengthHistorySets(
                  day.sets.where((s) => s.workoutId == id).length,
                ),
                WorkoutDetailScreen(workoutId: id),
              ),
            for (final run in day.runs)
              tile(
                Icons.directions_run_rounded,
                loc.workoutHomeHubRunTitle,
                [
                  if (run.distanceMeters > 0)
                    loc.weeklyReviewDistance(
                      RunFormatters.distanceKm(run.distanceMeters),
                    ),
                  RunFormatters.duration(run.durationSeconds),
                ].join(' · '),
                RunDetailScreen(activityId: run.id),
              ),
            if (day.sleep case final night?)
              tile(
                Icons.bedtime_outlined,
                loc.tabSleep,
                [
                  SleepUi.duration(loc, night.effectiveSleepMinutes),
                  ?SleepUi.window(night.bedtimeMinutes, night.wakeTimeMinutes),
                ].join(' · '),
                null,
              ),
            tile(
              Icons.restaurant_rounded,
              loc.weeklyReviewMeals,
              meal.isEmpty ? null : meal.join(' · '),
              NutritionDayDetailScreen(initialDate: day.date),
            ),
            tile(
              Icons.calendar_month_rounded,
              loc.weeklyReviewCalendar,
              null,
              CalendarScreen(initialDate: day.date),
            ),
          ],
        ),
      ),
    );
  }
}
