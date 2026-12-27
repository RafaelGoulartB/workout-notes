import 'package:uuid/uuid.dart';
import 'package:workout_notes/models/run_plan_workout.dart';
import 'package:workout_notes/models/run_voice_settings.dart';
import 'package:workout_notes/models/run_workout_step.dart';
import 'package:workout_notes/models/scheduled_run.dart';
import 'package:workout_notes/repositories/run_plan_repository.dart';

/// Test fixture: puts a planned run on the calendar for [date], optionally
/// linked to a plan session. Production schedules runs through
/// `materializeWeek` / `scheduleRunPlanForPhase`.
Future<ScheduledRun> scheduleRunFixture(
  RunPlanRepository repository, {
  required DateTime date,
  String? runPlanId,
  String? runPlanWorkoutId,
  String? notes,
}) async {
  final database = await repository.db;
  final now = DateTime.now();
  final scheduled = ScheduledRun(
    id: const Uuid().v4(),
    date: DateTime(date.year, date.month, date.day),
    runPlanId: runPlanId,
    runPlanWorkoutId: runPlanWorkoutId,
    status: ScheduledRunStatus.planned,
    notes: notes,
    createdAt: now,
    updatedAt: now,
  );
  await database.insert('scheduled_runs', scheduled.toMap());
  return scheduled;
}

/// `2 km warmup + 6x(800 m / 2 min) + 1 km cooldown`.
Future<RunPlanWorkout> seedIntervalSession(
  RunPlanRepository repo,
  String planId, {
  int weekIndex = 0,
  int dayOfWeek = DateTime.tuesday,
  String name = '6x800m',
}) async {
  final session = await repo.addWorkout(
    planId: planId,
    weekIndex: weekIndex,
    name: name,
    kind: RunWorkoutKind.interval,
    dayOfWeek: dayOfWeek,
  );
  await repo.addStep(
    workoutId: session.id,
    role: RunStepRole.warmup,
    metric: RunIntervalMetric.distance,
    value: 2000,
  );
  await repo.addStep(
    workoutId: session.id,
    role: RunStepRole.work,
    metric: RunIntervalMetric.distance,
    value: 800,
    repeatGroup: 1,
    repeatCount: 6,
    targetPaceMinSecPerKm: 235,
  );
  await repo.addStep(
    workoutId: session.id,
    role: RunStepRole.recovery,
    metric: RunIntervalMetric.time,
    value: 120,
    repeatGroup: 1,
    repeatCount: 6,
  );
  await repo.addStep(
    workoutId: session.id,
    role: RunStepRole.cooldown,
    metric: RunIntervalMetric.distance,
    value: 1000,
  );
  return (await repo.getWorkout(session.id))!;
}
