import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/repositories/body_measurement_repository.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/body_tracker_utils.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/body_tracker/body_tracker_badges.dart';
import 'package:workout_notes/widgets/body_tracker/body_tracker_selectors.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

// ═══════════════════════════════════════════════════════════════════════
// SINGLE MEASUREMENT SHEET
// ═══════════════════════════════════════════════════════════════════════

double? _parseValue(String? input) {
  final value = double.tryParse(input?.trim().replaceAll(',', '.') ?? '');
  return value != null && value.isFinite && value > 0 ? value : null;
}

/// Shows a single measurement form, prefilled when editing a history row.
Future<void> showAddMeasurementSheet(
  BuildContext context, {
  required BodyMeasurementRepository repo,
  required MeasureType currentType,
  required String typeId,
  required VoidCallback onSaved,
  String? initialSide,
  Map<String, dynamic>? measurement,
}) async {
  final editing = measurement != null;
  final isBloodPressure = typeId == 'bloodPressure';
  final unit = measurement?['unit'] as String? ?? currentType.unit;
  var date = editing
      ? DateTime.parse(measurement['date'] as String)
      : DateTime.now();
  var timeOfDay = measurement?['time_of_day'] as String?;
  var isFasted = measurement?['is_fasted'] == 1;
  var side = measurement?['side'] as String?;
  if (!editing && currentType.isBilateral) {
    side = initialSide == 'right' ? 'right' : 'left';
  }
  late double value;
  var secondaryValue = (measurement?['secondary_value'] as num?)?.toDouble();
  var comment = measurement?['comment'] as String?;
  var saving = false;
  var failed = false;
  final formKey = GlobalKey<FormState>();

  final saved = await showModalBottomSheet<bool>(
    enableDrag: !editing,
    useSafeArea: true,
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final loc = AppLocalizations.of(ctx)!;
      final separator = NumberFormat.decimalPattern(
        loc.localeName,
      ).symbols.DECIMAL_SEP;

      Widget numberField(
        String column,
        String? label,
        void Function(double) onSaved,
      ) {
        // Keep the shortest round-trippable representation. Display precision
        // on history cards is too low for a note-only edit.
        final initial = measurement?[column]
            ?.toString()
            .replaceFirst(RegExp(r'\.0$'), '')
            .replaceFirst('.', separator);
        return TextFormField(
          initialValue: initial,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: !editing && column == 'value',
          textInputAction: TextInputAction.next,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
            letterSpacing: -1,
          ),
          textAlign: TextAlign.center,
          decoration: InputDecoration(
            labelText: label,
            hintText: isBloodPressure ? '0' : '0${separator}0',
            suffixText: ' $unit',
            suffixStyle: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            filled: true,
            fillColor: theme.colorScheme.surfaceContainerHighest.withAlpha(80),
            contentPadding: const EdgeInsets.symmetric(
              vertical: 20,
              horizontal: 16,
            ),
          ),
          validator: (input) =>
              _parseValue(input) == null ? loc.bodyTrackerInvalidValue : null,
          onSaved: (input) => onSaved(_parseValue(input)!),
        );
      }

      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> save() async {
            if (saving) return;
            final form = formKey.currentState!;
            final invalid = form.validateGranularly();
            if (invalid.isNotEmpty) {
              await Scrollable.ensureVisible(
                invalid.first.context,
                alignment: 0.2,
              );
              return;
            }
            form.save();
            setSheetState(() {
              saving = true;
              failed = false;
            });
            try {
              if (editing) {
                await repo.updateBodyMeasurement(
                  measurement['id'] as String,
                  value: value,
                  secondaryValue: secondaryValue,
                  date: date,
                  comment: comment,
                  timeOfDay: timeOfDay,
                  isFasted: isFasted,
                  side: side,
                );
              } else {
                await repo.addBodyMeasurement(
                  typeId,
                  value,
                  unit,
                  secondaryValue: secondaryValue,
                  date: date,
                  comment: comment,
                  timeOfDay: timeOfDay,
                  isFasted: isFasted,
                  side: side,
                );
              }
            } catch (error) {
              debugPrint('Saving body measurement failed: $error');
              if (ctx.mounted) {
                setSheetState(() {
                  saving = false;
                  failed = true;
                });
              }
              return;
            }
            if (ctx.mounted && ModalRoute.of(ctx)!.isCurrent) {
              Navigator.pop(ctx, true);
            }
          }

          final timeSelector = TimeOfDaySelector(
            value: timeOfDay,
            onChanged: (v) => setSheetState(() => timeOfDay = v),
          );
          final fasting = FilterChip(
            avatar: isFasted
                ? null
                : const Icon(Icons.nightlight_round, size: 16),
            label: Text(loc.bodyTrackerFasting),
            selected: isFasted,
            onSelected: (v) => setSheetState(() => isFasted = v),
          );

          final content = Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              20,
              24,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Form(
              key: formKey,
              canPop: !saving,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!editing) ...[
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.onSurfaceVariant.withAlpha(
                              60,
                            ),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: currentType.color.withAlpha(20),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            currentType.icon,
                            size: 24,
                            color: currentType.color,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            editing
                                ? loc.bodyTrackerEditTitle(
                                    typeName(typeId, ctx),
                                  )
                                : loc.bodyTrackerAddTitle(
                                    typeName(typeId, ctx),
                                  ),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    numberField(
                      'value',
                      isBloodPressure ? loc.bodyTrackerSystolic : null,
                      (v) => value = v,
                    ),
                    if (isBloodPressure) ...[
                      const SizedBox(height: 12),
                      numberField(
                        'secondary_value',
                        loc.bodyTrackerDiastolic,
                        (v) => secondaryValue = v,
                      ),
                    ],
                    const SizedBox(height: 16),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: date,
                          firstDate: date.year < 2020 ? date : DateTime(2020),
                          lastDate: date.isAfter(DateTime.now())
                              ? date
                              : DateTime.now(),
                        );
                        if (picked != null && ctx.mounted) {
                          setSheetState(() => date = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant.withAlpha(
                              100,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.calendar_today,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                DateFormat.yMMMd(loc.localeName).format(date),
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Icon(
                              Icons.expand_more,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth <
                            MediaQuery.textScalerOf(context).scale(290)) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              timeSelector,
                              const SizedBox(height: 8),
                              fasting,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: timeSelector),
                            const SizedBox(width: 12),
                            fasting,
                          ],
                        );
                      },
                    ),
                    if (currentType.isBilateral) ...[
                      const SizedBox(height: 12),
                      SideSelector(
                        value: side,
                        onChanged: (v) => setSheetState(() => side = v),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: comment,
                      onSaved: (text) => comment = text == '' ? null : text,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: loc.bodyTrackerComment,
                        prefixIcon: Icon(
                          Icons.notes,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (failed) ...[
                      Text(
                        loc.commonSomethingWentWrong,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                      const SizedBox(height: 12),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: saving ? null : save,
                        icon: saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check),
                        label: Text(loc.bodyTrackerSave),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 52),
                        ),
                      ),
                    ),
                    if (editing)
                      Center(
                        child: TextButton(
                          onPressed: saving ? null : () => Navigator.pop(ctx),
                          child: Text(loc.commonCancel),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
          return SafeArea(
            top: false,
            child: IgnorePointer(ignoring: saving, child: content),
          );
        },
      );
    },
  );
  if (saved == true && context.mounted) {
    showAppSnack(context, AppLocalizations.of(context)!.bodyTrackerSaved);
    onSaved();
  }
}

