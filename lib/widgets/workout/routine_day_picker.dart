import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/repositories/periodization_repository.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Pick a routine, then a day. Only the caller knows whether to append to a
/// session or create one. Dismissing either sheet must leave the workout alone.
Future<void> showRoutineDayPicker(
  BuildContext context, {
  bool highlightToday = false,
  required Future<void> Function(String dayId) onSelected,
}) async {
  final loc = AppLocalizations.of(context)!;
  final repo = DatabaseHelper.instance.routineRepo;
  try {
    final routines = await repo.getRoutines();
    if (!context.mounted) return;
    if (routines.isEmpty) {
      showAppSnack(context, loc.activeWorkoutNoRoutineFound);
      return;
    }

    final planned = highlightToday
        ? await _plannedRoutineIds()
        : const <String>{};
    if (!context.mounted) return;
    final routine = await _choose(
      context,
      planned.isEmpty
          ? routines
          : [
              for (final row in routines)
                if (planned.contains(row['id'])) row,
              for (final row in routines)
                if (!planned.contains(row['id'])) row,
            ],
      planned: planned,
    );
    if (routine == null || !context.mounted) return;

    final days = await repo.getRoutineDays(routine['id'] as String);
    if (!context.mounted) return;
    if (days.isEmpty) {
      showAppSnack(context, loc.activeWorkoutNoRoutineDays);
      return;
    }
    final day = await _choose(
      context,
      days,
      routineName: routine['name'] as String,
    );
    if (day == null || !context.mounted) return;
    await onSelected(day['id'] as String);
    if (context.mounted) {
      showAppSnack(context, loc.activeWorkoutRoutineImported);
    }
  } catch (error, stack) {
    debugPrint('Routine import failed: $error\n$stack');
    if (context.mounted) showAppSnack(context, loc.commonSomethingWentWrong);
  }
}

Future<Set<String>> _plannedRoutineIds() async {
  try {
    final repo = DatabaseHelper.instance.periodizationRepo;
    final phase = await repo.getEffectivePhase(DateTime.now());
    if (phase == null) return const {};
    final target = await repo.getEffectiveTarget(phase.id);
    return target?.routineIds.toSet() ?? const {};
  } catch (error) {
    // Plan highlights are optional. Keep the complete list available.
    debugPrint('Could not load planned routines: $error');
    return const {};
  }
}

Future<Map<String, dynamic>?> _choose(
  BuildContext context,
  List<Map<String, dynamic>> rows, {
  String? routineName,
  Set<String> planned = const {},
}) => showModalBottomSheet<Map<String, dynamic>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pickingDay = routineName != null;
    Widget option(BuildContext context, int index) {
      final row = rows[index];
      final name = row['name'] as String?;
      final highlighted = planned.contains(row['id']);
      return ListTile(
        tileColor: highlighted ? colors.primaryContainer.withAlpha(100) : null,
        shape: highlighted
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: colors.primary.withAlpha(110)),
              )
            : null,
        leading: AppIconBadge(
          pickingDay
              ? Icons.today
              : highlighted
              ? Icons.star_rounded
              : Icons.repeat,
          color: pickingDay || highlighted ? colors.primary : colors.secondary,
          size: 36,
          iconSize: 20,
        ),
        title: Text(
          pickingDay && (name == null || name.trim().isEmpty)
              ? loc.routineDayDefaultName(index + 1)
              : name ?? '',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: highlighted
            ? Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppPill(
                  label: loc.activeWorkoutPlanRoutine,
                  color: colors.onPrimary,
                  background: colors.primary,
                ),
              )
            : null,
        trailing: Icon(pickingDay ? Icons.download : Icons.chevron_right),
        onTap: () => Navigator.pop(context, row),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pickingDay)
              TextButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: Text(loc.activeWorkoutBack),
              ),
            Text(
              routineName ?? loc.activeWorkoutSelectRoutine,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (pickingDay) ...[
              const SizedBox(height: 4),
              Text(
                loc.activeWorkoutSelectDay,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Flexible(
              child: SizedBox(
                height: 300,
                child: ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: option,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  },
);
