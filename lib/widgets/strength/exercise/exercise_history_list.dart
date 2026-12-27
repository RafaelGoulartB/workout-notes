import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/repositories/strength_records_repository.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/utils/strength_insights_format.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

extension ExerciseSetLabel on StrengthSetSample {
  /// A weighted set or just the number of reps for bodyweight work.
  String label(AppLocalizations loc) => weight > 0
      ? '${StrengthFormat.weight(weight)} kg × $reps'
      : '$reps ${loc.exerciseDetailMetricReps.toLowerCase()}';
}

/// Sessions newest first, each with its sets and a record badge when it set a
/// personal best.
class ExerciseHistoryList extends StatelessWidget {
  final List<ExerciseSession> sessions;
  final Set<String> recordWorkoutIds;
  final void Function(ExerciseSession session) onOpen;

  const ExerciseHistoryList({
    super.key,
    required this.sessions,
    required this.recordWorkoutIds,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final currentYear = DateTime.now().year;
    final thisYear = DateFormat.MMMEd(locale);
    final otherYear = DateFormat.yMMMEd(locale);
    final ordered = sessions.reversed;

    return Column(
      children: [
        for (final (i, s) in ordered.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          _SessionCard(
            session: s,
            isRecord: recordWorkoutIds.contains(s.workoutId),
            dateLabel: (s.date.year == currentYear ? thisYear : otherYear)
                .format(s.date),
            onTap: () => onOpen(s),
          ),
        ],
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  final ExerciseSession session;
  final bool isRecord;
  final String dateLabel;
  final VoidCallback onTap;

  const _SessionCard({
    required this.session,
    required this.isRecord,
    required this.dateLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loc = AppLocalizations.of(context)!;
    final s = session;

    return AppSectionCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dateLabel,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isRecord) ...[
                AppPill(
                  label: loc.exerciseDetailRecordBadge,
                  icon: Icons.emoji_events_rounded,
                  color: colors.tertiary,
                ),
                const SizedBox(width: 4),
              ],
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              loc.exerciseDetailSessionSets(s.sets.length),
              if (s.volume > 0)
                '${loc.commonVolume} ${StrengthFormat.volumeWithUnit(s.volume)}',
              if (s.e1rm != null)
                '${loc.exerciseDetailBestE1rm} ${RunFormatters.decimal(s.e1rm!, 0)} kg',
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final set in s.sets)
                _SetChip(
                  label: set.label(loc),
                  best:
                      set.weight == s.bestSet.weight &&
                      set.reps == s.bestSet.reps,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SetChip extends StatelessWidget {
  final String label;
  final bool best;

  const _SetChip({required this.label, required this.best});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: best
            ? colors.primary.withAlpha(36)
            : colors.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: best ? FontWeight.w700 : FontWeight.w500,
          color: best ? colors.primary : colors.onSurface,
          fontFeatures: AppUi.tabular,
        ),
      ),
    );
  }
}
