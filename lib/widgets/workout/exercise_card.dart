import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/exercise_performance.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/screens/workout/exercise_detail_tabs_screen.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/duration_format.dart';
import 'package:workout_notes/utils/workout_card_helpers.dart';
import 'package:workout_notes/widgets/ui/ui.dart';
import 'package:workout_notes/widgets/workout/exercise_history.dart';

/// Card widget for an exercise during an active workout.
/// Displays set rows, rest timer, and controls.
///
/// During an active workout this card is hosted inside a
/// `ReorderableListView`, so the entire card is long-pressable to start a
/// drag-to-reorder gesture. A small drag handle icon is rendered in the
/// header as a visual affordance.
class ExerciseCard extends StatelessWidget {
  final ExerciseWithSets exercise;
  final List<ExercisePerformance> history;
  final int occurrence;
  final ValueChanged<List<SetValueChange>>? onReuse;
  final bool collapsed;
  final VoidCallback? onToggleCollapsed;
  final VoidCallback onAddSet;
  final Function(String) onToggleSet;
  final void Function(String, Map<String, dynamic>, int) onEditSet;
  final Function(String) onDeleteSet;
  final ThemeData theme;
  final ValueChanged<int> onChangeRestTime;
  final VoidCallback? onRemoveExercise;
  final ExerciseVolumeComparison? volumeComparison;

  const ExerciseCard({
    super.key,
    required this.exercise,
    this.history = const [],
    this.occurrence = 0,
    this.onReuse,
    this.collapsed = false,
    this.onToggleCollapsed,
    required this.onAddSet,
    required this.onToggleSet,
    required this.onEditSet,
    required this.onDeleteSet,
    required this.theme,
    required this.onChangeRestTime,
    this.onRemoveExercise,
    this.volumeComparison,
  });

