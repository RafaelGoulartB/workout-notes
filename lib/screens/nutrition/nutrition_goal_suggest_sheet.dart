import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_controller.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/nutrition_goal_suggest.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Estimates daily expenditure and macros, then saves the profile and
/// adjusted goal together.
class NutritionGoalSuggestSheet extends StatefulWidget {
  final NutritionSettingsController controller;

  const NutritionGoalSuggestSheet({super.key, required this.controller});

  static Future<void> show(
    BuildContext context,
    NutritionSettingsController controller,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.9,
        child: NutritionGoalSuggestSheet(controller: controller),
      ),
    );
  }

  @override
  State<NutritionGoalSuggestSheet> createState() =>
      _NutritionGoalSuggestSheetState();
}

class _NutritionGoalSuggestSheetState extends State<NutritionGoalSuggestSheet> {
  static const _kSex = 'nutrition_profile_sex';
  static const _kAge = 'nutrition_profile_age';
  static const _kHeight = 'nutrition_profile_height_cm';
  static const _kWeight = 'nutrition_profile_weight_kg';
  static const _kActivity = 'nutrition_profile_activity';
  static const _kMacroProtein = 'nutrition_profile_macro_protein_g_kg';
  static const _kMacroFat = 'nutrition_profile_macro_fat_g_kg';
  // Pre-objective-removal sheet stored one ratio pair per objective; the
  // maintenance pair is the closest ancestor of the single ratio pair.
  static const _kLegacyMacroProtein =
      'nutrition_profile_macro_maintenance_protein_g_kg';
  static const _kLegacyMacroFat =
      'nutrition_profile_macro_maintenance_fat_g_kg';

  final _ageController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _MacroRatioControllers _macroControllers =
      _MacroRatioControllers.defaults();

