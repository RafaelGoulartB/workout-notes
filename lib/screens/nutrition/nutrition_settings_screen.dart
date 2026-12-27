import 'package:flutter/material.dart';

import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/meal_type.dart';
import 'package:workout_notes/models/nutrition/nutrition_goal.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/nutrition_goal_suggest_sheet.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_controller.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/widgets/nutrition/settings/goal_preview_card.dart';
import 'package:workout_notes/widgets/nutrition/settings/meal_type_widgets.dart';
import 'package:workout_notes/widgets/nutrition/settings/nutrition_settings_sheets.dart';
import 'package:workout_notes/widgets/settings/settings.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Screen for managing the daily nutrition goal and the meal types
/// catalog (the sections rendered by the food diary).
///
/// The layout matches the rest of the app's settings surfaces: uppercase
/// section headers, rounded card groups and tap-to-edit value tiles that
/// open a focused bottom sheet. Saving is automatic per field so the
/// user never has to remember a final "Save" tap after editing the goal.
class NutritionSettingsScreen extends StatefulWidget {
  final NutritionRepository repository;

  const NutritionSettingsScreen({super.key, required this.repository});

  @override
  State<NutritionSettingsScreen> createState() =>
      _NutritionSettingsScreenState();
}

class _NutritionSettingsScreenState extends State<NutritionSettingsScreen> {
  late final NutritionSettingsController _controller;

  NutritionGoal? get _current => _controller.current;

  @override
  void initState() {
    super.initState();
    _controller = NutritionSettingsController(repository: widget.repository);
    _controller.load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> action, {String? success}) async {
    try {
      await action;
      if (mounted && success != null) showAppSnack(context, success);
    } catch (error, stack) {
      debugPrint(
        'Nutrition settings action failed: ${error.runtimeType}\n$stack',
      );
      if (mounted) {
        showAppSnack(
          context,
          AppLocalizations.of(context)!.commonSomethingWentWrong,
        );
      }
    }
  }

  Future<void> _editMacro(
    NutritionMacro macro,
    String title,
    double? value,
  ) async {
    final result = await _openNumberEditor(
      title: title,
      unit: 'g',
      initial: value,
    );
    if (result == null || !mounted) return;
    await _run(
      _controller.saveMacro(macro, result.$1),
      success: AppLocalizations.of(context)!.nutritionSettingsSaved,
    );
  }

  Future<void> _clearGoal() async {
    final loc = AppLocalizations.of(context)!;
    final confirm = await showConfirmDialog(
      context,
      title: loc.nutritionSettingsClear,
      message: loc.nutritionSettingsClear,
      confirmLabel: loc.commonDelete,
      cancelLabel: loc.nutritionCancel,
      destructive: true,
    );
    if (confirm != true || !mounted) return;
    await _run(_controller.clearGoal(), success: loc.nutritionSettingsCleared);
  }

  Future<void> _editTdee() async {
    final loc = AppLocalizations.of(context)!;
    final result = await _openNumberEditor(
      title: loc.nutritionSettingsEditTdeeTitle,
      unit: 'kcal',
      initial: _current?.tdee,
    );
    if (result == null || !mounted || (_current == null && result.$1 == null)) {
      return;
    }
    await _run(
      _controller.updateTdee(result.$1),
      success: loc.nutritionSettingsSaved,
    );
  }

