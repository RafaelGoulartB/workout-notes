import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/nutrition_goal.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_controller.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/nutrition_goal_suggest.dart';

/// Bottom sheet used to edit one numeric goal value (calories, protein,
/// carbs or fat). Pops `(value,)` on save — an empty field saves `(null,)`,
/// meaning "clear this target" — and nothing when dismissed.
class NumberEditorSheet extends StatefulWidget {
  final String title;
  final String unit;
  final double? initial;

  const NumberEditorSheet({
    super.key,
    required this.title,
    required this.unit,
    required this.initial,
  });

  @override
  State<NumberEditorSheet> createState() => _NumberEditorSheetState();
}

class _NumberEditorSheetState extends State<NumberEditorSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initial != null
          ? AppNumberFormat.exact(widget.initial!)
          : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final loc = AppLocalizations.of(context)!;
    final text = _controller.text.trim();
    if (text.isEmpty) {
      Navigator.of(context).pop<(double?,)>((null,));
      return;
    }
    final cleaned = text.replaceAll(',', '.');
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.nutritionInvalidNumber)));
      return;
    }
    Navigator.of(context).pop<(double?,)>((parsed,));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final mediaQuery = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mediaQuery.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_outlined,
                      color: theme.colorScheme.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextField(
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  hintText: loc.nutritionSettingsEditHint,
                  suffixText: widget.unit,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(loc.nutritionSave),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet that defines the deficit/surplus adjustment applied to
/// the user's TDEE — this adjustment IS the daily calorie goal. The
/// preset buttons set the default percent for each kind and the field
/// accepts any signed value for fine-tuning (e.g. −15%).
class AdjustmentPickerSheet extends StatefulWidget {
  final double? tdee;
  final double initialPercent;

  const AdjustmentPickerSheet({
    super.key,
    required this.tdee,
    required this.initialPercent,
  });

  @override
  State<AdjustmentPickerSheet> createState() => _AdjustmentPickerSheetState();
}

class _AdjustmentPickerSheetState extends State<AdjustmentPickerSheet> {
  late final TextEditingController _percentController;

  @override
  void initState() {
    super.initState();
    _percentController = TextEditingController(
      text: AppNumberFormat.exact(widget.initialPercent),
    );
  }

  @override
  void dispose() {
    _percentController.dispose();
    super.dispose();
  }

  void _applyPreset(NutritionObjective kind) {
    setState(() {
      _percentController.text = AppNumberFormat.exact(kind.defaultPercent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final raw = _percentController.text.trim().replaceAll(',', '.');
    final percent = double.tryParse(raw);
    final valid = percent != null && NutritionGoal.isValidAdjustment(percent);
    final previewGoal = valid
        ? NutritionGoal.adjustedCalories(widget.tdee, percent)
        : null;
    final derivedKind = valid ? NutritionObjective.fromPercent(percent) : null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      color: theme.colorScheme.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        loc.nutritionSettingsAdjustmentTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  for (final option in NutritionObjective.values) ...[
                    Expanded(
                      child: AdjustmentOptionButton(
                        kind: option,
                        selected: derivedKind == option,
                        onTap: () => _applyPreset(option),
                      ),
                    ),
                    if (option != NutritionObjective.values.last)
                      const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _percentController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d\-.,]')),
                ],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: loc.nutritionSettingsAdjustmentPercent,
                  suffixText: '%',
                  errorText: valid || raw.isEmpty
                      ? null
                      : loc.nutritionInvalidNumber,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  filled: true,
                ),
              ),
              if (previewGoal != null && percent != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withAlpha(120),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.flag_outlined,
                        size: 16,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          loc.nutritionGoalDerivedFromTdee(
                            AppNumberFormat.compact(previewGoal),
                            AppNumberFormat.compact(widget.tdee!),
                            NutritionSettingsController.formatPercent(percent),
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: valid
                    ? () => Navigator.of(context).pop(percent)
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(loc.nutritionSave),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AdjustmentOptionButton extends StatelessWidget {
  final NutritionObjective kind;
  final bool selected;
  final VoidCallback onTap;

  const AdjustmentOptionButton({
    super.key,
    required this.kind,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final fg = selected
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurfaceVariant;
    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surfaceContainerHighest.withAlpha(70),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Column(
            children: [
              Text(
                kind.label(loc),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                NutritionSettingsController.formatPercent(kind.defaultPercent),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fg.withAlpha(190),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