  bool _isLoading = true;
  bool _isMale = true;
  ActivityLevel _activity = ActivityLevel.moderate;
  bool _loadFailed = false;
  bool _isSaving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _ageController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _macroControllers.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (_loadFailed) {
      setState(() {
        _loadFailed = false;
        _isLoading = true;
      });
    }
    final db = DatabaseHelper.instance;
    try {
      final (latestWeight, values) = await (
        db.bodyMeasurementRepo.getLatestWeightKg(),
        db.settingsRepo.getSettings(
          keys: const [
            _kSex,
            _kAge,
            _kHeight,
            _kWeight,
            _kActivity,
            _kMacroProtein,
            _kMacroFat,
            _kLegacyMacroProtein,
            _kLegacyMacroFat,
          ],
        ),
      ).wait;
      if (!mounted) return;
      _isMale = (values[_kSex] ?? 'male') == 'male';
      _ageController.text = values[_kAge] ?? '';
      _heightController.text = values[_kHeight] ?? '';
      _weightController.text =
          latestWeight?.toString() ?? values[_kWeight] ?? '';
      _activity = ActivityLevel.values.firstWhere(
        (a) => a.name == values[_kActivity],
        orElse: () => ActivityLevel.moderate,
      );
      final protein = values[_kMacroProtein] ?? values[_kLegacyMacroProtein];
      final fat = values[_kMacroFat] ?? values[_kLegacyMacroFat];
      if (protein != null && _parseNum(protein) != null) {
        _macroControllers.protein.text = protein;
      }
      if (fat != null && _parseNum(fat) != null) {
        _macroControllers.fat.text = fat;
      }
      setState(() => _isLoading = false);
    } catch (error, stack) {
      debugPrint(
        'Failed to load the nutrition profile: ${error.runtimeType}\n$stack',
      );
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadFailed = true;
      });
    }
  }

  NutritionMacroRatios? get _ratios {
    final protein = _parseNum(_macroControllers.protein.text);
    final fat = _parseNum(_macroControllers.fat.text);
    if (protein == null || fat == null) return null;
    return NutritionMacroRatios(proteinPerKg: protein, fatPerKg: fat);
  }

  NutritionGoalSuggestion? _suggest(NutritionMacroRatios? ratios) {
    final age = _parseNum(_ageController.text)?.toInt();
    final height = _parseNum(_heightController.text);
    final weight = _parseNum(_weightController.text);
    if (age == null || height == null || weight == null || ratios == null) {
      return null;
    }
    try {
      return suggestNutritionGoal(
        weightKg: weight,
        heightCm: height,
        ageYears: age,
        isMale: _isMale,
        activity: _activity,
        macroRatios: ratios,
      );
    } on ArgumentError {
      // A partially typed profile can still yield a non-positive estimate.
      return null;
    }
  }

  void _changed() => setState(() => _saveFailed = false);

  void _restoreCurrentMacroDefaults() {
    _macroControllers.restoreDefaults();
    _changed();
  }

  Future<void> _apply(
    NutritionGoalSuggestion suggestion,
    NutritionMacroRatios ratios,
  ) async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _saveFailed = false;
    });
    try {
      await widget.controller.applySuggestion(suggestion, {
        _kSex: _isMale ? 'male' : 'female',
        _kAge: _ageController.text.trim(),
        _kHeight: _heightController.text.trim(),
        _kWeight: _weightController.text.trim(),
        _kActivity: _activity.name,
        _kMacroProtein: ratios.proteinPerKg.toString(),
        _kMacroFat: ratios.fatPerKg.toString(),
      });
    } catch (error, stack) {
      debugPrint(
        'Failed to apply the nutrition goal: ${error.runtimeType}\n$stack',
      );
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _saveFailed = true;
      });
      return;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    showAppSnack(
      context,
      AppLocalizations.of(context)!.nutritionSettingsGoalApplied,
    );
    Navigator.of(context).pop();
  }

  static double? _parseNum(String raw) {
    final value = double.tryParse(raw.trim().replaceAll(',', '.'));
    return value != null && value.isFinite && value > 0 ? value : null;
  }

  static String _activityLabel(AppLocalizations loc, ActivityLevel level) {
    switch (level) {
      case ActivityLevel.sedentary:
        return loc.nutritionSuggestActivitySedentary;
      case ActivityLevel.light:
        return loc.nutritionSuggestActivityLight;
      case ActivityLevel.moderate:
        return loc.nutritionSuggestActivityModerate;
      case ActivityLevel.active:
        return loc.nutritionSuggestActivityActive;
      case ActivityLevel.veryActive:
        return loc.nutritionSuggestActivityVeryActive;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadFailed) return LoadErrorView(onRetry: _loadProfile);
    final ratios = _ratios;
    final suggestion = _suggest(ratios);
    final conflict = suggestion?.hasMacroEnergyConflict ?? false;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.nutritionSuggestTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      loc.nutritionSuggestSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: theme.colorScheme.outlineVariant),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              18,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionLabel(
                  icon: Icons.person_outline_rounded,
                  label: loc.nutritionSuggestProfileSection,
                ),
                const SizedBox(height: 8),
                _SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        loc.nutritionSuggestSex,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(
                            value: true,
                            label: Text(loc.nutritionSuggestSexMale),
                            icon: const Icon(Icons.male_rounded),
                          ),
                          ButtonSegment(
                            value: false,
                            label: Text(loc.nutritionSuggestSexFemale),
                            icon: const Icon(Icons.female_rounded),
                          ),
                        ],
                        selected: {_isMale},
                        showSelectedIcon: false,
                        onSelectionChanged: (selection) {
                          _isMale = selection.first;
                          _changed();
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _SheetNumberField(
                              controller: _ageController,
                              label: loc.nutritionSuggestAgeShort,
                              suffix: loc.nutritionSuggestYearsUnit,
                              onChanged: (_) => _changed(),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _SheetNumberField(
                              controller: _heightController,
                              label: loc.nutritionSuggestHeightShort,
                              suffix: 'cm',
                              onChanged: (_) => _changed(),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _SheetNumberField(
                              controller: _weightController,
                              label: loc.nutritionSuggestWeightShort,
                              suffix: 'kg',
                              onChanged: (_) => _changed(),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _SectionLabel(
                  icon: Icons.flag_outlined,
                  label: loc.nutritionSuggestPlanSection,
                ),
                const SizedBox(height: 8),
                _SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        loc.nutritionSuggestActivity,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 7),
                      DropdownButtonFormField<ActivityLevel>(
                        initialValue: _activity,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.directions_run_rounded),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          filled: true,
                          fillColor: theme.colorScheme.surfaceContainerHighest
                              .withAlpha(75),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        items: [
                          for (final level in ActivityLevel.values)
                            DropdownMenuItem(
                              value: level,
                              child: Text(_activityLabel(loc, level)),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          _activity = value;
                          _changed();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _MacroConfigurationCard(
                  controllers: _macroControllers,
                  onChanged: _changed,
                  onRestore: _restoreCurrentMacroDefaults,
                ),
                if (ratios == null || conflict) ...[
                  const SizedBox(height: 8),
                  AppBanner.warning(
                    ratios == null
                        ? loc.nutritionSuggestInvalidMacros
                        : loc.nutritionSuggestMacroEnergyError,
                  ),
                ],
                const SizedBox(height: 20),
                if (suggestion != null)
                  _SuggestionPreviewCard(suggestion: suggestion)
                else if (ratios != null)
                  AppBanner(loc.nutritionSuggestNoProfile),
              ],
            ),
          ),
        ),
        if (_saveFailed) AppBanner.warning(loc.commonSomethingWentWrong),
        Container(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            12 + MediaQuery.paddingOf(context).bottom,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.shadow.withAlpha(20),
                blurRadius: 12,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: FilledButton.icon(
            onPressed:
                suggestion == null || ratios == null || conflict || _isSaving
                ? null
                : () => _apply(suggestion, ratios),
            icon: const Icon(Icons.check_rounded),
            label: Text(loc.nutritionSuggestApply),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final IconData icon;
  final String label;

  const _SectionLabel({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 7),
        Text(
          label,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _SurfaceCard extends StatelessWidget {
  final Widget child;

  const _SurfaceCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: child,
    );
  }
}

class _MacroRatioControllers {
  final protein = TextEditingController();
  final fat = TextEditingController();

  _MacroRatioControllers.defaults() {
    restoreDefaults();
  }

  void restoreDefaults() {
    const defaults = NutritionMacroRatios.defaults;
    protein.text = AppNumberFormat.decimal(defaults.proteinPerKg, 1);
    fat.text = AppNumberFormat.decimal(defaults.fatPerKg, 1);
  }

  void dispose() {
    protein.dispose();
    fat.dispose();
  }
}

class _MacroConfigurationCard extends StatelessWidget {
  final _MacroRatioControllers controllers;
  final VoidCallback onChanged;
  final VoidCallback onRestore;

  const _MacroConfigurationCard({
    required this.controllers,
    required this.onChanged,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return _SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.tune_rounded,
                  size: 19,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.nutritionSuggestMacroSettings,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      loc.nutritionSuggestMacroSettingsSubtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: loc.nutritionSuggestRestoreDefaults,
                onPressed: onRestore,
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _MacroRatioField(
                  controller: controllers.protein,
                  label: loc.nutritionSuggestProteinPerKg,
                  icon: Icons.fitness_center_rounded,
                  onChanged: onChanged,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MacroRatioField(
                  controller: controllers.fat,
                  label: loc.nutritionSuggestFatPerKg,
                  icon: Icons.water_drop_outlined,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withAlpha(70),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 17,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    loc.nutritionSuggestCarbsRemainder,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MacroRatioField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final VoidCallback onChanged;

  const _MacroRatioField({
    required this.controller,
    required this.label,
    required this.icon,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
      onChanged: (_) => onChanged(),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18),
        suffixText: 'g/kg',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 14,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _SuggestionPreviewCard extends StatelessWidget {
  final NutritionGoalSuggestion suggestion;

  const _SuggestionPreviewCard({required this.suggestion});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primaryContainer.withAlpha(170),
            theme.colorScheme.surfaceContainerLow,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.colorScheme.primary.withAlpha(70)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_graph_rounded,
                size: 19,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                loc.nutritionSuggestGoalPreview,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            loc.nutritionConsumedKcal(AppNumberFormat.compact(suggestion.tdee)),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            loc.nutritionSuggestTdeeSubtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${loc.nutritionSuggestBmr}: ${AppNumberFormat.compact(suggestion.bmr)} kcal',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MacroStat(
                  label: loc.nutritionProgressProtein,
                  value: suggestion.proteinG,
                  color: theme.colorScheme.tertiary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MacroStat(
                  label: loc.nutritionProgressCarbs,
                  value: suggestion.carbsG,
                  color: theme.colorScheme.secondary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MacroStat(
                  label: loc.nutritionProgressFat,
                  value: suggestion.fatG,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MacroStat extends StatelessWidget {
  final String label;
  final double value;
  final Color color;

  const _MacroStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withAlpha(180),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${AppNumberFormat.compact(value)} g',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetNumberField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String suffix;
  final ValueChanged<String> onChanged;

  const _SheetNumberField({
    required this.controller,
    required this.label,
    required this.suffix,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        filled: true,
        fillColor: theme.colorScheme.surfaceContainerHighest.withAlpha(60),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
    );
  }
}