  Future<void> _openAdjustmentPicker() async {
    final current = _current;
    if (current == null) return;
    final picked = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => AdjustmentPickerSheet(
        tdee: current.tdee,
        initialPercent: current.adjustmentPercent ?? 0,
      ),
    );
    if (picked == null || !mounted) return;
    await _run(
      _controller.updateAdjustment(picked),
      success: AppLocalizations.of(context)!.nutritionSettingsSaved,
    );
  }

  Future<void> _addMealType() async {
    final loc = AppLocalizations.of(context)!;
    final name = await _promptMealTypeName(title: loc.nutritionNewMealTitle);
    if (name == null || !mounted) return;
    await _run(_controller.addMealType(name), success: loc.nutritionMealAdded);
  }

  Future<void> _renameMealType(MealTypeDefinition type) async {
    final loc = AppLocalizations.of(context)!;
    final name = await _promptMealTypeName(
      title: loc.nutritionRenameMealTitle,
      initial: type.displayName(loc),
    );
    if (name == null || !mounted) return;
    await _run(_controller.renameMealType(type, name));
  }

  Future<void> _deleteMealType(MealTypeDefinition type) async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showConfirmDialog(
      context,
      title: loc.nutritionDeleteMeal,
      message: loc.nutritionMealTypeDeleteConfirm(type.displayName(loc)),
      confirmLabel: loc.commonDelete,
      cancelLabel: loc.nutritionCancel,
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    await _run(_controller.deleteMealType(type));
  }

  Future<void> _openMealActions(MealTypeDefinition type, int index) async {
    final loc = AppLocalizations.of(context)!;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => MealActionsSheet(
        type: type,
        canMoveUp: index > 0,
        canMoveDown: index < _controller.mealTypes.length - 1,
        onRename: () => _renameMealType(type),
        onDelete: () => _deleteMealType(type),
        onMoveUp: () => _run(_controller.moveMealType(type, -1)),
        onMoveDown: () => _run(_controller.moveMealType(type, 1)),
        titleOverride: loc.nutritionSettingsMealTypeActions,
      ),
    );
  }

  Future<String?> _promptMealTypeName({
    required String title,
    String? initial,
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => MealTypeNameDialog(title: title, initial: initial),
    );
  }

  /// Resolves to null when the sheet is dismissed without saving, otherwise
  /// to `(value,)` where a null value clears the target.
  Future<(double?,)?> _openNumberEditor({
    required String title,
    required String unit,
    required double? initial,
  }) {
    return showModalBottomSheet<(double?,)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) =>
          NumberEditorSheet(title: title, unit: unit, initial: initial),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: SettingsAppBar(title: loc.nutritionSettingsTitle),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          if (_controller.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_controller.loadFailed) {
            return LoadErrorView(onRetry: _controller.load);
          }
          final effective = _controller.effective;
          final mealTypes = _controller.mealTypes;
          return SettingsList(
            children: [
              GoalPreviewCard(
                label: effective.fromPlan
                    ? loc.nutritionSettingsBasePreviewLabel
                    : loc.nutritionSettingsPreviewLabel,
                goal: _current,
              ),
              if (effective.fromPlan)
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: PlanOverrideBanner(planInfo: effective),
                ),
              AppSectionHeader(
                loc.nutritionSettingsSectionDaily,
                padding: AppSectionHeader.compactPadding,
              ),
              SettingsCard(
                children: [
                  SettingsValueTile(
                    icon: Icons.local_fire_department_outlined,
                    title: loc.nutritionGoalTdee,
                    subtitle: loc.nutritionSettingsTdeeSubtitle,
                    value: _current?.tdee,
                    formatValue: (v) =>
                        loc.nutritionConsumedKcal(AppNumberFormat.compact(v)),
                    notSetText: loc.nutritionSettingsNotSet,
                    onTap: _editTdee,
                  ),
                  const SettingsCardDivider(),
                  SettingsValueTile(
                    icon: Icons.tune_rounded,
                    title: loc.nutritionGoalAdjustment,
                    subtitle: _adjustmentSubtitle(loc),
                    value: _current?.calories,
                    formatValue: (v) =>
                        loc.nutritionConsumedKcal(AppNumberFormat.compact(v)),
                    notSetText: loc.nutritionSettingsNotSet,
                    onTap: _openAdjustmentPicker,
                  ),
                  for (final item in [
                    (
                      macro: NutritionMacro.protein,
                      icon: Icons.fitness_center_outlined,
                      title: loc.nutritionProgressProtein,
                      subtitle: loc.nutritionSettingsProteinSubtitle,
                      editTitle: loc.nutritionSettingsEditProteinTitle,
                      value: _current?.proteinG,
                    ),
                    (
                      macro: NutritionMacro.carbs,
                      icon: Icons.grain_outlined,
                      title: loc.nutritionProgressCarbs,
                      subtitle: loc.nutritionSettingsCarbsSubtitle,
                      editTitle: loc.nutritionSettingsEditCarbsTitle,
                      value: _current?.carbsG,
                    ),
                    (
                      macro: NutritionMacro.fat,
                      icon: Icons.opacity_outlined,
                      title: loc.nutritionProgressFat,
                      subtitle: loc.nutritionSettingsFatSubtitle,
                      editTitle: loc.nutritionSettingsEditFatTitle,
                      value: _current?.fatG,
                    ),
                  ]) ...[
                    const SettingsCardDivider(),
                    SettingsValueTile(
                      icon: item.icon,
                      title: item.title,
                      subtitle: item.subtitle,
                      value: item.value,
                      formatValue: (v) => loc.nutritionSettingsGramsValue(
                        AppNumberFormat.compact(v),
                      ),
                      notSetText: loc.nutritionSettingsNotSet,
                      onTap: () =>
                          _editMacro(item.macro, item.editTitle, item.value),
                    ),
                  ],
                ],
              ),
              AppSectionHeader(
                loc.nutritionSettingsSectionTools,
                padding: AppSectionHeader.compactPadding,
              ),
              SettingsCard(
                children: [
                  SettingsLinkTile(
                    icon: Icons.calculate_outlined,
                    iconColor: theme.colorScheme.primary,
                    title: loc.nutritionSettingsSuggestSection,
                    subtitle: loc.nutritionSettingsSuggestBody,
                    onTap: () =>
                        NutritionGoalSuggestSheet.show(context, _controller),
                  ),
                ],
              ),
              AppSectionHeader(
                loc.nutritionSettingsSectionMeals,
                padding: AppSectionHeader.compactPadding,
              ),
              SettingsCard(
                children: [
                  if (mealTypes.isEmpty)
                    SettingsEmptyHint(
                      icon: Icons.restaurant_outlined,
                      text: loc.nutritionSettingsMealTypeEmpty,
                    )
                  else
                    for (var i = 0; i < mealTypes.length; i++) ...[
                      MealTypeRow(
                        type: mealTypes[i],
                        onTap: () => _openMealActions(mealTypes[i], i),
                      ),
                      if (i < mealTypes.length - 1) const SettingsCardDivider(),
                    ],
                  if (mealTypes.isNotEmpty) const SettingsCardDivider(),
                  SettingsLinkTile(
                    icon: Icons.add_circle_outline,
                    iconColor: theme.colorScheme.primary,
                    title: loc.nutritionAddMeal,
                    onTap: _addMealType,
                  ),
                ],
              ),
              if (_current != null) ...[
                AppSectionHeader(
                  loc.nutritionSettingsSectionDanger,
                  padding: AppSectionHeader.compactPadding,
                ),
                SettingsCard(
                  children: [
                    SettingsLinkTile(
                      icon: Icons.delete_outline,
                      iconColor: theme.colorScheme.error,
                      titleColor: theme.colorScheme.error,
                      title: loc.nutritionSettingsClear,
                      subtitle: loc.nutritionSettingsGoalRemoveSubtitle,
                      onTap: _clearGoal,
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  String _adjustmentSubtitle(AppLocalizations loc) {
    final current = _current;
    if (current == null) return loc.nutritionGoalAdjustmentNotSet;
    final kind = NutritionSettingsController.parseAdjustmentKind(
      current.adjustmentKind,
    );
    final percent = current.adjustmentPercent;
    final kindLabel = kind.label(loc);
    final percentLabel = percent == null
        ? ''
        : ' · ${NutritionSettingsController.formatPercent(percent)}';
    return '$kindLabel$percentLabel';
  }
}
