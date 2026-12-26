import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/exercise_performance.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/clock_format.dart';
import 'package:workout_notes/utils/duration_format.dart';
import 'package:workout_notes/utils/strength_workout_format.dart';
import 'package:workout_notes/utils/workout_card_helpers.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

String performanceLabel(
  AppLocalizations loc,
  String type,
  Map<String, dynamic>? row,
) {
  if (row == null) return '—';
  final weight = row['weight'] as num?;
  final reps = row['reps'] as int?;
  if (type == 'weightReps' && weight != null && reps != null) {
    return StrengthWorkoutFormat.setLabel(weight.toDouble(), reps);
  }
  final parts = <String>[];
  for (final field in getFieldsForType(type)) {
    final value = row[field] as num?;
    if (value == null) continue;
    parts.add(switch (field) {
      'weight' => StrengthWorkoutFormat.weightKg(value.toDouble()),
      'reps' => loc.activeWorkoutRepsShort(value.toInt()),
      'distance' => '${AppNumberFormat.decimal(value, 2, trimZeros: true)} km',
      'time_seconds' => DurationFormat.minSecOrSeconds(value.toInt()),
      _ => '—',
    });
  }
  return parts.isEmpty ? '—' : parts.join(' · ');
}

class ExerciseHistoryButton extends StatelessWidget {
  final ExerciseWithSets exercise;
  final List<ExercisePerformance> history;
  final int occurrence;
  final ValueChanged<List<SetValueChange>>? onReuse;

  const ExerciseHistoryButton({
    super.key,
    required this.exercise,
    required this.history,
    required this.occurrence,
    required this.onReuse,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final date = DateFormat.yMMMd(loc.localeName);
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final changes = await showModalBottomSheet<List<SetValueChange>>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * .79,
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Text(
                    loc.activeWorkoutHistory,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  Text(
                    exercise.localizedName(loc),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (onReuse != null &&
                      exercise.completedSets < exercise.sets.length) ...[
                    const SizedBox(height: 6),
                    Text(
                      loc.activeWorkoutHistoryHint,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  for (final session in history) _session(ctx, session, date),
                ],
              ),
            ),
          ),
        );
        if (context.mounted && changes != null) onReuse?.call(changes);
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Icon(Icons.history, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                loc.activeWorkoutHistory,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                date.format(history.first.date),
                textAlign: TextAlign.end,
                style: theme.textTheme.bodySmall,
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _session(
    BuildContext context,
    ExercisePerformance session,
    DateFormat date,
  ) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final sets = session.entries[occurrence];
    final changes = session
        .references(exercise, occurrence)
        .map((r) => r.change)
        .nonNulls
        .toList();
    final start = session.startedAt;
    return AppSectionCard(
      margin: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [
              date.format(session.date),
              if (start != null) ClockFormat.format(context, start),
            ].join(' · '),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const Divider(height: 20),
          for (final (i, set) in sets.indexed)
            if (set['is_complete'] == 1)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        set['is_warmup'] == 1
                            ? loc.activeWorkoutWarmup
                            : loc.activeWorkoutSetLabel(i + 1),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: set['is_warmup'] == 1
                              ? theme.colorScheme.tertiary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        performanceLabel(loc, exercise.exerciseType, set),
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: AppUi.tabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          if (onReuse != null && changes.isNotEmpty) ...[
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.pop(context, changes),
              icon: const Icon(Icons.content_copy, size: 18),
              label: Text(
                loc.activeWorkoutUsePending(changes.length),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
