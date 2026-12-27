import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/repositories/workout_repository.dart';
import 'package:workout_notes/screens/workout/workout_editor_actions.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Screen for editing a completed (or in-progress) workout.
///
/// The user can:
/// - Add, remove, reorder and edit exercises & their sets.
/// - Change the workout date (day) and adjust the start and end times so
///   that the resulting `duration_seconds` reflects the user's intent.
///
/// All edits are persisted through [WorkoutRepository]. `updateWorkoutTimes`
/// derives the duration from the chosen start and end times.
class EditWorkoutScreen extends StatefulWidget {
  final String workoutId;
  const EditWorkoutScreen({super.key, required this.workoutId});

  @override
  State<EditWorkoutScreen> createState() => _EditWorkoutScreenState();
}

class _EditWorkoutScreenState extends State<EditWorkoutScreen>
    with GuardedLoad, WorkoutEditorActions {
  @override
  String get workoutId => widget.workoutId;

  @override
  ScaffoldMessengerState? get editorMessenger =>
      _scaffoldMessengerKey.currentState;

  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  final _commentController = TextEditingController();

  Map<String, dynamic>? _workout;

  DateTime? _startTime;
  DateTime? _endTime;
  DateTime _workoutDate = DateTime.now();
  int _feelingRating = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _load() => guardedLoad(() async {
    final workout = await workoutRepo.getWorkout(workoutId);
    if (workout == null) {
      if (mounted) Navigator.pop(context);
      return;
    }

    final rows = await workoutRepo.getExercisesWithSets(workoutId);
    final startStr = workout['start_time'] as String?;
    final endStr = workout['end_time'] as String?;
    final dateStr = workout['date'] as String?;

    if (mounted) {
      setState(() {
        _workout = workout;
        exercises = rows;
        isLoading = false;
        _workoutDate = dateStr != null
            ? DateTime.parse(dateStr)
            : DateTime.now();
        _startTime = startStr != null ? DateTime.parse(startStr) : null;
        _endTime = endStr != null ? DateTime.parse(endStr) : null;
        _commentController.text = workout['comment'] as String? ?? '';
        _feelingRating = (workout['feeling_rating'] as int?) ?? 0;
      });
    }
  });

  int get _durationSeconds {
    if (_startTime == null || _endTime == null) return 0;
    final diff = _endTime!.difference(_startTime!).inSeconds;
    return diff > 0 ? diff : 0;
  }

  bool get _hasUnsavedTimeEdits {
    if (_workout == null) return false;
    final origStart = _workout!['start_time'] as String?;
    final origEnd = _workout!['end_time'] as String?;
    final origDate = _workout!['date'] as String?;

    if (dateKey(_workoutDate) != origDate) {
      return true;
    }
    final curStartIso = _startTime?.toIso8601String();
    final curEndIso = _endTime?.toIso8601String();
    return curStartIso != origStart || curEndIso != origEnd;
  }

  Future<void> _pickDate() async {
    final loc = AppLocalizations.of(context)!;
    final picked = await showDatePicker(
      context: context,
      initialDate: _workoutDate,
      firstDate: DateTime(2020),
      lastDate: addDays(DateTime.now(), 365),
      helpText: loc.editWorkoutSelectDate,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _workoutDate = picked;
      // Keep the time-of-day component, but move the start/end to the new day.
      if (_startTime != null) {
        _startTime = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _startTime!.hour,
          _startTime!.minute,
        );
      }
      if (_endTime != null) {
        _endTime = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _endTime!.hour,
          _endTime!.minute,
        );
      }
    });
  }

  Future<void> _pickStartDateTime() async {
    final loc = AppLocalizations.of(context)!;
    final initial =
        _startTime ??
        DateTime(_workoutDate.year, _workoutDate.month, _workoutDate.day, 8, 0);
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: addDays(DateTime.now(), 365),
      helpText: loc.editWorkoutSelectDate,
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      helpText: loc.editWorkoutSelectTime,
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _workoutDate = pickedDate;
      _startTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
      // If end is set and is now before start, push it after start by 1 hour.
      if (_endTime != null && !_endTime!.isAfter(_startTime!)) {
        _endTime = _startTime!.add(const Duration(hours: 1));
      }
    });
  }

  Future<void> _pickEndDateTime() async {
    final loc = AppLocalizations.of(context)!;
    final base = _endTime ?? _startTime ?? DateTime.now();
    final initial = base.isBefore(_workoutDate)
        ? DateTime(
            _workoutDate.year,
            _workoutDate.month,
            _workoutDate.day,
            9,
            0,
          )
        : base;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: addDays(DateTime.now(), 365),
      helpText: loc.editWorkoutSelectDate,
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      helpText: loc.editWorkoutSelectTime,
    );
    if (pickedTime == null || !mounted) return;

    final newEnd = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    setState(() {
      _endTime = newEnd;
    });
  }

  Future<void> _save() async {
    final loc = AppLocalizations.of(context)!;
    if (_startTime != null && _endTime != null) {
      if (!_endTime!.isAfter(_startTime!)) {
        _scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(loc.editWorkoutEndAfterStart),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }
    // Persist date.
    await workoutRepo.updateWorkoutDate(widget.workoutId, _workoutDate);
    // Persist start/end (and recomputed duration).
    await workoutRepo.updateWorkoutTimes(
      widget.workoutId,
      startTime: _startTime,
      endTime: _endTime,
    );
    await workoutRepo.updateWorkoutFeedback(
      widget.workoutId,
      comment: _commentController.text.trim().isEmpty
          ? null
          : _commentController.text.trim(),
      feelingRating: _feelingRating == 0 ? null : _feelingRating,
    );
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _editSetDialog(ExerciseWithSets exercise, int setIndex) async {
    final loc = AppLocalizations.of(context)!;
    final set = exercise.sets[setIndex];
    final weightCtl = TextEditingController(
      text: AppNumberFormat.decimalOrDash(
        set['weight'] as num?,
        1,
        fallback: '',
      ),
    );
    final repsCtl = TextEditingController(
      text: (set['reps'] as int?)?.toString() ?? '',
    );
    final rpeCtl = TextEditingController(
      text: AppNumberFormat.decimalOrDash(set['rpe'] as num?, 1, fallback: ''),
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          loc.editWorkoutSetTitle(exercise.localizedName(loc), setIndex + 1),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: weightCtl,
              decoration: InputDecoration(
                labelText: loc.activeWorkoutWeight,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: repsCtl,
              decoration: InputDecoration(
                labelText: loc.activeWorkoutReps,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: rpeCtl,
              decoration: InputDecoration(
                labelText: loc.workoutDetailRpe,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(loc.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(loc.commonSave),
          ),
        ],
      ),
    );

    if (result == true) {
      await workoutRepo.updateSet(
        set['id'] as String,
        weight: double.tryParse(weightCtl.text.replaceAll(',', '.')),
        reps: int.tryParse(repsCtl.text),
        rpe: double.tryParse(rpeCtl.text.replaceAll(',', '.')),
      );
      if (mounted) await reloadExercises();
    }
  }

  Widget _dragProxyDecorator(
    Widget child,
    int index,
    Animation<double> animation,
  ) {
    return AnimatedBuilder(
      animation: animation,
      builder: (ctx, _) {
        final t = Curves.easeInOut.transform(animation.value);
        return Material(
          elevation: 8 * t,
          color: Colors.transparent,
          shadowColor: Colors.black.withAlpha(80),
          borderRadius: BorderRadius.circular(12),
          child: child,
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    return ScaffoldMessenger(
      key: _scaffoldMessengerKey,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(loc.editWorkoutTitle),
              if (exercises.isNotEmpty)
                Text(
                  '${exercises.length} ${loc.commonExercises} • $totalSets ${loc.commonSets}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 11,
                    fontWeight: FontWeight.normal,
                  ),
                ),
            ],
          ),
          centerTitle: true,
          actions: [
            TextButton(
              onPressed: _save,
              child: Text(
                loc.commonSave,
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        body: isLoading
            ? const Center(child: CircularProgressIndicator())
            : loadFailed
            ? LoadErrorView(onRetry: _workout == null ? _load : reloadExercises)
            : Column(
                children: [
                  Expanded(
                    child: exercises.isEmpty
                        ? ListView(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            children: [
                              ..._buildTopSections(theme, loc),
                              _buildEmptyState(theme, loc),
                            ],
                          )
                        : _buildExercisesList(theme, loc),
                  ),
                  if (exercises.isNotEmpty)
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: FilledButton.icon(
                          onPressed: pickExercise,
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(loc.editWorkoutAddExercise),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(double.infinity, 48),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  /// Date/time and feedback sections shown above the exercises.
  List<Widget> _buildTopSections(ThemeData theme, AppLocalizations loc) {
    return [
      AppSectionHeader(
        loc.editWorkoutDateTime,
        padding: const EdgeInsets.fromLTRB(4, 12, 0, 10),
      ),
      _buildDateTimeCard(theme, loc),
      AppSectionHeader(loc.editWorkoutFeedback),
      _buildFeedbackCard(theme, loc),
      AppSectionHeader(loc.commonExercises),
    ];
  }

  Widget _buildDateTimeCard(ThemeData theme, AppLocalizations loc) {
    final colors = theme.colorScheme;
    final dateStr = DateFormat.yMMMMd(
      Localizations.localeOf(context).toString(),
    ).format(_workoutDate);
    final timeStr = DateFormat(
      'HH:mm',
      Localizations.localeOf(context).toString(),
    );
    final startStr = _startTime != null ? timeStr.format(_startTime!) : '—';
    final endStr = _endTime != null ? timeStr.format(_endTime!) : '—';
    final durSec = _durationSeconds;
    final durStr = durSec > 0
        ? RunFormatters.durationHoursMinutes(durSec)
        : '—';

    return AppSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TimeField(
            icon: Icons.calendar_today_outlined,
            iconColor: colors.primary,
            label: loc.editWorkoutSelectDate,
            value: dateStr,
            onTap: _pickDate,
            theme: theme,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _TimeField(
                  icon: Icons.play_arrow_rounded,
                  iconColor: colors.primary,
                  label: loc.editWorkoutStart,
                  value: startStr,
                  onTap: _pickStartDateTime,
                  theme: theme,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _TimeField(
                  icon: Icons.stop_rounded,
                  iconColor: colors.error,
                  label: loc.editWorkoutEnd,
                  value: endStr,
                  onTap: _pickEndDateTime,
                  theme: theme,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                size: 14,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text(
                '${loc.editWorkoutDuration}: ',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                durStr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: AppUi.tabular,
                ),
              ),
            ],
          ),
          if (_hasUnsavedTimeEdits) ...[
            const SizedBox(height: 6),
            Text(
              loc.reorderHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.primary,
                fontStyle: FontStyle.italic,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeedbackCard(ThemeData theme, AppLocalizations loc) {
    final colors = theme.colorScheme;
    return AppSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(5, (index) {
              final isSelected = index < _feelingRating;
              return IconButton(
                tooltip: loc.editWorkoutRatingStar(index + 1),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onPressed: () => setState(() {
                  _feelingRating = isSelected && _feelingRating == index + 1
                      ? 0
                      : index + 1;
                }),
                icon: Icon(
                  isSelected ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 30,
                  color: isSelected ? colors.tertiary : colors.outlineVariant,
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _commentController,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: loc.editWorkoutNotes,
              hintText: loc.editWorkoutNotesHint,
              filled: true,
              fillColor: colors.surfaceContainerHighest.withAlpha(90),
              alignLabelWithHint: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppUi.tileRadius),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(
            Icons.fitness_center_outlined,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant.withAlpha(80),
          ),
          const SizedBox(height: 16),
          Text(
            loc.activeWorkoutEmptyTitle,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            loc.activeWorkoutEmptySubtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: pickExercise,
            icon: const Icon(Icons.add, size: 18),
            label: Text(loc.editWorkoutAddExercise),
          ),
        ],
      ),
    );
  }

  Widget _buildExercisesList(ThemeData theme, AppLocalizations loc) {
    return ReorderableListView.builder(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _buildTopSections(theme, loc),
      ),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      itemCount: exercises.length,
      buildDefaultDragHandles: false,
      proxyDecorator: _dragProxyDecorator,
      onReorderItem: reorderExercises,
      itemBuilder: (ctx, i) {
        final ex = exercises[i];
        return _buildExerciseCard(ex, i, theme, loc);
      },
    );
  }

  Widget _buildExerciseCard(
    ExerciseWithSets ex,
    int index,
    ThemeData theme,
    AppLocalizations loc,
  ) {
    final colors = theme.colorScheme;
    return Padding(
      key: ValueKey(ex.entryId),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: AppSectionCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 4,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ex.categoryColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ex.localizedName(loc),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        ex.localizedCategory(loc),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: loc.activeWorkoutRemoveExercise,
                  onPressed: () => removeExercise(ex),
                  icon: Icon(Icons.close, size: 18, color: colors.error),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 2, right: 4),
                    child: Icon(Icons.drag_handle, size: 20),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (ex.sets.isNotEmpty) ...[
              Row(
                children: [
                  const SizedBox(width: 40),
                  Expanded(
                    flex: 3,
                    child: Text(
                      loc.workoutDetailWeight,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      loc.commonReps,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      loc.workoutDetailRpe,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              Divider(height: 8, color: AppUi.divider(colors)),
            ],
            ...ex.sets.asMap().entries.map((entry) {
              final i = entry.key;
              final s = entry.value;
              final isWarmup = (s['is_warmup'] as int?) == 1;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Tooltip(
                      message: loc.workoutDeleteSetTooltip,
                      child: Semantics(
                        button: true,
                        label: loc.workoutDeleteSetTooltip,
                        excludeSemantics: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => deleteSet(s['id'] as String),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: Center(
                              child: Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isWarmup
                                      ? colors.tertiary.withAlpha(30)
                                      : colors.surfaceContainerHighest,
                                ),
                                child: Text(
                                  isWarmup
                                      ? loc.workoutDetailWarmupShort
                                      : '${i + 1}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: isWarmup ? colors.tertiary : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    for (final value in [
                      AppNumberFormat.decimalOrDash(s['weight'] as num?, 1),
                      (s['reps'] as int?)?.toString() ?? '-',
                      AppNumberFormat.decimalOrDash(s['rpe'] as num?, 1),
                    ])
                      Expanded(
                        flex: 3,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _editSetDialog(ex, i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              value,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontFeatures: AppUi.tabular,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => addSet(ex),
                icon: const Icon(Icons.add, size: 16),
                label: Text(
                  loc.activeWorkoutAddSet,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback onTap;
  final ThemeData theme;

  const _TimeField({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onTap,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppUi.tileRadius),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withAlpha(90),
          borderRadius: BorderRadius.circular(AppUi.tileRadius),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    value,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppUi.tabular,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.edit_outlined, size: 16, color: colors.primary),
          ],
        ),
      ),
    );
  }
}