// ═══════════════════════════════════════════════════════════════════════
// QUICK MEASURE SHEET (all types at once)
// ═══════════════════════════════════════════════════════════════════════

/// Shows a bottom sheet for quickly entering measurements for all types.
Future<void> showQuickMeasureSheet(
  BuildContext context, {
  required BodyMeasurementRepository repo,
  required List<MeasureType> types,
  required Map<String, Map<String, dynamic>?> latestByType,
  required VoidCallback onSaved,
}) async {
  final values = <String, String>{};
  var date = DateTime.now();
  String? timeOfDay;
  var isFasted = false;
  var comment = '';
  var saving = false;

  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final loc = AppLocalizations.of(ctx)!;
      final fields = [
        for (final type in types)
          for (final (key, label) in _quickFields(ctx, type))
            (type, key, label),
      ];
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          void changeValue(String key, String text) {
            final wasFilled = values.containsKey(key);
            if (text.isEmpty) {
              values.remove(key);
            } else {
              values[key] = text;
            }
            // Only the filled state affects the row style and save button.
            if (wasFilled != text.isNotEmpty) setSheetState(() {});
          }

          Future<void> save() async {
            if (saving) return;
            final batch = _quickMeasurements(
              types,
              values,
              date: dateKey(date),
              comment: comment.isEmpty ? null : comment,
              timeOfDay: timeOfDay,
              isFasted: isFasted,
            );
            if (batch.isEmpty) {
              showAppSnack(ctx, loc.bodyTrackerInvalidValue);
              return;
            }
            setSheetState(() => saving = true);
            try {
              await repo.addBodyMeasurementsBatch(batch);
            } catch (error) {
              debugPrint('Saving body measurements failed: $error');
              if (ctx.mounted) {
                setSheetState(() => saving = false);
                showAppSnack(ctx, loc.commonSomethingWentWrong);
              }
              return;
            }
            if (ctx.mounted) Navigator.pop(ctx);
            if (context.mounted) {
              showAppSnack(context, loc.bodyTrackerSavedBatch(batch.length));
              onSaved();
            }
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.85,
            minChildSize: 0.5,
            maxChildSize: 0.95,
            expand: false,
            builder: (ctx, scrollController) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurfaceVariant.withAlpha(
                            60,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.bolt,
                            size: 22,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                loc.bodyTrackerQuickMeasure,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                loc.bodyTrackerQuickMeasureSubtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: date,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now(),
                              );
                              if (picked != null && ctx.mounted) {
                                setSheetState(() => date = picked);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant
                                      .withAlpha(100),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.calendar_today,
                                    size: 16,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      DateFormat.yMMMd(
                                        Intl.defaultLocale,
                                      ).format(date),
                                      style: theme.textTheme.bodySmall,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          avatar: Icon(
                            Icons.nightlight_round,
                            size: 14,
                            color: isFasted
                                ? Colors.deepPurple
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          label: Text(
                            loc.bodyTrackerFasted,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: isFasted,
                          onSelected: (v) => setSheetState(() => isFasted = v),
                          selectedColor: Colors.deepPurple.withAlpha(30),
                          checkmarkColor: Colors.deepPurple,
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    QuickTimeOfDaySelector(
                      value: timeOfDay,
                      onChanged: (v) => setSheetState(() => timeOfDay = v),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        padding: EdgeInsets.zero,
                        itemCount: fields.length,
                        itemBuilder: (context, index) {
                          final (type, key, label) = fields[index];
                          return _buildQuickMeasureField(
                            theme: theme,
                            loc: loc,
                            type: type,
                            label: label,
                            value: values[key],
                            latest: latestByType[type.id],
                            onChanged: (text) => changeValue(key, text),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      onChanged: (text) => comment = text,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: loc.bodyTrackerQuickCommentHint,
                        prefixIcon: Icon(
                          Icons.notes,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 12,
                        ),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: values.isEmpty || saving ? null : save,
                        icon: saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.save),
                        label: Text(
                          loc.bodyTrackerSaveAll,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    },
  );
}

Iterable<(String, String)> _quickFields(
  BuildContext context,
  MeasureType type,
) sync* {
  final loc = AppLocalizations.of(context)!;
  final id = type.id;
  final name = typeName(id, context);
  if (id == 'bloodPressure') {
    yield ('${id}_systolic', loc.bodyTrackerSystolic);
    yield ('${id}_diastolic', loc.bodyTrackerDiastolic);
  } else if (type.isBilateral) {
    yield ('${id}_left', '$name ${loc.bodyTrackerLeftAbbr}.');
    yield ('${id}_right', '$name ${loc.bodyTrackerRightAbbr}.');
  } else {
    yield (id, name);
  }
}

List<Map<String, dynamic>> _quickMeasurements(
  List<MeasureType> types,
  Map<String, String> values, {
  required String date,
  required String? comment,
  required String? timeOfDay,
  required bool isFasted,
}) {
  final batch = <Map<String, dynamic>>[];
  for (final type in types) {
    final id = type.id;
    void add(String key, {String? side, double? secondary}) {
      final value = _parseValue(values[key]);
      if (value == null) return;
      batch.add({
        'type': id,
        'unit': type.unit,
        'value': value,
        'secondary_value': ?secondary,
        'side': ?side,
        'date': date,
        'comment': comment,
        'time_of_day': timeOfDay,
        'is_fasted': isFasted,
      });
    }

    if (id == 'bloodPressure') {
      final diastolic = _parseValue(values['${id}_diastolic']);
      if (diastolic != null) add('${id}_systolic', secondary: diastolic);
    } else if (type.isBilateral) {
      for (final side in const ['left', 'right']) {
        add('${id}_$side', side: side);
      }
    } else {
      add(id);
    }
  }
  return batch;
}

/// Builds a single quick-measure field row.
Widget _buildQuickMeasureField({
  required ThemeData theme,
  required AppLocalizations loc,
  required MeasureType type,
  required String label,
  required String? value,
  required Map<String, dynamic>? latest,
  required ValueChanged<String> onChanged,
}) {
  final isFilled = value != null;
  final latestVal = latest != null
      ? formatMeasurementValue(latest, type)
      : null;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isFilled
              ? type.color.withAlpha(80)
              : theme.colorScheme.outlineVariant.withAlpha(40),
        ),
        color: isFilled ? type.color.withAlpha(10) : null,
      ),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: type.color.withAlpha(22),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(type.icon, size: 18, color: type.color),
        ),
        title: Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: isFilled ? type.color : null,
          ),
        ),
        subtitle: latestVal != null
            ? Text(
                '${loc.bodyTrackerLastLabel}$latestVal',
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(180),
                ),
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        trailing: SizedBox(
          width: 80,
          child: TextFormField(
            initialValue: value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.end,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: isFilled ? type.color : theme.colorScheme.onSurface,
            ),
            decoration: InputDecoration(
              hintText: '0',
              hintStyle: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withAlpha(80),
              ),
              suffixText: isFilled ? ' ${type.unit}' : null,
              suffixStyle: TextStyle(color: type.color, fontSize: 11),
              border: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: onChanged,
          ),
        ),
      ),
    ),
  );
}

