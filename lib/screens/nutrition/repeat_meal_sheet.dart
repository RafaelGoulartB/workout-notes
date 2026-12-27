import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/meal_log_with_items.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/widgets/nutrition/nutrition_day_ui.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Preview the exact snapshots being appended, including when the last
/// entry was weeks ago. Keep the destination fixed while the sheet is open.
Future<bool> repeatMeal(
  BuildContext context, {
  required MealLogWithItems? source,
  required MealLogWithItems target,
  required String title,
}) async {
  final loc = AppLocalizations.of(context)!;
  if (source == null || source.items.isEmpty) {
    showAppSnack(context, loc.nutritionRepeatNoPrevious);
    return false;
  }
  final selected = source.items.map((item) => item.id).toSet();
  final format = DateFormat.yMMMd(Localizations.localeOf(context).toString());
  final dates = [
    source.log.date,
    target.log.date,
  ].map((date) => format.format(DateTime.parse(date))).join(' → ');
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final theme = Theme.of(context);
        final kcal = source.items
            .where((e) => selected.contains(e.id))
            .fold<double>(
              0,
              (total, item) => total + (item.values.calories ?? 0),
            );
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  loc.nutritionRepeatPrevious,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(title, style: theme.textTheme.titleMedium),
                Text(
                  dates,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (target.items.isNotEmpty) Text(loc.nutritionRepeatAppend),
                const Divider(height: 24),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final item in source.items)
                        CheckboxListTile(
                          key: ValueKey('repeat-item-${item.id}'),
                          contentPadding: EdgeInsets.zero,
                          value: selected.contains(item.id),
                          title: Text(item.foodNameSnapshot),
                          subtitle: Text(
                            [
                              nutritionQuantity(loc, item),
                              if (item.brandSnapshot?.trim().isNotEmpty == true)
                                item.brandSnapshot!,
                              if (item.values.calories != null)
                                '${nutritionNumber(item.values.calories!.roundToDouble())} kcal',
                            ].join(' · '),
                          ),
                          onChanged: (checked) => update(() {
                            if (checked == true) {
                              selected.add(item.id);
                            } else {
                              selected.remove(item.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('repeat-meal-confirm'),
                  icon: const Icon(Icons.add_rounded),
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(context, true),
                  label: Text(
                    '${loc.nutritionAddSelection} · ${nutritionNumber(kcal.roundToDouble())} kcal',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    final count = await DatabaseHelper.instance.nutritionRepo.copyItemsToMeal(
      date: target.log.date,
      mealType: target.log.mealType,
      name: source.log.name ?? title,
      items: source.items.where((item) => selected.contains(item.id)).toList(),
    );
    if (context.mounted) showAppSnack(context, loc.nutritionCopiedItems(count));
    return true;
  } catch (error, stack) {
    debugPrint('Could not repeat meal: $error\n$stack');
    if (context.mounted) showAppSnack(context, loc.commonSomethingWentWrong);
    return false;
  }
}
