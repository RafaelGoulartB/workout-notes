import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/run_activity.dart';
import 'package:workout_notes/models/scheduled_run.dart';
import 'package:workout_notes/repositories/run_plan_repository.dart';
import 'package:workout_notes/screens/run/run_detail_screen.dart';
import 'package:workout_notes/screens/run/run_record_screen.dart';
import 'package:workout_notes/screens/workout/future_workout_planner_screen.dart';
import 'package:workout_notes/screens/workout/workout_detail_screen.dart';
import 'package:workout_notes/services/run_week_balance.dart';
import 'package:workout_notes/utils/clock_format.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/run/run_balance_dialog.dart';
import 'package:workout_notes/widgets/run/run_plan_ui.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, this.initialDate});

  final DateTime? initialDate;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> with GuardedLoad {
  final _workoutRepo = DatabaseHelper.instance.workoutRepo;
  final _routineRepo = DatabaseHelper.instance.routineRepo;
  final _runRepo = DatabaseHelper.instance.runRepo;
  final _runPlanRepo = DatabaseHelper.instance.runPlanRepo;
  late DateTime _selectedDate = dayOf(widget.initialDate ?? DateTime.now());
  int get _currentMonth => _selectedDate.month;
  int get _currentYear => _selectedDate.year;
  Map<String, List<Map<String, dynamic>>> _workoutsByDate = {};
  Map<String, List<Map<String, dynamic>>> _categoriesByDate = {};
  List<Map<String, dynamic>> get _selectedDayWorkouts =>
      _workoutsByDate[_selectedKey] ?? const [];
  Map<String, List<RunActivity>> _runsByDate = {};
  Map<String, List<ScheduledRun>> _plannedRunsByDate = {};

  String get _selectedKey => dateKey(_selectedDate);

  List<RunActivity> get _selectedDayRuns =>
      _runsByDate[_selectedKey] ?? const [];

  /// Planned runs that were not recorded yet — a completed one shows up as an
  /// activity instead, so listing both would double the day.
  List<ScheduledRun> get _selectedDayPlannedRuns =>
      (_plannedRunsByDate[_selectedKey] ?? const <ScheduledRun>[])
          .where((run) => !run.isCompleted)
          .toList();

  bool get _selectedDayEmpty =>
      _selectedDayWorkouts.isEmpty &&
      _selectedDayRuns.isEmpty &&
      _selectedDayPlannedRuns.isEmpty;

  @override
  void initState() {
    super.initState();
    _loadMonth();
  }

  Future<void> _loadMonth() => guardedLoad(() async {
    final token = loadToken;
    setState(() => isLoading = true);
    final workouts = await _workoutRepo.getWorkoutsByMonth(
      _currentYear,
      _currentMonth,
    );

    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final w in workouts) {
      final date = w['date'] as String? ?? '';
      grouped.putIfAbsent(date, () => []).add(w);
    }

    final categories = await _workoutRepo.getWorkoutCategoriesByDate(
      _currentYear,
      _currentMonth,
    );

    final runs = await _runRepo.getActivitiesByMonth(
      _currentYear,
      _currentMonth,
    );
    final monthStart = DateTime(_currentYear, _currentMonth, 1);
    final monthEnd = DateTime(_currentYear, _currentMonth + 1, 0);
    final scheduled = await _runPlanRepo.getScheduledRuns(monthStart, monthEnd);
    final plannedByDate = <String, List<ScheduledRun>>{};
    for (final run in scheduled) {
      final key = dateKey(run.date);
      plannedByDate.putIfAbsent(key, () => []).add(run);
    }

    if (!mounted || !isLoadCurrent(token)) return;

    if (mounted) {
      setState(() {
        _workoutsByDate = grouped;
        _categoriesByDate = categories;
        _runsByDate = runs;
        _plannedRunsByDate = plannedByDate;
        isLoading = false;
      });
    }
  });

  void _showDate(DateTime date) {
    setState(() => _selectedDate = dayOf(date));
    _loadMonth();
  }

  void _changeMonth(int offset) {
    final month = DateTime(_currentYear, _currentMonth + offset);
    final last = DateUtils.getDaysInMonth(month.year, month.month);
    _showDate(
      DateTime(month.year, month.month, _selectedDate.day.clamp(1, last)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateLocale =
        Localizations.localeOf(context).toString().startsWith('pt')
        ? 'pt_BR'
        : 'en_US';
    final monthName = DateFormat(
      'MMMM yyyy',
      dateLocale,
    ).format(DateTime(_currentYear, _currentMonth));

    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.calendarTitle),
        centerTitle: true,
        actions: [
          if (!isSameDay(_selectedDate, DateTime.now()))
            TextButton(
              onPressed: () => _showDate(DateTime.now()),
              child: Text(AppLocalizations.of(context)!.commonToday),
            ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? LoadErrorView(onRetry: _loadMonth)
          : ListView(
              children: [
                // Month selector
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        tooltip: AppLocalizations.of(
                          context,
                        )!.commonPreviousMonth,
                        onPressed: () => _changeMonth(-1),
                      ),
                      Text(
                        monthName[0].toUpperCase() + monthName.substring(1),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        tooltip: AppLocalizations.of(context)!.commonNextMonth,
                        onPressed: () => _changeMonth(1),
                      ),
                    ],
                  ),
                ),

                // Weekday headers
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children:
                        [
                              AppLocalizations.of(context)!.calendarSun,
                              AppLocalizations.of(context)!.calendarMon,
                              AppLocalizations.of(context)!.calendarTue,
                              AppLocalizations.of(context)!.calendarWed,
                              AppLocalizations.of(context)!.calendarThu,
                              AppLocalizations.of(context)!.calendarFri,
                              AppLocalizations.of(context)!.calendarSat,
                            ]
                            .map(
                              (d) => Expanded(
                                child: Center(
                                  child: Text(
                                    d,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                  ),
                ),

                _buildCalendarLegend(theme),

                // Calendar grid
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: _buildCalendarGrid(theme),
                ),

                const Divider(height: 1),

                // Selected day workouts
                if (_selectedDayEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.fitness_center_outlined,
                            size: 48,
                            color: theme.colorScheme.onSurfaceVariant.withAlpha(
                              80,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            AppLocalizations.of(context)!.calendarNoWorkouts(
                              DateFormat.Md(
                                Intl.defaultLocale,
                              ).format(_selectedDate),
                            ),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _createWorkoutForSelectedDate,
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(
                              AppLocalizations.of(
                                context,
                              )!.calendarCreateWorkout,
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _importFromRoutine,
                            icon: const Icon(Icons.repeat, size: 18),
                            label: Text(
                              AppLocalizations.of(
                                context,
                              )!.activeWorkoutImportRoutine,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        ..._selectedDayPlannedRuns.map(_plannedRunCard),
                        ..._selectedDayRuns.map(_completedRunCard),
                        ..._selectedDayWorkouts.map((w) {
                          final dayName = (w['routine_day_name'] as String?)
                              ?.trim();
                          final duration = (w['duration_seconds'] as int?) ?? 0;
                          final durStr = duration > 0
                              ? '${duration ~/ 60}min'
                              : AppLocalizations.of(
                                  context,
                                )!.calendarInProgress;
                          return AppSectionCard(
                            margin: const EdgeInsets.all(4),
                            radius: 12,
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.fitness_center,
                                  color: theme.colorScheme.onPrimaryContainer,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                dayName != null && dayName.isNotEmpty
                                    ? dayName
                                    : w['start_time'] != null
                                    ? ClockFormat.format(
                                        context,
                                        DateTime.parse(
                                          w['start_time'] as String,
                                        ),
                                      )
                                    : AppLocalizations.of(
                                        context,
                                      )!.calendarNoTime,
                              ),
                              subtitle: Text(
                                [
                                  if (dayName != null &&
                                      dayName.isNotEmpty &&
                                      w['start_time'] != null)
                                    ClockFormat.format(
                                      context,
                                      DateTime.parse(w['start_time'] as String),
                                    ),
                                  durStr,
                                ].join(' · '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                final today = dateKey(DateTime.now());
                                final workoutDate = w['date'] as String? ?? '';
                                final isFuture =
                                    workoutDate.compareTo(today) > 0;
                                Widget target;
                                if (isFuture) {
                                  target = FutureWorkoutPlannerScreen(
                                    workoutId: w['id'] as String,
                                  );
                                } else {
                                  target = WorkoutDetailScreen(
                                    workoutId: w['id'] as String,
                                  );
                                }
                                final result = await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => target),
                                );
                                if (result == true) await _loadMonth();
                              },
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  /// Moves a planned run to another day, keeping hard and easy days apart:
  /// a move that puts two runs on one day, or two hard days back to back,
  /// asks first and offers a swap or the nearest balanced day.
  Future<void> _reschedule(ScheduledRun scheduled) async {
    final loc = AppLocalizations.of(context)!;
    final now = DateTime.now();
    final today = dayOf(now);
    final picked = await showDatePicker(
      context: context,
      initialDate: scheduled.date.isBefore(today) ? today : scheduled.date,
      firstDate: today,
      lastDate: addDays(today, 21),
    );
    if (picked == null || !mounted) return;
    final monday = mondayOf(picked);
    final rows = await _runPlanRepo.getScheduledRuns(
      monday,
      addDays(monday, 6),
    );
    RunBalanceSession? toSession(ScheduledRun row) {
      final workout = row.workout;
      if (workout == null) return null;
      return RunBalanceSession(
        id: row.id,
        date: row.date,
        kind: workout.kind,
        km: workout.plannedDistanceMeters / 1000,
        fixed: !row.isPlanned,
      );
    }

    final week = [
      for (final row in rows)
        if (row.id != scheduled.id) ?toSession(row),
      ?toSession(scheduled),
    ];
    final names = {
      for (final row in [...rows, scheduled]) row.id: row.workout?.name ?? '',
    };
    var target = picked;
    String? swapId;
    if (week.any((s) => s.id == scheduled.id)) {
      final advice = RunWeekBalance.adviseMove(
        week: week,
        movingId: scheduled.id,
        to: picked,
        earliest: today,
      );
      if (!advice.ok) {
        if (!mounted) return;
        final choice = await showBalanceDialog(
          context,
          advice: advice,
          nameOf: (id) => names[id] ?? '',
          dayLabel: (date) =>
              DateFormat('EEE d', Intl.defaultLocale).format(date),
        );
        if (choice == null) return;
        switch (choice) {
          case BalanceChoice.swap:
            swapId = advice.swapWith!.id;
          case BalanceChoice.better:
            target = advice.betterDate!;
          case BalanceChoice.anyway:
            break;
        }
      }
    }
    await _runPlanRepo.updateScheduledRun(scheduled.id, date: target);
    if (swapId != null) {
      await _runPlanRepo.updateScheduledRun(swapId, date: scheduled.date);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          loc.runScheduleRescheduled(
            DateFormat('EEE d MMM', Intl.defaultLocale).format(target),
          ),
        ),
      ),
    );
  }

  /// A planned-but-not-yet-run session. Tapping starts it with the plan loaded.
  Widget _plannedRunCard(ScheduledRun scheduled) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final workout = scheduled.workout;
    final color = workout == null
        ? theme.colorScheme.secondary
        : RunPlanUi.kindColor(theme.colorScheme, workout.kind);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withAlpha(110)),
      ),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withAlpha(30),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            workout == null
                ? Icons.directions_run
                : RunPlanUi.kindIcon(workout.kind),
            color: color,
            size: 20,
          ),
        ),
        title: Text(workout?.name ?? loc.runScheduleSectionTitle),
        isThreeLine: workout?.hasSteps ?? false,
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              workout == null
                  ? RunPlanUi.statusLabel(loc, scheduled.status)
                  : '${RunPlanUi.statusLabel(loc, scheduled.status)} · '
                        '${RunPlanUi.sessionSummary(loc, workout)}',
            ),
            // The session shape, so a planned tiro day is recognisable from the
            // calendar without opening the plan.
            if (workout != null && workout.hasSteps) ...[
              const SizedBox(height: 6),
              RunWorkoutProfileBar(workout: workout, height: 6),
            ],
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) async {
            if (value == 'skip') {
              await _runPlanRepo.updateScheduledRun(
                scheduled.id,
                status: ScheduledRunStatus.skipped,
              );
            } else if (value == 'reschedule') {
              await _reschedule(scheduled);
            } else if (value == 'remove') {
              await _runPlanRepo.deleteScheduledRun(scheduled.id);
            }
            if (mounted) await _loadMonth();
          },
          itemBuilder: (ctx) => [
            if (scheduled.isPlanned)
              PopupMenuItem(
                value: 'reschedule',
                child: Text(loc.runScheduleReschedule),
              ),
            if (!scheduled.isSkipped)
              PopupMenuItem(
                value: 'skip',
                child: Text(loc.runScheduleMarkSkipped),
              ),
            PopupMenuItem(
              value: 'remove',
              child: Text(loc.runScheduleUnschedule),
            ),
          ],
        ),
        onTap: scheduled.isSkipped
            ? null
            : () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RunRecordScreen(
                      planWorkout: workout,
                      scheduledRun: scheduled,
                    ),
                  ),
                );
                if (mounted) await _loadMonth();
              },
      ),
    );
  }

  Widget _completedRunCard(RunActivity activity) {
    final theme = Theme.of(context);
    return AppSectionCard(
      margin: const EdgeInsets.all(4),
      radius: 12,
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            activity.isStationaryBike
                ? Icons.pedal_bike_rounded
                : Icons.directions_run,
            color: theme.colorScheme.onSecondaryContainer,
            size: 20,
          ),
        ),
        title: Text(
          activity.title ??
              (activity.isStationaryBike
                  ? AppLocalizations.of(context)!.cardioActivityStationaryBike
                  : ClockFormat.format(context, activity.startedAt)),
        ),
        subtitle: Text(
          '${RunPlanUi.distanceLabel(activity.distanceMeters)} · '
          '${RunPlanUi.durationLabel(activity.movingTimeSeconds)}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RunDetailScreen(activityId: activity.id),
            ),
          );
          if (mounted) await _loadMonth();
        },
      ),
    );
  }

  Widget _buildCalendarGrid(ThemeData theme) {
    final firstDay = DateTime(_currentYear, _currentMonth, 1);
    final lastDay = DateTime(_currentYear, _currentMonth + 1, 0);
    final firstWeekday = firstDay.weekday % 7; // Sunday = 0
    final daysInMonth = lastDay.day;
    final today = dateKey(DateTime.now());
    final selectedStr = dateKey(_selectedDate);
    final loc = AppLocalizations.of(context)!;
    final dateLocale =
        Localizations.localeOf(context).toString().startsWith('pt')
        ? 'pt_BR'
        : 'en_US';

    final cells = <Widget>[];

    // Empty cells before first day
    for (int i = 0; i < firstWeekday; i++) {
      cells.add(const SizedBox.shrink());
    }

    // Day cells
    for (int day = 1; day <= daysInMonth; day++) {
      final dateStr = dateKey(DateTime(_currentYear, _currentMonth, day));
      final cats = _categoriesByDate[dateStr] ?? [];
      final hasWorkout = (_workoutsByDate[dateStr] ?? const []).isNotEmpty;
      final hasRun = (_runsByDate[dateStr] ?? const []).isNotEmpty;
      final hasPlannedRun = (_plannedRunsByDate[dateStr] ?? const []).any(
        (run) => !run.isCompleted,
      );
      final isToday = dateStr == today;
      final isSelected = dateStr == selectedStr;

      void selectDay() {
        setState(() {
          _selectedDate = DateTime(_currentYear, _currentMonth, day);
        });
      }

      final statuses = [
        if (hasWorkout) loc.calendarLegendWorkout,
        if (hasRun) loc.calendarLegendCompletedRun,
        if (hasPlannedRun) loc.calendarLegendPlannedRun,
      ];
      final dayLabel = [
        DateFormat.yMMMMd(
          dateLocale,
        ).format(DateTime(_currentYear, _currentMonth, day)),
        ...statuses,
      ].join(', ');

      cells.add(
        Semantics(
          button: true,
          selected: isSelected,
          label: dayLabel,
          excludeSemantics: true,
          onTap: selectDay,
          child: GestureDetector(
            onTap: selectDay,
            child: Container(
              margin: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: isSelected ? theme.colorScheme.primaryContainer : null,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$day',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                      color: isSelected
                          ? theme.colorScheme.onPrimaryContainer
                          : isToday
                          ? theme.colorScheme.primary
                          : null,
                    ),
                  ),
                  if (hasWorkout)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _buildCategoryDots(cats),
                    ),
                  if (hasRun || hasPlannedRun)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.directions_run,
                        size: 10,
                        // Hollow-ish tint marks a run that is only planned.
                        color: hasRun
                            ? theme.colorScheme.secondary
                            : theme.colorScheme.secondary.withAlpha(110),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisExtent: 50,
      primary: false,
      children: cells,
    );
  }

  Widget _buildCalendarLegend(ThemeData theme) {
    final loc = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 14,
        runSpacing: 4,
        children: [
          _CalendarLegendItem(
            marker: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
            label: loc.calendarLegendWorkout,
          ),
          _CalendarLegendItem(
            marker: Icon(
              Icons.directions_run_rounded,
              size: 13,
              color: theme.colorScheme.secondary,
            ),
            label: loc.calendarLegendCompletedRun,
          ),
          _CalendarLegendItem(
            marker: Icon(
              Icons.directions_run_rounded,
              size: 13,
              color: theme.colorScheme.secondary.withAlpha(110),
            ),
            label: loc.calendarLegendPlannedRun,
          ),
        ],
      ),
    );
  }

  /// Builds up to 4 small colored dots representing exercise categories.
  /// If more than 4 categories, shows 3 dots + a "+N" indicator.
  Widget _buildCategoryDots(List<Map<String, dynamic>> categories) {
    if (categories.isEmpty) {
      return Icon(
        Icons.circle,
        size: 6,
        color: Theme.of(context).colorScheme.primary,
      );
    }
    const maxDots = 4;
    final displayCats = categories.take(maxDots).toList();
    final overflow = categories.length - maxDots;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ...displayCats.map((cat) {
          final color = Color(cat['color'] as int? ?? 0xFF757575);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          );
        }),
        if (overflow > 0)
          Padding(
            padding: const EdgeInsets.only(left: 1),
            child: Text(
              '+$overflow',
              style: TextStyle(
                fontSize: 6,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _createWorkoutForSelectedDate() async {
    await _workoutRepo.createWorkout(date: _selectedDate);
    unawaited(_loadMonth());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.calendarWorkoutCreated),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _importFromRoutine() async {
    final loc = AppLocalizations.of(context)!;
    final routines = await _routineRepo.getRoutines();
    if (!mounted) return;
    if (routines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.activeWorkoutNoRoutineFound),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final theme = Theme.of(context);
    final routineId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(80),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              loc.activeWorkoutSelectRoutine,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 300,
              child: ListView.separated(
                itemCount: routines.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final routine = routines[i];
                  return ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.repeat,
                        color: theme.colorScheme.onSecondaryContainer,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      routine['name'] as String,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(ctx, routine['id'] as String),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (routineId == null || !mounted) return;

    final days = await _routineRepo.getRoutineDays(routineId);
    if (!mounted) return;
    if (days.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.activeWorkoutNoRoutineDays),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final routineName =
        routines.firstWhere((r) => r['id'] == routineId)['name'] as String;
    final dayId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(80),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(loc.activeWorkoutBack),
                ),
              ],
            ),
            Text(
              routineName,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              loc.activeWorkoutSelectDay,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 300,
              child: ListView.separated(
                itemCount: days.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final day = days[i];
                  return ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.today,
                        color: theme.colorScheme.onPrimaryContainer,
                        size: 20,
                      ),
                    ),
                    title: Text(
                      day['name'] as String? ?? 'Dia ${i + 1}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.download),
                    onTap: () => Navigator.pop(ctx, day['id'] as String),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (dayId == null || !mounted) return;

    // Create workout and import
    final newWorkoutId = await _workoutRepo.createWorkout(date: _selectedDate);
    await _workoutRepo.importRoutineDayToWorkout(newWorkoutId, dayId);
    unawaited(_loadMonth());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(loc.activeWorkoutRoutineImported),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _CalendarLegendItem extends StatelessWidget {
  final Widget marker;
  final String label;

  const _CalendarLegendItem({required this.marker, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        marker,
        const SizedBox(width: 5),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
