import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/widgets/strength/exercises/exercise_picker_sheet.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/ui.dart';
import 'package:workout_notes/widgets/workout/set_deleted_snack_bar.dart';

/// Exercise edits are saved immediately in both the planner and the editor.
/// Refreshing them must leave unsaved times, ratings and notes alone.
mixin WorkoutEditorActions<T extends StatefulWidget>
    on State<T>, GuardedLoad<T> {
  final workoutRepo = DatabaseHelper.instance.workoutRepo;
  String get workoutId;
  ScaffoldMessengerState? get editorMessenger => ScaffoldMessenger.of(context);
  List<ExerciseWithSets> exercises = [];

  int get totalSets => exercises.fold(0, (sum, e) => sum + e.sets.length);

  Future<void> reloadExercises() => guardedLoad(() async {
    final token = loadToken;
    final rows = await workoutRepo.getExercisesWithSets(workoutId);
    if (mounted && isLoadCurrent(token)) setState(() => exercises = rows);
  });

  Future<void> pickExercise() async {
    final changed = await showWorkoutExercisePicker(
      context,
      workoutId,
      exercises,
    );
    if (changed && mounted) await reloadExercises();
  }

  Future<void> removeExercise(ExerciseWithSets exercise) async {
    final loc = AppLocalizations.of(context)!;
    final name = exercise.localizedName(loc);
    final confirm = await showConfirmDialog(
      context,
      title: loc.activeWorkoutRemoveExercise,
      message: loc.activeWorkoutRemoveExerciseContent(name),
      confirmLabel: loc.commonDelete,
      destructive: true,
    );
    if (confirm != true) return;
    await workoutRepo.deleteExerciseEntry(exercise.entryId);
    if (!mounted) return;
    setState(() => exercises.removeWhere((e) => e.entryId == exercise.entryId));
    _showMessage(loc.activeWorkoutRemoved(name));
  }

  Future<void> addSet(ExerciseWithSets exercise) async {
    await workoutRepo.addSet(exercise);
    if (mounted) await reloadExercises();
  }

  Future<void> deleteSet(String setId) async {
    final deleted = await workoutRepo.deleteSet(setId);
    if (deleted == null || !mounted) return;
    await reloadExercises();
    if (!mounted) return;
    showSetDeletedSnackBar(
      context,
      messenger: editorMessenger,
      onUndo: () async {
        final restored = await workoutRepo.restoreSet(deleted);
        if (restored && mounted) await reloadExercises();
      },
    );
  }

  Future<void> reorderExercises(int from, int to) async {
    if (from == to) return;
    setState(() => exercises.insert(to, exercises.removeAt(from)));
    try {
      await workoutRepo.reorderWorkoutExercises(workoutId, [
        for (final exercise in exercises) exercise.entryId,
      ]);
    } catch (error, stack) {
      debugPrint('Workout reorder failed: $error\n$stack');
      if (!mounted) return;
      await reloadExercises();
      if (mounted) {
        _showMessage(AppLocalizations.of(context)!.commonReorderError);
      }
    }
  }

  void _showMessage(String message) => editorMessenger?.showSnackBar(
    SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
  );
}
