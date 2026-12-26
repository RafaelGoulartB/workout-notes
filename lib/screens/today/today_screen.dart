import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/cardio_activity_type.dart';
import 'package:workout_notes/repositories/agenda_repository.dart';
import 'package:workout_notes/screens/nutrition/nutrition_day_detail_screen.dart';
import 'package:workout_notes/screens/run/run_detail_screen.dart';
import 'package:workout_notes/screens/run/run_record_screen.dart';
import 'package:workout_notes/screens/settings/settings_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_monitor_result_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_monitor_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_tracker_screen.dart';
import 'package:workout_notes/screens/today/agenda_week_strip.dart';
import 'package:workout_notes/screens/today/day_summary.dart';
import 'package:workout_notes/screens/today/week_planner_screen.dart';
import 'package:workout_notes/screens/workout/active_workout_screen.dart';
import 'package:workout_notes/screens/workout/calendar_screen.dart';
import 'package:workout_notes/screens/workout/future_workout_planner_screen.dart';
import 'package:workout_notes/screens/workout/workout_detail_screen.dart';
import 'package:workout_notes/services/agenda_service.dart';
import 'package:workout_notes/services/indoor_tracking_service.dart';
import 'package:workout_notes/services/run_tracking_service.dart';
import 'package:workout_notes/services/sleep_monitor_service.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/widgets/ai/ai_coach_header_button.dart';
import 'package:workout_notes/widgets/run/run_pending_review_banner.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, this.refreshToken = 0});
  final int refreshToken;
  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with GuardedLoad {
  final _service = AgendaService();
  final _run = RunTrackingService.instance;
  final _indoor = IndoorTrackingService.instance;
  final _monitor = SleepMonitorService.instance;
  final _scroll = ScrollController();
  DateTime _today = dayOf(DateTime.now());
  late DateTime _date = _today;
  AgendaDay? _data;
  int _revision = 0;
  bool get _current => _date == _today;
  AppLocalizations get l => AppLocalizations.of(context)!;
  (bool, bool, bool, int, int) get _signals => (
    _run.state.isActive,
    _indoor.isActive,
    _monitor.isMonitoring,
    _monitor.analysisRevision,
    _monitor.recoveredCount,
  );
  late var _last = _signals;

  @override
  void initState() {
    super.initState();
    _last = _signals;
    for (final service in [_run, _indoor, _monitor]) {
      service.addListener(_changed);
    }
    _load();
  }

  void _changed() {
    if (_last == _signals) return;
    _last = _signals;
    _load();
  }

  @override
  void dispose() {
    for (final service in [_run, _indoor, _monitor]) {
      service.removeListener(_changed);
    }
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TodayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) _load();
  }

  Future<void> _load({DateTime? select}) => guardedLoad(() async {
    final token = loadToken;
    final now = dayOf(DateTime.now());
    final date = select ?? (_current ? now : _date);
    _today = now;
    if (_date != date) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(() => _date = date);
    }
    final data = await _service.load(
      date,
      cached: select == null ? null : _data?.week,
    );
    if (!mounted || !isLoadCurrent(token)) return;
    setState(() {
      _data = data;
      _revision++;
    });
  });

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _load();
  }

  Future<void> _pick() async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2018),
      lastDate: addDays(_today, 365),
    );
    if (mounted && chosen != null) await _load(select: chosen);
  }

  Future<void> _plan() async {
    final first = await Navigator.push<DateTime>(
      context,
      MaterialPageRoute(builder: (_) => WeekPlannerScreen(start: _date)),
    );
    if (!mounted) return;
    if (first != null) {
      showAppSnack(context, l.agendaSaved);
      setState(() => _date = first);
    }
    await _load();
  }

  Future<void> _move(AgendaWorkout w) async {
    final date = await showDatePicker(
      context: context,
      helpText: l.agendaMove,
      initialDate: w.date.isBefore(_today) ? _today : w.date,
      firstDate: _today,
      lastDate: addDays(_today, 365),
    );
    if (date == null || date == w.date || !mounted) return;
    try {
      await AgendaRepository().move(w, date);
      if (!mounted) return;
      showAppSnack(context, l.agendaMoved);
      setState(() => _date = date);
    } catch (_) {
      if (mounted) showAppSnack(context, l.agendaFailed);
    }
    if (mounted) await _load();
  }

  Future<void> _sleep(AgendaDay day) async {
    final night = day.sleep;
    if (night == null) {
      return _open(
        _current ? const SleepMonitorScreen() : const SleepTrackerScreen(),
      );
    }
    try {
      final session = await DatabaseHelper.instance.sleepMonitorRepo
          .getSessionForSleepEntry(night.id);
      if (!mounted) return;
      await _open(
        session == null
            ? SleepTrackerScreen(initialNight: night)
            : SleepMonitorResultScreen(sessionId: session.id),
      );
    } catch (_) {
      if (mounted) showAppSnack(context, l.commonLoadError);
    }
  }

  void _startRun(AgendaDay day) {
    final planned = _run.state.isActive || _indoor.isActive ? null : day.run;
    _open(
      RunRecordScreen(
        planWorkout: planned?.workout,
        scheduledRun: planned?.scheduled,
        initialActivityType: _indoor.isActive
            ? _indoor.activityType
            : CardioActivityType.running,
      ),
    );
  }

  void _strength(AgendaDay day) {
    final pending = day.workouts.where((w) => !w.finished).firstOrNull;
    _open(
      ActiveWorkoutScreen(
        workoutId: pending?.id,
        routineId: day.routine?.routineId,
        routineDayId: day.routine?.routineDayId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final valid = data != null && data.date == _date;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        automaticallyImplyLeading: false,
        title: Tooltip(
          message: l.agendaDate,
          child: InkWell(
            onTap: _pick,
            child: Row(
              children: [
                Expanded(child: AppDashboardDate(_date)),
                const Icon(Icons.expand_more),
              ],
            ),
          ),
        ),
        actions: [
          if (!_current)
            IconButton(
              onPressed: () => _load(select: _today),
              tooltip: l.commonToday,
              icon: const Icon(Icons.today_outlined),
            ),
          const AiCoachHeaderButton(),
          IconButton(
            onPressed: () => _open(const AppSettingsScreen()),
            tooltip: l.settingsTitle,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
            children: [
              AgendaWeekStrip(
                date: _date,
                week: data?.week,
                onDate: (d) {
                  if (!d.isBefore(DateTime(2018)) &&
                      !d.isAfter(addDays(_today, 365))) {
                    _load(select: d);
                  }
                },
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: () => _pickWeek(-7),
                    tooltip: l.sleepPreviousWeek,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      key: const Key('agenda-plan'),
                      onPressed: _date.isBefore(_today) ? _calendar : _plan,
                      icon: Icon(
                        _date.isBefore(_today)
                            ? Icons.calendar_month_outlined
                            : Icons.edit_calendar_outlined,
                        size: 18,
                      ),
                      label: Text(
                        _date.isBefore(_today)
                            ? l.agendaCalendar
                            : l.agendaPlan,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _pickWeek(7),
                    tooltip: l.sleepNextWeek,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              if (loadFailed)
                LoadErrorView(onRetry: _load)
              else if (!valid)
                const LinearProgressIndicator()
              else
                ..._content(data),
            ],
          ),
        ),
      ),
    );
  }

  void _calendar() => _open(CalendarScreen(initialDate: _date));
  void _pickWeek(int offset) {
    final d = addDays(_date, offset);
    if (!d.isBefore(DateTime(2018)) && !d.isAfter(addDays(_today, 365))) {
      _load(select: d);
    }
  }

  List<Widget> _content(AgendaDay day) {
    final future = _date.isAfter(_today);
    final activeRun = _run.state.isActive || _indoor.isActive;
    final routine = day.routine;
    final run = day.run;
    final color = AgendaMark.activity.color(context);
    final empty =
        day.workouts.isEmpty &&
        day.activities.isEmpty &&
        run == null &&
        routine == null &&
        !(activeRun && _current);
    return [
      if (_current) ...[
        RunPendingReviewBanner(refreshToken: _revision, onChanged: _load),
        if (_monitor.isMonitoring)
          _entry(
            Icons.nightlight_round,
            l.agendaLiveSleep,
            l.sleepMonitorOpenActive,
            () => _open(const SleepMonitorScreen()),
            accent: AgendaMark.sleep.color(context),
          ),
        if (activeRun)
          _entry(
            Icons.directions_run,
            _indoor.isActive &&
                    _indoor.activityType == CardioActivityType.stationaryBike
                ? l.cardioActivityStationaryBike
                : l.workoutHomeRunOngoing,
            l.workoutHomeActiveBannerAction,
            () => _startRun(day),
            accent: color,
          ),
      ],
      for (final w in day.workouts.where((w) => !w.finished))
        _entry(
          Icons.fitness_center,
          w.name ?? l.workoutHomeRecentFree,
          [
            w.canMove
                ? (future || _current ? l.agendaSession : l.agendaDraft)
                : _date.isBefore(_today)
                ? l.agendaDraft
                : l.agendaOngoing,
            l.routinesExercisesValue(w.exercises),
          ].join(' · '),
          () => _open(
            future
                ? FutureWorkoutPlannerScreen(workoutId: w.id)
                : _current
                ? ActiveWorkoutScreen(workoutId: w.id)
                : WorkoutDetailScreen(workoutId: w.id),
          ),
          accent: color,
          move: w.canMove ? () => _move(w) : null,
        ),
      if (run != null && (!activeRun || future))
        _entry(
          Icons.directions_run,
          run.workout.name,
          [
            l.workoutHomeHubRunTitle,
            if (run.workout.plannedDistanceMeters > 0)
              RunFormatters.distanceWithUnit(run.workout.plannedDistanceMeters),
          ].join(' · '),
          future ? _calendar : () => _startRun(day),
          accent: color,
        ),
      if (routine != null)
        _entry(
          Icons.fitness_center,
          routine.dayName,
          [
            l.agendaNext,
            l.routinesExercisesValue(routine.exerciseCount),
            if (routine.estimatedSeconds > 0)
              RunFormatters.durationHoursMinutes(routine.estimatedSeconds),
          ].join(' · '),
          () => _strength(day),
          accent: color,
        ),
      if (_current) ...[
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _strength(day),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 4,
                  ),
                ),
                icon: const Icon(Icons.fitness_center, size: 18),
                label: Text(
                  day.workouts.any((w) => !w.finished && !w.canMove)
                      ? l.workoutHomeActiveBannerAction
                      : l.workoutHomeQuickStrength,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _startRun(day),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 4,
                  ),
                ),
                icon: const Icon(Icons.directions_run),
                label: Text(
                  activeRun
                      ? l.workoutHomeActiveBannerAction
                      : l.workoutHomeQuickRun,
                ),
              ),
            ),
          ],
        ),
      ],
      AppSectionHeader(
        l.agendaReview,
        trailing: IconButton(
          tooltip: l.agendaCalendar,
          onPressed: _calendar,
          icon: const Icon(Icons.calendar_month_outlined),
        ),
      ),
      DaySummary(
        day: day,
        onSleep: future ? null : () => _sleep(day),
        onMeals: () => _open(NutritionDayDetailScreen(initialDate: _date)),
      ),
      if (day.workouts.any((w) => w.finished) ||
          day.activities.isNotEmpty ||
          empty)
        AppSectionHeader(l.agendaActivity),
      for (final w in day.workouts.where((w) => w.finished))
        _entry(
          Icons.fitness_center,
          w.name ?? l.workoutHomeRecentFree,
          [
            l.routinesExercisesValue(w.exercises),
            l.routinesSetsValue(w.completedSets),
          ].join(' · '),
          () => _open(WorkoutDetailScreen(workoutId: w.id)),
        ),
      for (final a in day.activities)
        _entry(
          a.activityType.isRunning
              ? Icons.directions_run
              : Icons.directions_bike,
          a.title ??
              switch (a.activityType) {
                CardioActivityType.running => l.workoutHomeRecentRun,
                CardioActivityType.treadmill => l.workoutHomeRecentTreadmill,
                CardioActivityType.stationaryBike => l.workoutHomeRecentBike,
              },
          [
            if (a.distanceMeters > 0)
              RunFormatters.distanceWithUnit(a.distanceMeters),
            RunFormatters.duration(a.durationSeconds),
          ].join(' · '),
          () => _open(RunDetailScreen(activityId: a.id)),
        ),
      if (empty)
        Text(
          future ? l.agendaAhead : l.agendaEmpty,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      if (day.meals.isNotEmpty) ...[
        AppSectionHeader(
          l.agendaMeals,
          trailing: IconButton(
            onPressed: () =>
                _open(NutritionDayDetailScreen(initialDate: _date)),
            tooltip: l.agendaNoMeals,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ),
        for (final meal in day.meals)
          _entry(
            Icons.restaurant,
            meal.log.displayName(l),
            meal.calories == null
                ? l.agendaUnknown
                : '${meal.calories!.round()} kcal',
            () => _open(
              NutritionDayDetailScreen(
                initialDate: _date,
                initialMealType: meal.log.mealType,
              ),
            ),
            accent: AgendaMark.food.color(context),
          ),
      ],
    ];
  }

  Widget _entry(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback tap, {
    Color? accent,
    VoidCallback? move,
  }) {
    final color = accent ?? AgendaMark.activity.color(context);
    return AppSectionCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.only(
          left: 14,
          right: 10,
          top: 6,
          bottom: 6,
        ),
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: color.withValues(alpha: .14),
          foregroundColor: color,
          child: Icon(icon, size: 20),
        ),
        title: Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(subtitle),
        trailing: move == null
            ? const Icon(Icons.chevron_right)
            : IconButton(
                onPressed: move,
                tooltip: l.agendaMove,
                icon: const Icon(Icons.edit_calendar_outlined),
              ),
        onTap: tap,
      ),
    );
  }
}
