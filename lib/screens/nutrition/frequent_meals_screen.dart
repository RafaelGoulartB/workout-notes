import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/frequent_meal.dart';
import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/models/nutrition/meal_log_with_items.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/nutrition_conversion.dart';
import 'package:workout_notes/widgets/nutrition/nutrition_day_ui.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

Future<void> openFrequentMeals(
  BuildContext context, {
  required List<FrequentMeal> meals,
  required MealLogWithItems target,
  required String title,
  required Future<void> Function() reload,
}) async {
  final loc = AppLocalizations.of(context)!;
  final date = DateFormat.yMMMd(Localizations.localeOf(context).toString());
  final destination =
      '$title · ${date.format(DateTime.parse(target.log.date))}';
  final count = await Navigator.of(context).push<int>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(loc.nutritionFrequentMeals)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(destination, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(loc.nutritionFrequentHistory(FrequentMeal.historyDays)),
              for (final meal in meals)
                AppSectionCard(
                  margin: const EdgeInsets.only(top: 16),
                  onTap: () async {
                    final result = await Navigator.of(context).push<int>(
                      MaterialPageRoute(
                        builder: (_) => _ReviewMeal(
                          meal: meal,
                          target: target,
                          title: title,
                          destination: destination,
                          sourceDate: date.format(meal.lastDate),
                        ),
                      ),
                    );
                    if (result != null && context.mounted) {
                      Navigator.pop(context, result);
                    }
                  },
                  child: _Combination(
                    meal: meal,
                    last: date.format(meal.lastDate),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  if (!context.mounted || count == null) return;
  showAppSnack(context, loc.nutritionSavedMealLogged(count));
  await reload();
}

String _name(MealLogItem item) {
  final snapshot = item.snapshot;
  final portion = NutritionConversion.normalizeUnit(item.unit);
  return [
    item.foodNameSnapshot,
    if (snapshot.variantLabel?.trim().isNotEmpty == true)
      snapshot.variantLabel!,
    if (item.brandSnapshot?.trim().isNotEmpty == true) item.brandSnapshot!,
    if (portion == 'serving' || portion == 'unit') ...[
      if (snapshot.gramsEquivalent case final grams?)
        '${nutritionNumber(grams)} g'
      else if (snapshot.mlEquivalent case final ml?)
        '${nutritionNumber(ml)} ml',
    ],
  ].join(' · ');
}

class _Combination extends StatelessWidget {
  const _Combination({required this.meal, required this.last});
  final FrequentMeal meal;
  final String last;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppPill(
              label: loc.nutritionFrequentDays(meal.days),
              icon: Icons.repeat_rounded,
            ),
            Text(
              loc.nutritionFrequentLast(last),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final item in meal.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(_name(item), style: theme.textTheme.titleSmall),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    nutritionQuantity(loc, item),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 24),
        Row(
          children: [
            Expanded(child: _Totals(items: meal.items)),
            Icon(Icons.chevron_right_rounded, color: theme.colorScheme.primary),
          ],
        ),
      ],
    );
  }
}

class _ReviewMeal extends StatefulWidget {
  const _ReviewMeal({
    required this.meal,
    required this.target,
    required this.title,
    required this.destination,
    required this.sourceDate,
  });
  final FrequentMeal meal;
  final MealLogWithItems target;
  final String title;
  final String destination;
  final String sourceDate;

  @override
  State<_ReviewMeal> createState() => _ReviewMealState();
}

class _ReviewMealState extends State<_ReviewMeal> {
  late final _portions = <String, MealLogItem?>{
    for (final item in widget.meal.items) item.id: item,
  };
  final _excluded = <String>{};
  bool _saving = false;

  void _resize(MealLogItem item, String raw) {
    final input = raw.trim().replaceAll(',', '.');
    final quantity = RegExp(r'^\d*\.?\d*$').hasMatch(input)
        ? double.tryParse(input)
        : null;
    MealLogItem? portion;
    if (quantity != null && quantity.isFinite && quantity > 0) {
      try {
        portion = FrequentMeal.resize(item, quantity);
      } on NutritionConversionException {
        // A non-finite scaled nutrient invalidates the portion.
      }
    }
    setState(() => _portions[item.id] = portion);
  }