  void _openExerciseDetails(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ExerciseDetailTabsScreen(
          exerciseId: exercise.exerciseId,
          exerciseName: exercise.localizedName(AppLocalizations.of(context)!),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final restStr = DurationFormat.minSecOrSeconds(exercise.restTimeSeconds);
    final completed = exercise.completedSets;
    final count = exercise.sets.length;
    final finished = count > 0 && completed == count;

    final sessions = history
        .where(
          (session) =>
              session.entries
                  .elementAtOrNull(occurrence)
                  ?.any((row) => row['is_complete'] == 1) ??
              false,
        )
        .toList();
    final previous = sessions.firstOrNull?.references(exercise, occurrence);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppUi.cardRadius),
        side: BorderSide(color: AppUi.divider(theme.colorScheme)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    expanded: onToggleCollapsed == null ? null : !collapsed,
                    child: InkWell(
                      onTap: onToggleCollapsed,
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Row(
                          children: [
                            Icon(
                              finished
                                  ? Icons.check_circle
                                  : Icons.drag_indicator,
                              size: 20,
                              color: finished
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 4,
                              height: 36,
                              decoration: BoxDecoration(
                                color: exercise.categoryColor,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    exercise.localizedName(loc),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    [
                                      if (count > 0)
                                        loc.activeWorkoutSetsProgress(
                                          completed,
                                          count,
                                        ),
                                      exercise.localizedCategory(loc),
                                    ].join(' · '),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            if (onToggleCollapsed != null)
                              Icon(
                                collapsed
                                    ? Icons.expand_more
                                    : Icons.expand_less,
                                size: 20,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (!collapsed)
                  TextButton.icon(
                    onPressed: () => onChangeRestTime(exercise.restTimeSeconds),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.timer_outlined, size: 16),
                    label: Text(restStr),
                  ),
                PopupMenuButton<bool>(
                  icon: const Icon(Icons.more_horiz),
                  tooltip:
                      '${loc.commonMoreOptions} · ${exercise.localizedName(loc)}',
                  onSelected: (remove) {
                    if (remove) {
                      onRemoveExercise?.call();
                    } else {
                      _openExerciseDetails(context);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: false,
                      child: Text(loc.activeWorkoutExerciseInfo),
                    ),
                    if (onRemoveExercise != null)
                      PopupMenuItem(
                        value: true,
                        child: Text(
                          loc.activeWorkoutRemoveAction,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (!collapsed) ...[
              if (_shouldShowVolumeComparison) ...[
                const SizedBox(height: 8),
                _buildVolumeComparison(context),
              ],
              if (previous != null) ...[
                ExerciseHistoryButton(
                  exercise: exercise,
                  history: sessions,
                  occurrence: occurrence,
                  onReuse: onReuse,
                ),
                if (count > 0)
                  Row(
                    children: [
                      const SizedBox(width: 82),
                      Expanded(
                        child: Text(
                          loc.activeWorkoutCurrent,
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          loc.activeWorkoutPrevious,
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                      const SizedBox(width: 50),
                    ],
                  ),
              ] else ...[
                const SizedBox(height: 10),
                _buildHeaderRow(context, theme),
              ],
              const Divider(height: 4),
              ...List.generate(exercise.sets.length, (i) {
                final set = exercise.sets[i];
                final isComplete = (set['is_complete'] as int?) == 1;
                final isWarmup = (set['is_warmup'] as int?) == 1;
                return InkWell(
                  onTap: () => onEditSet(set['id'] as String, set, i + 1),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 2,
                      horizontal: 2,
                    ),
                    child: Row(
                      children: [
                        Semantics(
                          checked: isComplete,
                          label: loc.activeWorkoutSetLabel(i + 1),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onToggleSet(set['id'] as String);
                            },
                            child: SizedBox.square(
                              dimension: 48,
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isComplete
                                        ? theme.colorScheme.primary
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: isComplete
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outline.withAlpha(
                                              150,
                                            ),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: isComplete
                                      ? Icon(
                                          Icons.check,
                                          size: 16,
                                          color: theme.colorScheme.onPrimary,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          child: isWarmup
                              ? Align(
                                  alignment: Alignment.center,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.tertiary
                                          .withAlpha(35),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Icon(
                                      Icons.local_fire_department,
                                      semanticLabel: loc.activeWorkoutWarmup,
                                      size: 14,
                                      color: theme.colorScheme.tertiary,
                                    ),
                                  ),
                                )
                              : Text(
                                  '${i + 1}',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                        if (previous != null)
                          ..._comparisonColumns(context, set, previous[i], i)
                        else
                          ..._buildSetColumns(context, exercise, set, theme),
                        _deleteButton(context, set),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 6),
              _buildAddSetButton(theme, context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _deleteButton(BuildContext context, Map<String, dynamic> set) =>
      IconButton(
        tooltip: AppLocalizations.of(context)!.workoutDeleteSetTooltip,
        onPressed: () => onDeleteSet(set['id'] as String),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        icon: Icon(
          Icons.close,
          size: 18,
          color: theme.colorScheme.error.withAlpha(180),
        ),
      );

  List<Widget> _comparisonColumns(
    BuildContext context,
    Map<String, dynamic> set,
    SetReference reference,
    int index,
  ) {
    final loc = AppLocalizations.of(context)!;
    final change = reference.change;
    final canCopy = change != null && onReuse != null;
    final rpe = set['rpe'] as num?;
    final color = canCopy
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final label = performanceLabel(loc, exercise.exerciseType, reference.row);
    return [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              performanceLabel(loc, exercise.exerciseType, set),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: AppUi.tabular,
              ),
            ),
            if (rpe != null)
              Text(
                '${loc.workoutDetailRpe} ${AppNumberFormat.decimal(rpe, 1)}',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
      Expanded(
        child: canCopy
            ? Tooltip(
                message: loc.activeWorkoutUseSet(index + 1),
                child: InkWell(
                  onTap: () => onReuse!([change]),
                  borderRadius: BorderRadius.circular(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: color,
                              fontFeatures: AppUi.tabular,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.content_copy, size: 14, color: color),
                      ],
                    ),
                  ),
                ),
              )
            : Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: color,
                  fontFeatures: AppUi.tabular,
                ),
              ),
      ),
    ];
  }

  bool get _shouldShowVolumeComparison =>
      exercise.exerciseType == 'weightReps' &&
      volumeComparison != null &&
      volumeComparison!.lastVolume > 0;

  Widget _buildVolumeComparison(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final comparison = volumeComparison!;
    final delta = comparison.delta;
    final deltaColor = delta > 0
        ? theme.colorScheme.primary
        : delta < 0
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withAlpha(80),
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 4,
        alignment: WrapAlignment.spaceBetween,
        children: [
          _VolumeText(
            label: loc.activeWorkoutPlanned,
            value: '${_formatVolume(context, comparison.currentVolume)} kg',
            theme: theme,
          ),
          _VolumeText(
            label: loc.activeWorkoutLast,
            value: '${_formatVolume(context, comparison.lastVolume)} kg',
            theme: theme,
          ),
          Text(
            _formatDelta(context, comparison),
            style: theme.textTheme.labelSmall?.copyWith(
              color: deltaColor,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  String _formatVolume(BuildContext context, double value) {
    return NumberFormat.decimalPattern(
      AppLocalizations.of(context)!.localeName,
    ).format(value.round());
  }

  String _formatDelta(
    BuildContext context,
    ExerciseVolumeComparison comparison,
  ) {
    final delta = comparison.delta;
    final prefix = delta > 0 ? '+' : '';
    final percent = comparison.deltaPercent;
    if (percent != null) {
      return '$prefix${_formatVolume(context, delta)} kg '
          '($prefix${percent.round()}%)';
    }
    return '$prefix${_formatVolume(context, delta)} kg';
  }

  Widget _buildAddSetButton(ThemeData theme, BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () {
          HapticFeedback.selectionClick();
          onAddSet();
        },
        icon: const Icon(Icons.add, size: 18),
        label: Text(AppLocalizations.of(context)!.activeWorkoutAddSet),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: theme.colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildHeaderRow(BuildContext context, ThemeData theme) {
    final keys = getFieldsForType(exercise.exerciseType);
    final loc = AppLocalizations.of(context)!;
    final fields = {for (final key in keys) key: workoutFieldLabel(loc, key)};
    return Row(
      children: [
        const SizedBox(width: 82),
        ..._buildHeaderFieldColumns(theme, fields, keys),
        const SizedBox(width: 40),
      ],
    );
  }

  List<Widget> _buildHeaderFieldColumns(
    ThemeData theme,
    Map<String, String> fields,
    List<String> keys,
  ) {
    final hasRpe = exercise.sets.any((s) => s['rpe'] != null);
    return [
      Expanded(
        flex: 3,
        child: Text(
          fields[keys[0]] ?? '',
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      if (keys.length > 1)
        Expanded(
          flex: 3,
          child: Text(
            fields[keys[1]] ?? '',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      if (hasRpe)
        Expanded(
          flex: 2,
          child: Text(
            'RPE',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
    ];
  }

  List<Widget> _buildSetColumns(
    BuildContext context,
    ExerciseWithSets ex,
    Map<String, dynamic> set,
    ThemeData theme,
  ) {
    final keys = getFieldsForType(ex.exerciseType);
    final hasRpe = ex.sets.any((s) => s['rpe'] != null);
    return [
      Expanded(
        flex: 3,
        child: Text(
          formatFieldValue(set, keys[0]),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: (set['is_complete'] as int?) == 1
                ? theme.colorScheme.onSurface
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      if (keys.length > 1)
        Expanded(
          flex: 3,
          child: Text(
            formatFieldValue(set, keys[1]),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: (set['is_complete'] as int?) == 1
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      if (hasRpe)
        Expanded(
          flex: 2,
          child: Text(
            AppNumberFormat.decimalOrDash(set['rpe'] as num?, 1),
            style: theme.textTheme.bodyMedium,
          ),
        ),
    ];
  }
}

class _VolumeText extends StatelessWidget {
  final String label;
  final String value;
  final ThemeData theme;

  const _VolumeText({
    required this.label,
    required this.value,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontSize: 11,
        ),
        children: [
          TextSpan(text: '$label '),
          TextSpan(
            text: value,
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
