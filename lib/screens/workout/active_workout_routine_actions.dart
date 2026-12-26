part of 'active_workout_screen.dart';

/// Handles routine import, rest preferences, exercise picking, and deletion.
mixin _ActiveWorkoutRoutineActions
    on State<ActiveWorkoutScreen>, _ActiveWorkoutController {
  Future<void> _importFromRoutine() async {
    final workoutId = _workoutId;
    if (workoutId == null) return;
    await showRoutineDayPicker(
      context,
      highlightToday: true,
      onSelected: (dayId) async {
        _routinePreview = false;
        await _workoutRepo.importRoutineDayToWorkout(workoutId, dayId);
        if (!mounted) return;
        await _loadExercises();
        if (mounted) setState(() {});
      },
    );
  }

  void _changeExerciseRestTime(ExerciseWithSets exercise, int currentRest) {
    final presets = [30, 60, 90, 120, 180];
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withAlpha(80),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.routinesRestTimeTitle,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              exercise.localizedName(AppLocalizations.of(context)!),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...presets.map(
                  (sec) => ChoiceChip(
                    label: Text(
                      sec >= 60 ? '${sec ~/ 60}min${sec % 60}s' : '${sec}s',
                    ),
                    selected: currentRest == sec,
                    onSelected: (_) {
                      _updateRestTimeAndClose(exercise, sec);
                      Navigator.pop(ctx);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _showCustomRestTimeDialog(exercise);
                },
                icon: const Icon(Icons.edit),
                label: Text(AppLocalizations.of(context)!.activeWorkoutCustom),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showCustomRestTimeDialog(ExerciseWithSets exercise) {
    final ctl = TextEditingController(
      text: exercise.restTimeSeconds.toString(),
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.activeWorkoutCustomTime),
        content: Row(
          children: [
            Expanded(
              child: TextField(
                controller: ctl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)!.commonSeconds,
                  border: const OutlineInputBorder(),
                ),
                autofocus: true,
              ),
            ),
            const SizedBox(width: 8),
            const Text('s'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(AppLocalizations.of(context)!.commonCancel),
          ),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(ctl.text);
              if (v != null && v > 0) {
                _updateRestTimeAndClose(exercise, v);
                Navigator.pop(ctx);
              }
            },
            child: Text(AppLocalizations.of(context)!.activeWorkoutSetValue),
          ),
        ],
      ),
    );
  }

  Future<void> _updateRestTimeAndClose(
    ExerciseWithSets exercise,
    int seconds,
  ) async {
    _routinePreview = false;
    await _workoutRepo.updateExerciseEntryRestTime(exercise.entryId, seconds);
    await _loadExercises();
    if (mounted) setState(() {});
  }

  Future<void> _pickExercise() async {
    final currentExerciseIds = _exercises.map((e) => e.exerciseId).toSet();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      useSafeArea: true,
      builder: (_) => ExercisePickerSheet(
        currentExerciseIds: currentExerciseIds,
        onExerciseAdded: (exercise) async {
          await addExercise(
            exercise['id'] as String,
            ExerciseLocaleHelper.exerciseName(
              AppLocalizations.of(context)!,
              exercise,
            ),
            ExerciseLocaleHelper.categoryName(
              AppLocalizations.of(context)!,
              exercise,
            ),
            Color(exercise['category_color'] as int? ?? 0xFF757575),
            restTimeSeconds: (exercise['default_rest_time'] as int?),
          );
        },
        onExerciseRemoved: (exercise) async {
          final exerciseId = exercise['id'] as String;
          _routinePreview = false;
          await _workoutRepo.removeExerciseEntryFromWorkout(
            _workoutId!,
            exerciseId,
          );
          if (mounted) {
            await _loadExercises();
            if (!mounted) return;
            setState(() {});
          }
        },
      ),
    );
  }

  Future<void> _deleteWorkout() async {
    final confirm = await showConfirmDialog(
      context,
      title: AppLocalizations.of(context)!.commonConfirmDelete,
      message: AppLocalizations.of(context)!.commonActionCannotBeUndone,
      confirmLabel: AppLocalizations.of(context)!.commonDelete,
      cancelLabel: AppLocalizations.of(context)!.commonCancel,
      destructive: true,
    );

    if (confirm == true && _workoutId != null) {
      // Stop any running timers
      _elapsedTimer?.cancel();
      _timerService.stop();
      unawaited(NotificationService.instance.cancelWorkoutTimer());

      await _workoutRepo.deleteWorkout(_workoutId!);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.workoutHomeDeleteWorkout,
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context, true);
      }
    }
  }
}
