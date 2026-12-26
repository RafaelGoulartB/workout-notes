import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/models/nutrition/nutrition_goal.dart';
import 'package:workout_notes/models/run_activity.dart';
import 'package:workout_notes/models/scheduled_run.dart';
import 'package:workout_notes/models/sleep_entry.dart';
import 'package:workout_notes/models/strength_workout_summary.dart';
import 'package:workout_notes/repositories/agenda_repository.dart';
import 'package:workout_notes/repositories/periodization_repository.dart';
import 'package:workout_notes/repositories/run_plan_repository.dart';
import 'package:workout_notes/services/effective_nutrition_goal_service.dart';
import 'package:workout_notes/services/run_today_service.dart';
import 'package:workout_notes/services/sleep_goal_service.dart';
import 'package:workout_notes/services/strength_today_service.dart';
import 'package:workout_notes/utils/date_utils.dart';

class AgendaWeek {
  final DateTime monday;
  final List<AgendaWorkout> workouts;
  final List<AgendaMeal> meals;
  final List<RunActivity> cardio;
  final List<ScheduledRun> scheduled;
  final List<SleepEntry> nights;
  final int sleepGoal;
  const AgendaWeek({
    required this.monday,
    required this.workouts,
    required this.meals,
    required this.cardio,
    required this.scheduled,
    required this.nights,
    required this.sleepGoal,
  });

  Set<AgendaMark> marks(DateTime date) => {
    if (workouts.any((w) => w.date == date) ||
        cardio.any((r) => isSameDay(r.startedAt.toLocal(), date)) ||
        scheduled.any((r) => r.date == date && r.isPlanned))
      AgendaMark.activity,
    if (nights.any((n) => n.date == date)) AgendaMark.sleep,
    if (meals.any((m) => m.log.date == dateKey(date))) AgendaMark.food,
  };
}

enum AgendaMark { activity, sleep, food }

class AgendaDay {
  final DateTime date;
  final AgendaWeek week;
  final NutritionGoal? goal;
  final StrengthRoutineDayInfo? routine;
  final RunPlannedSession? run;
  AgendaDay({
    required this.date,
    required this.week,
    this.goal,
    this.routine,
    this.run,
  });
  late final workouts = week.workouts.where((w) => w.date == date).toList();
  late final meals = week.meals
      .where((m) => m.log.date == dateKey(date))
      .toList();
  late final activities = week.cardio
      .where((r) => isSameDay(r.startedAt.toLocal(), date))
      .toList();
  late final sleep = week.nights.where((n) => n.date == date).firstOrNull;

  double? total(double? Function(AgendaMeal) value) {
    if (meals.isEmpty) return null;
    double result = 0;
    for (final m in meals) {
      final amount = value(m);
      if (amount == null) return null;
      result += amount;
    }
    return result;
  }
}

class AgendaService {
  final _db = DatabaseHelper.instance;
  final _repo = AgendaRepository();

  Future<AgendaWeek> _loadWeek(DateTime start) async {
    final end = addDays(start, 6);
    final (workouts, meals, cardio, scheduled, nights, sleepGoal) = await (
      _repo.workouts(start),
      _repo.meals(start),
      _db.runRepo.listActivities(
        activityType: null,
        startedFrom: start,
        startedBefore: addDays(end, 1),
        limit: null,
      ),
      _db.runPlanRepo.getScheduledRuns(start, end),
      _db.sleepRepo.getEntries(from: start, to: end),
      SleepGoalService().load(),
    ).wait;
    return AgendaWeek(
      monday: start,
      workouts: workouts,
      meals: meals,
      cardio: cardio,
      scheduled: scheduled,
      nights: nights,
      sleepGoal: sleepGoal,
    );
  }

  /// Reuse the week while browsing. Edits, resume and pull-to-refresh always
  /// request a new snapshot. Never project today's next routine onto history.
  Future<AgendaDay> load(DateTime date, {AgendaWeek? cached}) async {
    date = dayOf(date);
    final start = mondayOf(date);
    final today = dayOf(DateTime.now());
    final (week, effective) = await (
      cached?.monday == start ? Future.value(cached!) : _loadWeek(start),
      EffectiveNutritionGoalService.resolve(date: date),
    ).wait;
    StrengthRoutineDayInfo? routine;
    RunPlannedSession? run;
    if (!date.isBefore(today)) {
      final rows = week.scheduled.where((s) => s.date == date).toList();
      final info = RunTodayResolver.resolve(
        today: date,
        scheduledToday: rows,
        todayActivities: week.cardio
            .where((r) => r.activityType.isRunning)
            .toList(),
        suggestion: rows.isEmpty
            ? await _db.periodizationRepo.getRunSuggestion(date)
            : null,
        followedPlan: rows.isEmpty
            ? await _db.runPlanRepo.getActivatedPlan()
            : null,
      );
      if (info.status == RunTodayStatus.planned) run = info.session;
      if (date == today && !week.workouts.any((w) => w.date == date)) {
        routine = await StrengthTodayService().suggestionForEmptyDay(date);
      }
    }
    return AgendaDay(
      date: date,
      week: week,
      goal: effective.goal,
      routine: routine,
      run: run,
    );
  }
}
