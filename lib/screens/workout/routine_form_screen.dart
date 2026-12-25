import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/repositories/periodization_repository.dart';
import 'package:workout_notes/screens/workout/active_workout_screen.dart';
import 'package:workout_notes/screens/workout/routine_day_editor_screen.dart';
import 'package:workout_notes/utils/strength_routine_summary.dart';
import 'package:workout_notes/widgets/strength/routines/routine_day_card.dart';
import 'package:workout_notes/widgets/strength/routines/routine_muscle_widgets.dart';
import 'package:workout_notes/widgets/strength/routines/routine_sheets.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// One routine: summary hero, sets per muscle against the recommended range
/// and its training days.
class RoutineFormScreen extends StatefulWidget {
  final String routineId;
  const RoutineFormScreen({super.key, required this.routineId});

  @override
  State<RoutineFormScreen> createState() => _RoutineFormScreenState();
}

class _RoutineFormScreenState extends State<RoutineFormScreen>
    with GuardedLoad {
  final _repo = DatabaseHelper.instance.routineRepo;
  RoutineSummary? _routine;
  String? _nextDayId;
  List<RoutineDaySummary>? _pendingOrder;
  bool _savingDays = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => guardedLoad(() async {
    final token = loadToken;
    final routine = await _repo.getRoutineSummary(widget.routineId);
    String? nextDayId;
    if (routine != null) {
      try {
        final suggestion = await DatabaseHelper.instance.periodizationRepo
            .getRoutineSuggestion(DateTime.now());
        if (suggestion?.routineId == widget.routineId) {
          nextDayId = suggestion?.routineDayId;
        }
      } catch (_) {
        // Planning tables may not exist on older databases.
      }
      nextDayId ??= pickNextDayId(routine);
    }
    if (!mounted || !isLoadCurrent(token)) return;
    setState(() {
      _routine = routine;
      _nextDayId = nextDayId;
      isLoading = false;
    });
  });

  Future<void> _addDay({({String id, String name})? source}) async {
    if (_savingDays) return;
    final loc = AppLocalizations.of(context)!;
    final details = await showRoutineDetailsSheet(
      context,
      title: source == null ? loc.routinesNewDay : loc.routineFormDayDuplicate,
      nameLabel: loc.routinesDayName,
      nameHint: loc.routinesDayNameHint,
      initialName: source == null
          ? ''
          : loc.routinesDuplicateSuffix(source.name),
      submitLabel: source == null ? loc.routinesAddDay : loc.routinesDuplicate,
    );
    if (!mounted || details == null) return;
    await _saveDays(() async {
      if (source == null) {
        await _repo.addRoutineDay(widget.routineId, details.name);
      } else {
        final id = await _repo.duplicateRoutineDay(
          widget.routineId,
          source.id,
          details.name,
        );
        if (id == null) throw StateError('Source day no longer exists');
        if (mounted) {
          showAppSnack(context, loc.routineFormDayAdded(details.name));
        }
      }
    });
  }

  Future<void> _reorderDays(
    List<RoutineDaySummary> current,
    int from,
    int to,
  ) async {
    if (_savingDays || from == to || current != _routine?.days) return;
    final days = [...current];
    days.insert(to, days.removeAt(from));
    await _saveDays(
      () => _repo.reorderRoutineDays(
        widget.routineId,
        days.map((d) => d.id).toList(),
      ),
      order: days,
    );
  }

  // Keep drag feedback immediate. Reload after either result to restore the
  // persisted order on failure and refresh the summary and next-day badge.
  Future<void> _saveDays(
    Future<void> Function() write, {
    List<RoutineDaySummary>? order,
  }) async {
    setState(() {
      _savingDays = true;
      _pendingOrder = order;
    });
    try {
      await write();
    } catch (error, stack) {
      debugPrint('Saving routine days failed: $error\n$stack');
      if (!mounted) return;
      final loc = AppLocalizations.of(context)!;
      showAppSnack(
        context,
        order == null ? loc.commonSomethingWentWrong : loc.commonReorderError,
      );
    }
    if (mounted) await _load();
    if (!mounted) return;
    setState(() {
      _savingDays = false;
      _pendingOrder = null;
    });
  }

  Future<void> _editDetails() async {
    final loc = AppLocalizations.of(context)!;
    final routine = _routine;
    if (routine == null) return;
    final details = await showRoutineDetailsSheet(
      context,
      title: loc.routinesEdit,
      nameLabel: loc.routinesName,
      submitLabel: loc.commonSave,
      initialName: routine.name,
      withNotes: true,
      initialNotes: routine.notes ?? '',
      notesLabel: loc.routinesNotes,
      notesHint: loc.routinesNotesHint,
    );
    if (details == null) return;
    await _repo.updateRoutine(
      widget.routineId,
      name: details.name,
      notes: details.notes,
    );
    if (mounted) await _load();
  }

  Future<void> _deleteRoutine() async {
    final loc = AppLocalizations.of(context)!;
    final routine = _routine;
    if (routine == null) return;
    final confirmed = await confirmRoutineDestructive(
      context,
      title: loc.routinesDeleteConfirm(routine.name),
      content: loc.routinesDeleteRoutineContent,
    );
    if (!confirmed) return;
    await _repo.deleteRoutine(widget.routineId);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _openDay(RoutineDaySummary day, int index) async {
    final loc = AppLocalizations.of(context)!;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoutineDayEditorScreen(
          routineDayId: day.id,
          routineId: widget.routineId,
          dayName: day.name.isEmpty
              ? loc.routineDayDefaultName(index + 1)
              : day.name,
          dayNotes: day.notes,
        ),
      ),
    );
    // Exercises and sets may have changed inside the editor.
    if (mounted) await _load();
  }

  Future<void> _startDay(RoutineDaySummary day) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ActiveWorkoutScreen(
          routineId: widget.routineId,
          routineDayId: day.id,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final routine = _routine;

    return Scaffold(
      appBar: AppBar(
        title: Text(routine?.name ?? loc.routinesTitle),
        centerTitle: true,
        actions: [
          if (routine != null)
            PopupMenuButton<String>(
              tooltip: loc.commonMoreOptions,
              onSelected: (value) {
                if (value == 'edit') _editDetails();
                if (value == 'delete') _deleteRoutine();
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(loc.routineEditDetails),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    loc.routinesDelete,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ),
              ],
            ),
        ],
      ),
      // The empty state carries its own "add day" button.
      floatingActionButton: routine == null || routine.days.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _addDay,
              icon: const Icon(Icons.add),
              label: Text(loc.routinesAddDay),
            ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? LoadErrorView(onRetry: _load)
          : routine == null
          ? const SizedBox.shrink()
          : routine.days.isEmpty
          ? _buildEmptyDays(context, loc, routine)
          : RefreshIndicator(
              onRefresh: _load,
              child: _buildDays(context, loc, routine),
            ),
    );
  }

  Widget _buildDays(
    BuildContext context,
    AppLocalizations loc,
    RoutineSummary routine,
  ) {
    final days = _pendingOrder ?? routine.days;
    return ReorderableListView.builder(
      padding: AppUi.screenPadding.copyWith(top: 8),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RoutineHero(routine: routine),
          const SizedBox(height: 12),
          RoutineWeeklyMusclesCard(muscles: routine.muscles),
          AppSectionHeader(
            loc.routineDaysSection,
            padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
          ),
          if (days.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                loc.routineFormDayReorderHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
      itemCount: days.length,
      buildDefaultDragHandles: days.length > 1 && !_savingDays,
      onReorderItem: (from, to) => _reorderDays(days, from, to),
      itemBuilder: (_, i) {
        final day = days[i];
        return Padding(
          key: ValueKey(day.id),
          padding: const EdgeInsets.only(bottom: 10),
          child: RoutineDayCard(
            day: day,
            index: i,
            isNext: day.id == _nextDayId,
            onOpen: () => _openDay(day, i),
            onStart: () => _startDay(day),
            onDuplicate: (name) => _addDay(source: (id: day.id, name: name)),
            onMoveUp: i == 0 ? null : () => _reorderDays(days, i, i - 1),
            onMoveDown: i == days.length - 1
                ? null
                : () => _reorderDays(days, i, i + 1),
          ),
        );
      },
    );
  }

  Widget _buildEmptyDays(
    BuildContext context,
    AppLocalizations loc,
    RoutineSummary routine,
  ) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.calendar_view_week_rounded,
              size: 72,
              color: theme.colorScheme.primary.withAlpha(80),
            ),
            const SizedBox(height: 20),
            Text(
              loc.routinesDayEmpty,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              loc.routinesDayEmptySubtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _addDay,
              icon: const Icon(Icons.add),
              label: Text(loc.routinesAddDay),
            ),
          ],
        ),
      ),
    );
  }
}
