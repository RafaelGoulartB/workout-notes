import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/repositories/agenda_repository.dart';
import 'package:workout_notes/repositories/periodization_repository.dart';
import 'package:workout_notes/repositories/run_plan_repository.dart';
import 'package:workout_notes/screens/workout/routines_screen.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/utils/strength_routine_summary.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Assign days in calendar order, irrespective of tap order.
Map<DateTime, RoutineDaySummary> rotateDays(
  RoutineSummary routine,
  String? first,
  Set<DateTime> selected,
) {
  final days = routine.days.where((d) => d.exerciseCount > 0).toList();
  if (days.isEmpty) return {};
  final start = days.indexWhere((d) => d.id == first);
  final dates = selected.toList()..sort();
  return {
    for (final (index, date) in dates.indexed)
      date: days[((start < 0 ? 0 : start) + index) % days.length],
  };
}

class WeekPlannerScreen extends StatefulWidget {
  final DateTime start;
  const WeekPlannerScreen({super.key, required this.start});
  @override
  State<WeekPlannerScreen> createState() => _WeekPlannerScreenState();
}

class _WeekPlannerScreenState extends State<WeekPlannerScreen>
    with GuardedLoad {
  final _repo = AgendaRepository();
  final _selected = <DateTime>{};
  List<RoutineSummary> _routines = [];
  RoutineSummary? _routine;
  String? _first;
  Set<DateTime> _busy = {};
  Set<DateTime> _runs = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => guardedLoad(() async {
    final db = DatabaseHelper.instance;
    final (all, plan, sessions, runs) = await (
      db.routineRepo.getRoutineSummaries(),
      db.periodizationRepo.getRoutineSuggestion(widget.start),
      _repo.workouts(widget.start),
      db.runPlanRepo.getScheduledRuns(
        widget.start,
        addDays(widget.start, 6),
        hydrate: false,
      ),
    ).wait;
    final routines = all
        .where((r) => r.days.any((d) => d.exerciseCount > 0))
        .toList();
    final active = pickActiveRoutineId(
      routines: routines,
      plannedRoutineId: plan?.routineId,
    );
    final routine =
        routines.where((r) => r.id == active).firstOrNull ??
        routines.firstOrNull;
    if (!mounted) return;
    setState(() {
      _routines = routines;
      _routine = routine;
      _first = routine == null
          ? null
          : plan?.routineId == routine.id
          ? plan?.routineDayId
          : pickNextDayId(routine);
      _busy = {for (final w in sessions) w.date};
      _runs = {
        for (final r in runs)
          if (r.isPlanned) r.date,
      };
      _selected.clear();
    });
  }, showSpinner: true);

  Future<void> _save(Map<DateTime, RoutineDaySummary> assignments) async {
    if (_saving || assignments.isEmpty) return;
    setState(() => _saving = true);
    try {
      await _repo.schedule(
        assignments.map((key, value) => MapEntry(key, value.id)),
      );
      if (mounted) Navigator.pop(context, assignments.keys.first);
    } catch (_) {
      if (!mounted) return;
      showAppSnack(context, AppLocalizations.of(context)!.agendaFailed);
      setState(() => _saving = false);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final routine = _routine;
    final content = loadFailed
        ? LoadErrorView(onRetry: _load)
        : isLoading
        ? const Center(child: CircularProgressIndicator())
        : routine == null
        ? Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.event_note_outlined, size: 44),
                  const SizedBox(height: 16),
                  Text(l.agendaNeedRoutine, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RoutinesScreen(),
                        ),
                      );
                      if (mounted) await _load();
                    },
                    child: Text(l.routinesTitle),
                  ),
                ],
              ),
            ),
          )
        : _form(context, routine);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(l.agendaPlanTitle)),
        body: SafeArea(
          child: AbsorbPointer(absorbing: _saving, child: content),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, RoutineSummary routine) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final dates = List.generate(7, (i) => addDays(widget.start, i));
    final days = routine.days.where((d) => d.exerciseCount > 0).toList();
    final first = days.where((d) => d.id == _first).firstOrNull ?? days.first;
    final assignments = rotateDays(routine, first.id, _selected);
    final formatter = DateFormat.MMMEd(l.localeName);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              DropdownButtonFormField<RoutineSummary>(
                isExpanded: true,
                initialValue: routine,
                decoration: InputDecoration(
                  labelText: l.agendaRoutine,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final r in _routines)
                    DropdownMenuItem(
                      value: r,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (r) {
                  if (r != null) {
                    setState(() {
                      _routine = r;
                      _first = pickNextDayId(r);
                    });
                  }
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: ValueKey(routine.id),
                isExpanded: true,
                initialValue: first.id,
                decoration: InputDecoration(
                  labelText: l.agendaStartsWith,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final day in days)
                    DropdownMenuItem(
                      value: day.id,
                      child: Text(day.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() => _first = id),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  _busy.length == 7 ? l.agendaNoSpace : l.agendaPlanHint,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              AppSectionCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final date in dates)
                      CheckboxListTile(
                        key: ValueKey('slot-${dateKey(date)}'),
                        value: _selected.contains(date),
                        onChanged: _busy.contains(date)
                            ? null
                            : (v) => setState(() {
                                if (v == true) {
                                  _selected.add(date);
                                } else {
                                  _selected.remove(date);
                                }
                              }),
                        selected: _selected.contains(date),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.only(
                          left: 4,
                          right: 12,
                        ),
                        dense: true,
                        title: Text(
                          formatter.format(date),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            _busy.contains(date)
                                ? l.agendaBusy
                                : assignments[date]?.name ?? l.agendaFree,
                            if (_runs.contains(date)) l.workoutHomeHubRunTitle,
                          ].join(' · '),
                        ),
                        secondary: switch (assignments[date]) {
                          final day? when day.estimatedSeconds > 0 => Text(
                            RunFormatters.durationHoursMinutes(
                              day.estimatedSeconds,
                            ),
                            style: theme.textTheme.labelSmall,
                          ),
                          _ => null,
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('save-week'),
              icon: const Icon(Icons.event_available_outlined),
              onPressed: assignments.isEmpty || _saving
                  ? null
                  : () => _save(assignments),
              label: Text(
                assignments.isEmpty
                    ? l.agendaSave
                    : '${l.agendaSave} · ${l.exerciseDetailWorkoutCount(assignments.length)}',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
