import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/workout_estimator.dart';

typedef WorkoutRepeatChoice = ({DateTime date, Set<String> setIds});

/// Select by entry rather than exercise. A movement can appear twice
/// with different loads, rest intervals and repetition targets.
class RepeatWorkoutSheet extends StatefulWidget {
  const RepeatWorkoutSheet({
    super.key,
    required this.exercises,
    required this.hasOpenWorkout,
  });

  final List<ExerciseWithSets> exercises;
  final bool hasOpenWorkout;

  @override
  State<RepeatWorkoutSheet> createState() => _RepeatWorkoutSheetState();
}

class _RepeatWorkoutSheetState extends State<RepeatWorkoutSheet> {
  final _today = dayOf(DateTime.now());
  late DateTime _date = _today;
  bool _warmups = true;
  final _excluded = <String>{};

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _today,
      lastDate: DateTime(_today.year + 10, 12, 31),
    );
    if (mounted && picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tomorrow = addDays(_today, 1);
    final custom = _date != _today && _date != tomorrow;
    final dateFormat = DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    );
    final completed = {
      for (final e in widget.exercises)
        e: e.sets.where((s) => s['is_complete'] == 1).toList(),
    }..removeWhere((_, sets) => sets.isEmpty);
    final hasWarmups = completed.values
        .expand((s) => s)
        .any((s) => s['is_warmup'] == 1);
    final selected = <String>{};
    final estimate = <WorkoutEstimateExercise>[];
    final rows = <Widget>[];
    for (final MapEntry(key: exercise, value: sets) in completed.entries) {
      final available = sets
          .where((s) => _warmups || s['is_warmup'] != 1)
          .toList();
      final id = exercise.entryId;
      final checked = available.isNotEmpty && !_excluded.contains(id);
      if (checked) {
        selected.addAll(available.map((s) => s['id'] as String));
        estimate.add(
          WorkoutEstimateExercise(
            restTimeSeconds: exercise.restTimeSeconds,
            sets: [
              for (final set in available)
                WorkoutEstimateSet(
                  reps: (set['reps'] as num?)?.toInt(),
                  timeSeconds: (set['time_seconds'] as num?)?.toInt(),
                ),
            ],
          ),
        );
      }
      rows.add(
        CheckboxListTile(
          key: ValueKey('repeat-entry-$id'),
          value: checked,
          onChanged: available.isEmpty
              ? null
              : (value) => setState(() {
                  if (value == true) {
                    _excluded.remove(id);
                  } else {
                    _excluded.add(id);
                  }
                }),
          contentPadding: EdgeInsets.zero,
          secondary: Container(
            width: 4,
            height: 36,
            decoration: BoxDecoration(
              color: exercise.categoryColor,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          title: Text(exercise.localizedName(loc)),
          subtitle: Text(
            [
              if (exercise.categoryName.isNotEmpty)
                exercise.localizedCategory(loc),
              if (available.isEmpty)
                loc.activeWorkoutWarmup
              else
                loc.strengthHistorySets(available.length),
            ].join(' · '),
          ),
        ),
      );
    }
    final duration = WorkoutEstimateCalculator.formatDuration(
      WorkoutEstimateCalculator.estimateDurationSeconds(estimate),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text(loc.workoutRepeat, style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 6),
                  Text(
                    loc.workoutRepeatHint,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(loc.workoutRepeatToday),
                        selected: _date == _today,
                        onSelected: (_) => setState(() => _date = _today),
                      ),
                      ChoiceChip(
                        label: Text(loc.workoutRepeatTomorrow),
                        selected: _date == tomorrow,
                        onSelected: (_) => setState(() => _date = tomorrow),
                      ),
                      ChoiceChip(
                        avatar: const Icon(
                          Icons.calendar_month_outlined,
                          size: 18,
                        ),
                        label: Text(
                          custom
                              ? dateFormat.format(_date)
                              : loc.workoutRepeatOther,
                        ),
                        selected: custom,
                        onSelected: (_) => _pickDate(),
                      ),
                    ],
                  ),
                  if (_date == _today && widget.hasOpenWorkout)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        loc.workoutRepeatExisting,
                        style: TextStyle(color: theme.colorScheme.primary),
                      ),
                    ),
                  if (hasWarmups)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(loc.workoutRepeatWarmups),
                      value: _warmups,
                      onChanged: (value) => setState(() => _warmups = value),
                    ),
                  const Divider(),
                  ...rows,
                ],
              ),
            ),
            const Divider(),
            Semantics(
              liveRegion: true,
              child: Text(
                selected.isEmpty
                    ? loc.workoutRepeatEmpty
                    : [
                        loc.strengthHomeExercisesCount(estimate.length),
                        loc.strengthHistorySets(selected.length),
                        if (duration != null) '~$duration',
                      ].join(' · '),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const Key('repeat-workout-confirm'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop<WorkoutRepeatChoice>(context, (
                      date: _date,
                      setIds: selected,
                    )),
              icon: Icon(
                _date == _today
                    ? Icons.fitness_center
                    : Icons.event_available_outlined,
              ),
              label: Text(
                _date == _today
                    ? loc.workoutRepeatCreate
                    : loc.workoutRepeatSchedule,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