// ═══════════════════════════════════════════════════════════════════════
// MEASUREMENT DETAIL SHEET
// ═══════════════════════════════════════════════════════════════════════

/// Shows a bottom sheet with full details for a single measurement.
Future<void> showMeasurementDetailSheet(
  BuildContext context, {
  required Map<String, dynamic> measurement,
  required MeasureType type,
  required String typeId,
  required double? delta,
  required BodyMeasurementRepository repo,
  required VoidCallback onChanged,
}) async {
  final theme = Theme.of(context);
  final loc = AppLocalizations.of(context)!;

  final date = measurement['date'] as String? ?? '';
  final unit = measurement['unit'] as String? ?? type.unit;
  final comment = measurement['comment'] as String?;
  final timeOfDay = measurement['time_of_day'] as String?;
  final isFasted = (measurement['is_fasted'] as int?) == 1;
  final side = measurement['side'] as String?;

  final edit = await showModalBottomSheet<bool>(
    isScrollControlled: true,
    useSafeArea: true,
    context: context,
    backgroundColor: theme.colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final details = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withAlpha(60),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: type.color.withAlpha(22),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(type.icon, size: 28, color: type.color),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        typeName(typeId, context),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        formatDate(date),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    type.id == 'bloodPressure'
                        ? formatMeasurementValue(measurement, type)
                        : AppNumberFormat.decimal(
                            (measurement['value'] as num).toDouble(),
                            1,
                          ),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      letterSpacing: -1,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                if (type.id != 'bloodPressure') ...[
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      unit,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (delta != null && delta != 0) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    delta > 0 ? Icons.trending_up : Icons.trending_down,
                    size: 16,
                    // Direction only: whether up is good depends on the metric
                    // (body fat vs. muscle), so no green/red judgement.
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${delta > 0 ? '+' : ''}${AppNumberFormat.decimal(delta, 1)} $unit',
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (side != null || timeOfDay != null || isFasted)
              Wrap(
                spacing: 8,
                children: [
                  if (side != null && type.isBilateral)
                    SideChip(side: side, theme: theme),
                  if (timeOfDay != null && timeOfDay.isNotEmpty)
                    TimeOfDayChip(tod: timeOfDay, theme: theme),
                  if (isFasted) FastedChip(theme: theme),
                ],
              ),
            if (comment != null && comment.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: theme.colorScheme.surfaceContainerHighest.withAlpha(
                    100,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.notes,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(comment)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final confirm = await showConfirmDialog(
                        context,
                        title: loc.bodyTrackerDeleteConfirm,
                        confirmLabel: loc.commonDelete,
                        destructive: true,
                      );
                      if (confirm == true) {
                        await repo.deleteBodyMeasurement(
                          measurement['id'] as String,
                        );
                        if (context.mounted) onChanged();
                      }
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(loc.commonDelete),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(loc.commonEdit),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      return SafeArea(top: false, child: details);
    },
  );
  if (edit == true && context.mounted) {
    await showAddMeasurementSheet(
      context,
      repo: repo,
      currentType: type,
      typeId: typeId,
      measurement: measurement,
      onSaved: onChanged,
    );
  }
}
