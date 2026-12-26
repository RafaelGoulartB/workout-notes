import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/l10n/exercise_locale_helper.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/utils/exercise_equipment.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Persist selections in tap order, including a quick add followed by removal.
/// The caller can refresh the workout once when the sheet closes.
Future<bool> showWorkoutExercisePicker(
  BuildContext context,
  String workoutId,
  List<ExerciseWithSets> exercises, {
  VoidCallback? beforeChange,
}) async {
  final repo = DatabaseHelper.instance.workoutRepo;
  final loc = AppLocalizations.of(context)!;
  var changed = false;
  var failed = false;
  var pending = Future<void>.value();

  void save(Future<void> Function() write) {
    beforeChange?.call();
    pending = pending.then((_) async {
      try {
        await write();
        changed = true;
      } catch (error, stack) {
        debugPrint('Exercise selection failed: $error\n$stack');
        failed = true;
      }
    });
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ExercisePickerSheet(
      currentExerciseIds: {for (final e in exercises) e.exerciseId},
      onExerciseAdded: (exercise) => save(() async {
        await repo.addExerciseToWorkout(
          workoutId,
          exercise['id'] as String,
          restTimeSeconds: exercise['default_rest_time'] as int?,
        );
      }),
      onExerciseRemoved: (exercise) => save(
        () => repo.removeExerciseEntryFromWorkout(
          workoutId,
          exercise['id'] as String,
        ),
      ),
    ),
  );
  await pending;
  if (failed && context.mounted) {
    showAppSnack(context, loc.commonSomethingWentWrong);
  }
  return changed;
}

/// A bottom sheet that lets the user add/remove exercises to a workout or routine.
/// Keeps open and calls [onExerciseAdded] / [onExerciseRemoved] in real-time.
/// [currentExerciseIds] is the set of exercise IDs already present, shown with a check.
class ExercisePickerSheet extends StatefulWidget {
  final Set<String> currentExerciseIds;
  final void Function(Map<String, dynamic> exercise) onExerciseAdded;
  final void Function(Map<String, dynamic> exercise) onExerciseRemoved;

  const ExercisePickerSheet({
    super.key,
    required this.currentExerciseIds,
    required this.onExerciseAdded,
    required this.onExerciseRemoved,
  });

  @override
  State<ExercisePickerSheet> createState() => _ExercisePickerSheetState();
}

