part of 'active_workout_screen.dart';

/// Owns mutable workout state, timer coordination, and set mutations.
mixin _ActiveWorkoutController on State<ActiveWorkoutScreen> {
  final _workoutRepo = DatabaseHelper.instance.workoutRepo;
  final _routineRepo = DatabaseHelper.instance.routineRepo;
  final _settingsRepo = DatabaseHelper.instance.settingsRepo;
  final _summaryService = WorkoutSummaryService();
  final _timerService = RestTimerService.instance;
  bool _isLoading = true;
  bool _loadFailed = false;
  String? _workoutId;

  /// The exercises came from a routine day (opened or picked here) and the
  /// user has neither started nor edited it. Set this false before the
  /// first write so navigating back cannot discard an edit in flight.
  bool _routinePreview = false;

  /// True when this screen inserted the workout row itself (a new workout,
  /// not one opened by id), so it may discard it if it stays blank.
  bool _createdHere = false;

  /// Exercises whose category is aerobic (not strength); they never count for
  /// strength records.
  Set<String> _cardioExerciseIds = {};

  // Timer tracking
  DateTime? _timerStart;
  DateTime? _timerEnd;
  Timer? _elapsedTimer; // periodic tick for live elapsed time

  /// The workout clock. Only the header listens to it, so the once-a-second
  /// tick never rebuilds the whole screen.
  final ValueNotifier<String> _elapsed = ValueNotifier<String>('00:00');
  bool _isPaused = false;
  DateTime? _pauseStart;

  // Settings
  bool _autoStartTimer = false;

  List<ExerciseWithSets> _exercises = [];
  Map<String, ExerciseVolumeComparison> _exerciseVolumeComparisons = {};
  List<CategoryVolumeComparison> _categoryVolumeComparisons = [];

  Map<String, List<ExercisePerformance>> _history = {};

  /// Completed volume of each exercise's previous session (one grouped
  /// query per full load). It does not change while this workout is edited,
  /// so set edits recompute the comparisons from memory.
  Map<String, double> _lastVolumes = {};
  bool _isVolumeSummaryExpanded = false;

  /// Handles drag-to-reorder of exercises during an active workout.
  /// Updates the local list order optimistically and persists the new
  /// `order_index` values in a single batch transaction.
  ///
  /// The framework's `onReorderItem` callback already adjusts `newIndex` to
  /// account for the item removed at `oldIndex`, so we use `newIndex`
  /// directly as the insert position.
  Future<void> _onReorderExercises(int oldIndex, int newIndex) async {
    if (_workoutId == null) return;
    if (oldIndex == newIndex) return;

    _routinePreview = false;
    final reordered = List<ExerciseWithSets>.from(_exercises);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    setState(() => _exercises = reordered);

    final orderedIds = reordered.map((e) => e.entryId).toList(growable: false);
    try {
      await _workoutRepo.reorderWorkoutExercises(_workoutId!, orderedIds);
    } catch (e, stack) {
      debugPrint('active_workout_controller: action failed: $e\n$stack');
      // Roll back to the persisted order on failure.
      if (!mounted) return;
      await _loadExercises();
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.commonReorderError),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Provides a subtle visual lift + shadow while dragging an exercise
  /// card during reorder, matching Material 3 guidance.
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

  /// Starts the once-a-second clock and (re)posts the ongoing notification.
  /// The notification carries a system chronometer, so it is not refreshed
  /// every second: it is posted here, on state changes, and never again.
  void _startElapsedTimer() {
    _elapsedTimer?.cancel();
    _refreshElapsed();
    _elapsedTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _refreshElapsed(),
    );
    final start = _timerStart;
    if (start != null) {
      unawaited(
        NotificationService.instance.showWorkoutTimer(startedAt: start),
      );
    }
  }

  void _refreshElapsed() {
    final start = _timerStart;
    if (!mounted || start == null || _timerEnd != null) return;
    _elapsed.value = DurationFormat.elapsed(
      DateTime.now().difference(start).inSeconds,
    );
  }

  Future<void> _initialize() async {
    if (_loadFailed) {
      setState(() {
        _loadFailed = false;
        _isLoading = true;
      });
    }
    try {
      await _openWorkout();
    } catch (error, stack) {
      debugPrint('Active workout failed to open: $error\n$stack');
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _isLoading = false;
      });
    }
  }

  Future<void> _openWorkout() async {
    // Load settings
    final settings = await _settingsRepo.getAllSettings();
    _autoStartTimer = settings['auto_start_workout_timer'] == 'true';

    if (widget.workoutId != null) {
      await _loadExistingWorkout(widget.workoutId!);
    } else if (widget.routineDayId != null) {
      await _createFromRoutine();
    } else {
      await _createNewWorkout();
    }
    if (!mounted) {
      _discardBlankWorkout();
      return;
    }
    setState(() => _isLoading = false);
  }

  Future<void> _createNewWorkout() async {
    // Older versions inserted a row for every "new workout" even when nothing
    // was ever added; clear those leftovers before starting a fresh one.
    await _workoutRepo.deleteAbandonedBlankWorkouts();
    final id = await _workoutRepo.createWorkout();
    _workoutId = id;
    _createdHere = true;
    // start_time is NOT set until user clicks "Iniciar"
  }

  /// Drops the workout row when the screen closes with nothing in it (no
  /// exercises, no notes, not finished), so leaving a blank workout does not
  /// leave an orphan in the calendar or history. Workouts opened by id are
  /// never touched.
  void _discardBlankWorkout() {
    final id = _workoutId;
    if (id == null || !_createdHere) return;
    // A routine day opened here but never started (no timer, nothing
    // completed) is only a preview: keep nothing behind, otherwise the next
    // "new workout" would resume it.
    if (_routinePreview && _timerStart == null) {
      _workoutRepo.deleteUntouchedDraft(id);
      return;
    }
    if (_exercises.isNotEmpty) return;
    final hadTimer = _timerStart != null;
    _workoutRepo.deleteIfBlank(id).then((deleted) {
      if (deleted && hadTimer) {
        NotificationService.instance.cancelWorkoutTimer();
      }
    });
  }

  Future<void> _loadExistingWorkout(String id) async {
    _workoutId = id;
    final workout = await _workoutRepo.getWorkout(id);
    if (workout != null) {
      final startStr = workout['start_time'] as String?;
      if (startStr != null) _timerStart = DateTime.parse(startStr);
      final endStr = workout['end_time'] as String?;
      if (endStr != null) _timerEnd = DateTime.parse(endStr);
      final pauseStr = workout['pause_start_time'] as String?;

      // If the app was closed while paused, treat the reopen as an implicit
      // resume: shift the start time forward by the elapsed pause duration
      // and clear the pause state so the pause time is not counted.
      if (pauseStr != null && _timerStart != null && _timerEnd == null) {
        final pauseStart = DateTime.parse(pauseStr);
        final pausedDuration = DateTime.now().difference(pauseStart);
        _timerStart = _timerStart!.add(pausedDuration);
        await _workoutRepo.clearWorkoutPause(_workoutId!, _timerStart!);
      }

      if (_timerStart != null && _timerEnd == null) {
        _startElapsedTimer();
      }
      if (_timerStart != null && _timerEnd != null) {
        _updateElapsedStr();
      }

      await _loadExercises();
    }
  }

  void _updateElapsedStr() {
    if (!mounted) return;
    if (_timerStart == null) {
      _elapsed.value = '00:00';
      return;
    }
    final end = _timerEnd ?? DateTime.now();
    _elapsed.value = DurationFormat.elapsed(
      end.difference(_timerStart!).inSeconds,
    );
  }

  Future<void> _createFromRoutine() async {
    if (widget.routineDayId == null) return;
    final id = await _workoutRepo.createRoutinePreview(widget.routineDayId!);
    _workoutId = id;
    _createdHere = true;
    _routinePreview = true;
    await _loadExercises();
  }

  /// Reads the whole workout (three queries, whatever the number of
  /// exercises). Set edits do not come through here: they update the list in
  /// memory.
  Future<void> _loadExercises() async {
    final workoutId = _workoutId;
    if (workoutId == null) return;
    final entries = await _workoutRepo.getWorkoutExercises(workoutId);
    final setsByEntry = await _workoutRepo.getWorkoutSetsByEntry(workoutId);
    final history = await _workoutRepo.recentPerformances(workoutId);
    final loadedExercises = <ExerciseWithSets>[];
    final cardioIds = <String>{};
    for (final entry in entries) {
      final entryId = entry['id'] as String;
      if (entry['category_energy'] == 'aerobic') {
        cardioIds.add(entry['exercise_id'] as String);
      }
      loadedExercises.add(
        ExerciseWithSets(
          entryId: entryId,
          exerciseId: entry['exercise_id'] as String,
          name: entry['exercise_name'] as String? ?? '',
          localeKey: entry['exercise_locale_key'] as String?,
          categoryId: entry['category_id'] as String?,
          exerciseType: entry['exercise_type'] as String? ?? 'weightReps',
          weightIncrement: (entry['weight_increment'] as num?)?.toDouble() ?? 1,
          categoryName: entry['category_name'] as String? ?? '',
          categoryColor: Color(entry['category_color'] as int? ?? 0xFF757575),
          sets: List<Map<String, dynamic>>.from(
            setsByEntry[entryId] ?? const [],
          ),
          restTimeSeconds: (entry['rest_time_seconds'] as int?) ?? 90,
        ),
      );
    }
    _exercises = loadedExercises;
    _cardioExerciseIds = cardioIds;
    _history = history;
    _lastVolumes = {
      for (final e in history.entries) e.key: e.value.first.volume,
    };
    _refreshComparisons();
  }

  /// Recomputes the volume comparisons from the sets in memory.
  void _refreshComparisons() {
    final comparisons = WorkoutVolumeComparisons.compute(
      _exercises,
      _lastVolumes,
    );
    _exerciseVolumeComparisons = comparisons.exercises;
    _categoryVolumeComparisons = comparisons.categories;
  }

  ExerciseWithSets? _exerciseByEntry(String entryId) {
    for (final exercise in _exercises) {
      if (exercise.entryId == entryId) return exercise;
    }
    return null;
  }

  /// Replaces the in-memory set with [row] (or appends it when new).
  void _upsertSet(ExerciseWithSets exercise, Map<String, dynamic> row) {
    final index = exercise.sets.indexWhere((s) => s['id'] == row['id']);
    if (index >= 0) {
      exercise.sets[index] = row;
    } else {
      exercise.sets.add(row);
    }
  }

  // ===================== TIMER CARD ACTIONS =====================

  Future<void> _startTimer() async {
    if (_workoutId == null) return;
    final now = DateTime.now();
    _timerStart = now;
    _timerEnd = null;
    await _workoutRepo.startWorkoutTimer(_workoutId!);
    if (!mounted) return;
    _elapsed.value = '00:00';
    _startElapsedTimer();
    setState(() {});
  }

  Future<void> _stopTimer() async {
    if (_workoutId == null) return;
    final now = DateTime.now();
    _timerEnd = now;
    _elapsedTimer?.cancel();
    await _workoutRepo.stopWorkoutTimer(_workoutId!);
    unawaited(NotificationService.instance.cancelWorkoutTimer());
    _updateElapsedStr();
    if (mounted) setState(() {});
  }

  Future<void> _pauseTimer() async {
    if (_workoutId == null || _isPaused || _timerStart == null) return;
    _pauseStart = DateTime.now();
    _isPaused = true;
    _elapsedTimer?.cancel();
    // The chronometer would keep counting through the pause: freeze the
    // notification on the time reached.
    unawaited(
      NotificationService.instance.showWorkoutTimer(
        startedAt: _timerStart!,
        pausedElapsed: _elapsed.value,
      ),
    );
    // Persist the pause start so the pause time is not counted even if the
    // app is closed or reloaded before resuming.
    await _workoutRepo.setWorkoutPause(_workoutId!, _pauseStart!);
    if (mounted) setState(() {});
  }

  Future<void> _resumeTimer() async {
    if (_workoutId == null || !_isPaused || _pauseStart == null) return;
    final now = DateTime.now();
    final pausedDuration = now.difference(_pauseStart!);
    _timerStart = _timerStart!.add(pausedDuration);
    _pauseStart = null;
    _isPaused = false;
    // Persist the shifted start time and clear the pause state so the
    // adjustment survives an app reload.
    await _workoutRepo.clearWorkoutPause(_workoutId!, _timerStart!);
    if (!mounted) return;
    _startElapsedTimer();
    setState(() {});
  }

  Future<void> _resetTimer() async {
    final confirm = await showConfirmDialog(
      context,
      title: AppLocalizations.of(context)!.activeWorkoutResetTimer,
      message: AppLocalizations.of(context)!.activeWorkoutResetTimerContent,
      confirmLabel: AppLocalizations.of(context)!.activeWorkoutReset,
      cancelLabel: AppLocalizations.of(context)!.commonCancel,
      destructive: true,
    );
    if (confirm == true && _workoutId != null) {
      _timerStart = null;
      _timerEnd = null;
      _isPaused = false;
      _pauseStart = null;
      _elapsedTimer?.cancel();
      _elapsed.value = '00:00';
      await _workoutRepo.resetWorkoutTimer(_workoutId!);
      unawaited(NotificationService.instance.cancelWorkoutTimer());
      if (mounted) setState(() {});
    }
  }

  // ===================== EXERCISE ACTIONS =====================

  Future<void> addExercise(
    String exerciseId,
    String name,
    String catName,
    Color catColor, {
    int? restTimeSeconds,
  }) async {
    final workoutId = _workoutId;
    if (workoutId == null) return;
    // Inserts the entry and fills its sets from the exercise's last workout.
    _routinePreview = false;
    await _workoutRepo.addExerciseToWorkout(
      workoutId,
      exerciseId,
      restTimeSeconds: restTimeSeconds,
    );
    await _loadExercises();
    if (mounted) setState(() {});
  }

  Future<void> _addSet(ExerciseWithSets exercise) async {
    double? lastWeight;
    int? lastReps;
    double? lastDistance;
    int? lastTimeSeconds;
    bool lastWarmup = false;
    if (exercise.sets.isNotEmpty) {
      final last = exercise.sets.last;
      lastWeight = (last['weight'] as num?)?.toDouble();
      lastReps = (last['reps'] as int?);
      lastDistance = (last['distance'] as num?)?.toDouble();
      lastTimeSeconds = (last['time_seconds'] as int?);
      lastWarmup = (last['is_warmup'] as int?) == 1;
    }

    _routinePreview = false;
    final setId = await _workoutRepo.addSet(
      exerciseEntryId: exercise.entryId,
      weight: lastWeight,
      reps: lastReps,
      distance: lastDistance,
      timeSeconds: lastTimeSeconds,
      isWarmup: lastWarmup,
    );
    final row = await _workoutRepo.getSet(setId);
    if (!mounted) return;
    final target = _exerciseByEntry(exercise.entryId);
    if (target == null || row == null) return;
    setState(() {
      _upsertSet(target, row);
      _refreshComparisons();
    });
  }

  Future<void> _reuse(List<SetValueChange> changes, {bool undo = false}) async {
    if (!mounted || _timerEnd != null || changes.isEmpty) return;
    final loc = AppLocalizations.of(context)!;
    _routinePreview = false;
    try {
      final applied = await _workoutRepo.applySetValues(changes);
      if (!mounted) return;
      if (applied.isEmpty) {
        showAppSnack(context, loc.activeWorkoutNoChanges);
        return;
      }
      setState(() {
        for (final change in applied) {
          final exercise = _exerciseByEntry(change.entryId);
          if (exercise == null) continue;
          final i = exercise.sets.indexWhere((s) => s['id'] == change.setId);
          if (i < 0) continue;
          final row = exercise.sets[i];
          if (row['is_complete'] == 1 ||
              change.before.entries.any((e) => row[e.key] != e.value)) {
            continue;
          }
          exercise.sets[i] = {...row, ...change.after};
        }
        _refreshComparisons();
      });
      if (!undo) {
        showAppSnack(
          context,
          loc.activeWorkoutCopied(applied.length),
          action: SnackBarAction(
            label: loc.commonUndo,
            onPressed: () => unawaited(
              _reuse([for (final patch in applied) patch.reversed], undo: true),
            ),
          ),
        );
      }
    } catch (error, stack) {
      debugPrint('Could not apply previous values: $error\n$stack');
      if (mounted) showAppSnack(context, loc.commonSomethingWentWrong);
    }
  }

  Future<void> _toggleSet(String setId) async {
    ExerciseWithSets? parentExercise;
    Map<String, dynamic>? theSet;
    for (final ex in _exercises) {
      for (final s in ex.sets) {
        if (s['id'] == setId) {
          parentExercise = ex;
          theSet = s;
          break;
        }
      }
      if (parentExercise != null) break;
    }
    if (parentExercise == null || theSet == null) return;

    final wasComplete = (theSet['is_complete'] as int?) == 1;
    _routinePreview = false;
    await _workoutRepo.toggleSetComplete(setId);
    if (!mounted) return;
    // Completion does not change any volume comparison (it counts every
    // working set), so only the set itself is updated.
    final sets = _exerciseByEntry(parentExercise.entryId)?.sets;
    if (sets == null) return;
    final index = sets.indexWhere((s) => s['id'] == setId);
    if (index < 0) return;
    setState(() {
      sets[index] = {...sets[index], 'is_complete': wasComplete ? 0 : 1};
    });

    if (!wasComplete) {
      // Check if all sets are now complete (this was the last one)
      bool allComplete = true;
      for (final ex in _exercises) {
        for (final s in ex.sets) {
          if ((s['is_complete'] as int?) != 1) {
            allComplete = false;
            break;
          }
        }
        if (!allComplete) break;
      }

      // If this was the last set, cancel any active rest timer
      if (allComplete) {
        if (_timerService.isActive) {
          _timerService.stop();
        }
      } else {
        // Auto-start rest timer for next set
        _timerService.start(parentExercise.restTimeSeconds);
      }

      // Auto-start workout timer if enabled and not started
      if (_autoStartTimer && _timerStart == null && _timerEnd == null) {
        await _startTimer();
      }

      // Auto-stop workout timer if all sets are now complete
      if (_autoStartTimer &&
          allComplete &&
          _timerStart != null &&
          _timerEnd == null) {
        await _stopTimer();
      }
    }
  }

  Future<void> _editSetDialog(
    String setId,
    Map<String, dynamic> setData,
    String exerciseName,
    int setNumber,
    String exerciseType,
    double weightIncrement,
  ) async {
    double weight = (setData['weight'] as num?)?.toDouble() ?? 0;
    int reps = (setData['reps'] as int?) ?? 0;
    double distance = (setData['distance'] as num?)?.toDouble() ?? 0;
    int timeSeconds = (setData['time_seconds'] as int?) ?? 0;
    double? rpe = (setData['rpe'] as num?)?.toDouble();
    final commentCtl = TextEditingController(
      text: (setData['comment'] as String?) ?? '',
    );
    bool isWarmup = (setData['is_warmup'] as int?) == 1;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
            left: 16,
            right: 16,
            top: 8,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(
                        ctx,
                      ).colorScheme.onSurfaceVariant.withAlpha(80),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Title
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        AppLocalizations.of(context)!.activeWorkoutEditSet,
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      '$exerciseName • ${AppLocalizations.of(context)!.activeWorkoutSetLabel(setNumber)}',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Comment (top)
                TextField(
                  controller: commentCtl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(
                      context,
                    )!.activeWorkoutSetNote,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 8),

                // Warmup toggle
                Row(
                  children: [
                    Icon(
                      Icons.whatshot,
                      size: 16,
                      color: isWarmup
                          ? Colors.orange
                          : Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      AppLocalizations.of(context)!.activeWorkoutWarmup,
                      style: Theme.of(ctx).textTheme.bodyMedium,
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 28,
                      child: Switch.adaptive(
                        value: isWarmup,
                        onChanged: (v) => setSheetState(() => isWarmup = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Field controls based on exercise type
                WorkoutSetFieldControls(
                  exerciseType: exerciseType,
                  weight: weight,
                  reps: reps,
                  distance: distance,
                  timeSeconds: timeSeconds,
                  weightIncrement: weightIncrement,
                  showPace: true,
                  onWeightChanged: (value) =>
                      setSheetState(() => weight = value),
                  onRepsChanged: (value) => setSheetState(() => reps = value),
                  onDistanceChanged: (value) =>
                      setSheetState(() => distance = value),
                  onTimeChanged: (value) =>
                      setSheetState(() => timeSeconds = value),
                ),
                const SizedBox(height: 16),

                // RPE
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8, top: 6),
                        child: Text(
                          'RPE',
                          style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ...List.generate(11, (i) {
                        final val = i.toDouble();
                        final isSet = rpe != null && rpe!.round() == i;
                        return Padding(
                          padding: const EdgeInsets.only(right: 4, top: 4),
                          child: GestureDetector(
                            onTap: () => setSheetState(() {
                              rpe = (rpe == val) ? null : val;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSet
                                    ? Theme.of(ctx).colorScheme.primary
                                    : Colors.transparent,
                                border: Border.all(
                                  color: isSet
                                      ? Theme.of(ctx).colorScheme.primary
                                      : Theme.of(
                                          ctx,
                                        ).colorScheme.outlineVariant,
                                  width: 1.5,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  i == 0 ? '-' : '$i',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isSet
                                        ? Theme.of(ctx).colorScheme.onPrimary
                                        : Theme.of(ctx).colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(AppLocalizations.of(context)!.commonCancel),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(AppLocalizations.of(context)!.commonSave),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );

    if (result == true && _workoutId != null) {
      _routinePreview = false;
      await _workoutRepo.updateSet(
        setId,
        weight: weight,
        reps: reps,
        distance: distance,
        timeSeconds: timeSeconds,
        rpe: rpe,
        comment: commentCtl.text,
        isWarmup: isWarmup,
      );
      final row = await _workoutRepo.getSet(setId);
      if (!mounted || row == null) return;
      final target = _exerciseByEntry(row['exercise_entry_id'] as String);
      if (target == null) return;
      setState(() {
        _upsertSet(target, row);
        _refreshComparisons();
      });
    }
  }

  Future<void> _removeExercise(ExerciseWithSets exercise) async {
    final confirm = await showConfirmDialog(
      context,
      title: AppLocalizations.of(context)!.activeWorkoutRemoveExercise,
      message: AppLocalizations.of(context)!.activeWorkoutRemoveExerciseContent(
        exercise.localizedName(AppLocalizations.of(context)!),
      ),
      confirmLabel: AppLocalizations.of(context)!.activeWorkoutRemove,
      cancelLabel: AppLocalizations.of(context)!.commonCancel,
      destructive: true,
    );

    if (confirm == true && _workoutId != null) {
      _routinePreview = false;
      await _workoutRepo.deleteExerciseEntry(exercise.entryId);
      if (mounted) {
        setState(() {
          _exercises = [
            for (final e in _exercises)
              if (e.entryId != exercise.entryId) e,
          ];
          _refreshComparisons();
        });
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.activeWorkoutRemoved(
                exercise.localizedName(AppLocalizations.of(context)!),
              ),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _deleteSet(String setId) async {
    _routinePreview = false;
    final deleted = await _workoutRepo.deleteSet(setId);
    if (!mounted) return;
    setState(() {
      for (final exercise in _exercises) {
        exercise.sets.removeWhere((s) => s['id'] == setId);
      }
      _refreshComparisons();
    });
    if (deleted == null) return;
    showSetDeletedSnackBar(context, onUndo: () => _restoreSet(deleted));
  }

  /// Puts a deleted set back with its original id, position and values.
  Future<void> _restoreSet(Map<String, dynamic> row) async {
    final restored = await _workoutRepo.restoreSet(row);
    if (!restored || !mounted) return;
    setState(() {
      for (final exercise in _exercises) {
        if (exercise.entryId != row['exercise_entry_id']) continue;
        exercise.sets
          ..add(row)
          ..sort(
            (a, b) => ((a['order_index'] as int?) ?? 0).compareTo(
              (b['order_index'] as int?) ?? 0,
            ),
          );
      }
      _refreshComparisons();
    });
  }

  Future<void> _finishWorkout() async {
    if (_workoutId == null) return;
    if (_exercises.isEmpty) return;
    final loc = AppLocalizations.of(context)!;

    // Stop timer if still running or paused
    if (_timerStart != null && _timerEnd == null) {
      if (_isPaused) {
        await _resumeTimer();
      }
      await _stopTimer();
    }

    // Compute workout summary with PR detection
    final summary = await _summaryService.compute(
      loc: loc,
      workoutId: _workoutId,
      exercises: _exercises,
      cardioExerciseIds: _cardioExerciseIds,
      timerStart: _timerStart,
      timerEnd: _timerEnd,
    );

    if (!mounted) return;

    // Unified finish sheet
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => FinishWorkoutSheet(summary: summary),
    );

    if (result == null || !mounted) return;

    final feeling = result['feeling'] as int;
    final comment = result['comment'] as String? ?? '';

    await _workoutRepo.finishWorkout(
      _workoutId!,
      comment: comment,
      feelingRating: feeling,
      estimatedCalories: summary.estimatedCalories,
    );

    if (mounted) {
      final loc = AppLocalizations.of(context)!;
      final msg = summary.prs.isNotEmpty
          ? loc.activeWorkoutFinishedWithPRs(summary.prs.length)
          : loc.activeWorkoutFinished;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
      );
      Navigator.pop(context, true);
    }
  }

  Future<void> _openRestTimer() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RestTimerScreen()),
    );
  }
}