  Future<void> _save(List<MealLogItem> items) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final count = await DatabaseHelper.instance.nutritionRepo.copyItemsToMeal(
        date: widget.target.log.date,
        mealType: widget.target.log.mealType,
        name: widget.title,
        items: items,
      );
      if (mounted) Navigator.pop(context, count);
    } catch (error, stack) {
      debugPrint('Could not append frequent meal: $error\n$stack');
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(
        context,
        AppLocalizations.of(context)!.commonSomethingWentWrong,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final included = _portions.entries
        .where((e) => !_excluded.contains(e.key))
        .map((e) => e.value);
    final valid = included.isNotEmpty && !included.contains(null);
    final selected = included.whereType<MealLogItem>().toList();
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(loc.nutritionFrequentAdjust)),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.destination, style: theme.textTheme.titleLarge),
                const SizedBox(height: 6),
                Text(loc.nutritionFrequentSnapshot(widget.sourceDate)),
                if (widget.target.items.isNotEmpty)
                  Text(
                    loc.nutritionRepeatAppend,
                    style: theme.textTheme.titleSmall,
                  ),
                const SizedBox(height: 16),
                AppSectionCard(
                  padding: const EdgeInsets.fromLTRB(4, 6, 14, 6),
                  child: Column(
                    children: [
                      for (final item in widget.meal.items) ...[
                        if (item != widget.meal.items.first)
                          const Divider(height: 1, indent: 12),
                        _row(item, loc),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppHeroCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.nutritionFrequentSelection,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (valid)
                        _Totals(items: selected)
                      else
                        Text(
                          included.isEmpty
                              ? loc.nutritionSavedMealTotalsEmpty
                              : loc.nutritionInvalidQuantity,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('frequent-confirm'),
                  onPressed: valid && !_saving ? () => _save(selected) : null,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(loc.nutritionAddSelection),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(MealLogItem item, AppLocalizations loc) {
    final selected = !_excluded.contains(item.id);
    final portion = _portions[item.id];
    final unit = switch (item.unit) {
      'serving' => loc.nutritionUnitServing,
      'unit' => loc.nutritionUnitUnit,
      _ => item.unit,
    };
    void toggle() => setState(() {
      if (selected) {
        _excluded.add(item.id);
      } else {
        _excluded.remove(item.id);
      }
    });
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Checkbox(
            value: selected,
            onChanged: _saving ? null : (_) => toggle(),
          ),
          Expanded(
            child: InkWell(
              onTap: _saving ? null : toggle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _name(item),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (selected && portion?.values.calories != null)
                    Text(
                      '${nutritionNumber(portion!.values.calories!.roundToDouble())} kcal',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 98,
            child: TextFormField(
              key: ValueKey('frequent-quantity-${item.id}'),
              enabled: selected && !_saving,
              initialValue: AppNumberFormat.decimal(
                item.quantity,
                6,
                trimZeros: true,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textAlign: TextAlign.end,
              decoration: InputDecoration(
                isDense: true,
                labelText: unit,
                errorText: selected && portion == null
                    ? loc.nutritionInvalidQuantity
                    : null,
                errorMaxLines: 6,
              ),
              onChanged: (value) => _resize(item, value),
            ),
          ),
        ],
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.items});
  final List<MealLogItem> items;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    double? total(double? Function(MealLogItem) value) => items
        .map(value)
        .whereType<double>()
        .fold<double?>(null, (a, b) => (a ?? 0) + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${AppNumberFormat.decimalOrDash(total((i) => i.values.calories), 0)} kcal',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        NutritionMacroLine(
          proteinG: total((i) => i.values.proteinG),
          carbsG: total((i) => i.values.carbsG),
          fatG: total((i) => i.values.fatG),
        ),
        if (items.any((item) => item.values.hasMissingFields))
          Text(
            loc.nutritionSavedMealTotalsPartial,
            style: theme.textTheme.bodySmall,
          ),
        if (items.any((item) => item.snapshot.isEstimated))
          Text(loc.nutritionEstimated, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