class _ExercisePickerSheetState extends State<ExercisePickerSheet>
    with GuardedLoad {
  final _exerciseRepo = DatabaseHelper.instance.exerciseRepo;
  List<Map<String, dynamic>> _categories = [];
  Map<String, List<Map<String, dynamic>>> _exercisesByCategory = {};
  String? _selectedCategoryId;
  String _search = '';
  late Set<String> _selectedIds;

  @override
  void initState() {
    super.initState();
    _selectedIds = Set.from(widget.currentExerciseIds);
    _load();
  }

  Future<void> _load() => guardedLoad(() async {
    _categories = await _exerciseRepo.getCategories();

    final exercises = await _exerciseRepo.getExercises();
    _exercisesByCategory = exercises.groupListsBy(
      (e) => e['category_id'] as String,
    );

    if (!mounted) return;
    setState(() => isLoading = false);
  });

  List<Map<String, dynamic>> get _filteredExercises {
    if (_selectedCategoryId == null) return [];

    final exercises = _exercisesByCategory[_selectedCategoryId] ?? [];
    if (_search.isEmpty) return exercises;

    final loc = AppLocalizations.of(context);
    if (loc != null) {
      return exercises.where((e) {
        return ExerciseLocaleHelper.exerciseMatchesSearch(loc, e, _search);
      }).toList();
    }

    return exercises.where((e) {
      final name = (e['name'] as String? ?? '').toLowerCase();
      return name.contains(_search.toLowerCase());
    }).toList();
  }

  void _toggleExercise(Map<String, dynamic> exercise) {
    final id = exercise['id'] as String;
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        widget.onExerciseRemoved(exercise);
      } else {
        _selectedIds.add(id);
        widget.onExerciseAdded(exercise);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final filtered = _filteredExercises;
    final selectedCategory = _selectedCategoryId != null
        ? _categories.firstWhere(
            (c) => c['id'] == _selectedCategoryId,
            orElse: () => <String, dynamic>{},
          )
        : <String, dynamic>{};

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (ctx, scrollCtrl) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(80),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Title row
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.routinesAddExercise,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (_selectedCategoryId != null)
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _selectedCategoryId = null;
                      _search = '';
                    }),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: Text(loc.activeWorkoutBack),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            if (isLoading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (loadFailed)
              Expanded(child: LoadErrorView(onRetry: _load))
            else if (_selectedCategoryId == null)
              // Show categories
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  itemCount: _categories.length,
                  itemBuilder: (ctx, i) {
                    final cat = _categories[i];
                    final catId = cat['id'] as String;
                    final exercises = _exercisesByCategory[catId] ?? [];
                    final color = Color(cat['color'] as int? ?? 0xFF757575);
                    final selectedCount = exercises
                        .where((e) => _selectedIds.contains(e['id']))
                        .length;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppSectionCard(
                        onTap: () => setState(() {
                          _selectedCategoryId = catId;
                          _search = '';
                        }),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            AppIconBadge(
                              Icons.fitness_center_rounded,
                              color: color,
                              size: 40,
                              iconSize: 22,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ExerciseLocaleHelper.categoryName(loc, cat),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    [
                                      loc.routinesExercisesValue(
                                        exercises.length,
                                      ),
                                      if (selectedCount > 0) '$selectedCount ✓',
                                    ].join(' · '),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: selectedCount > 0
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.onSurfaceVariant,
                                      fontWeight: selectedCount > 0
                                          ? FontWeight.w600
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              )
            else
              // Show exercises of selected category
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Category header
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Color(
                          selectedCategory['color'] as int? ?? 0xFF757575,
                        ).withAlpha(20),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        ExerciseLocaleHelper.categoryName(
                          loc,
                          selectedCategory,
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: Color(
                            selectedCategory['color'] as int? ?? 0xFF757575,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Search
                    TextField(
                      decoration: InputDecoration(
                        hintText: loc.exerciseLibrarySearch,
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerHighest
                            .withAlpha(80),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                    const SizedBox(height: 12),

                    // Exercise list
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                _search.isEmpty
                                    ? loc.routinesNoExercises
                                    : loc.exerciseLibraryNoResults,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollCtrl,
                              itemCount: filtered.length,
                              itemBuilder: (ctx, i) {
                                final ex = filtered[i];
                                final exId = ex['id'] as String;
                                final isSelected = _selectedIds.contains(exId);
                                final catColor = Color(
                                  selectedCategory['color'] as int? ??
                                      0xFF757575,
                                );

                                return ListTile(
                                  leading: Container(
                                    width: 8,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: catColor,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  title: Text(
                                    ExerciseLocaleHelper.exerciseName(
                                      AppLocalizations.of(context)!,
                                      ex,
                                    ),
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : null,
                                      color: isSelected
                                          ? theme.colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                  subtitle:
                                      ExerciseEquipment.label(
                                        loc,
                                        ex['equipment'] as String?,
                                      ).isNotEmpty
                                      ? Text(
                                          ExerciseEquipment.label(
                                            loc,
                                            ex['equipment'] as String?,
                                          ),
                                        )
                                      : null,
                                  trailing: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 200),
                                    child: isSelected
                                        ? Container(
                                            key: const ValueKey('check'),
                                            width: 32,
                                            height: 32,
                                            decoration: BoxDecoration(
                                              color: theme.colorScheme.primary,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.check,
                                              color:
                                                  theme.colorScheme.onPrimary,
                                              size: 20,
                                            ),
                                          )
                                        : Icon(
                                            Icons.add_circle_outline,
                                            key: const ValueKey('add'),
                                            color: theme.colorScheme.primary,
                                          ),
                                  ),
                                  onTap: () => _toggleExercise(ex),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
