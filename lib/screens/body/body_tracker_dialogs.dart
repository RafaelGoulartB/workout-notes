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
  final controllers = <String, TextEditingController>{};
  final hasValue = <String, bool>{};
  for (final t in types) {
    if (t.id == 'bloodPressure') {
      controllers['${t.id}_systolic'] = TextEditingController();
      controllers['${t.id}_diastolic'] = TextEditingController();
      hasValue['${t.id}_systolic'] = false;
      hasValue['${t.id}_diastolic'] = false;
    } else if (t.isBilateral) {
      controllers['${t.id}_left'] = TextEditingController();
      controllers['${t.id}_right'] = TextEditingController();
      hasValue['${t.id}_left'] = false;
      hasValue['${t.id}_right'] = false;
    } else {
      controllers[t.id] = TextEditingController();
      hasValue[t.id] = false;
    }
  }
  var date = DateTime.now();
  String? timeOfDay;
  bool isFasted = false;
  final commentCtl = TextEditingController();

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
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final anyFilled = hasValue.values.any((v) => v);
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
                              if (picked != null) {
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
                      child: ListView(
                        controller: scrollController,
                        padding: EdgeInsets.zero,
                        children: _buildQuickMeasureFields(
                          ctx,
                          theme,
                          controllers,
                          hasValue,
                          setSheetState,
                          types,
                          latestByType,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: commentCtl,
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
                        onPressed: anyFilled
                            ? () async {
                                final batch = <Map<String, dynamic>>[];
                                for (final t in types) {
                                  if (t.id == 'bloodPressure') {
                                    final systolic = double.tryParse(
                                      controllers['${t.id}_systolic']!.text
                                          .replaceAll(',', '.'),
                                    );
                                    final diastolic = double.tryParse(
                                      controllers['${t.id}_diastolic']!.text
                                          .replaceAll(',', '.'),
                                    );
                                    if (systolic == null ||
                                        systolic <= 0 ||
                                        diastolic == null ||
                                        diastolic <= 0) {
                                      continue;
                                    }
                                    batch.add({
                                      'type': t.id,
                                      'value': systolic,
                                      'secondary_value': diastolic,
                                      'unit': t.unit,
                                      'date': dateKey(date),
                                      'comment': commentCtl.text.isNotEmpty
                                          ? commentCtl.text
                                          : null,
                                      'time_of_day': timeOfDay,
                                      'is_fasted': isFasted,
                                    });
                                  } else if (t.isBilateral) {
                                    for (final side in ['left', 'right']) {
                                      final key = '${t.id}_$side';
                                      final txt = controllers[key]!.text;
                                      if (txt.isEmpty) continue;
                                      final val = double.tryParse(
                                        txt.replaceAll(',', '.'),
                                      );
                                      if (val == null || val <= 0) continue;
                                      batch.add({
                                        'type': t.id,
                                        'value': val,
                                        'unit': t.unit,
                                        'date': dateKey(date),
                                        'comment': commentCtl.text.isNotEmpty
                                            ? commentCtl.text
                                            : null,
                                        'time_of_day': timeOfDay,
                                        'is_fasted': isFasted,
                                        'side': side,
                                      });
                                    }
                                  } else {
                                    final txt = controllers[t.id]!.text;
                                    if (txt.isEmpty) continue;
                                    final val = double.tryParse(
                                      txt.replaceAll(',', '.'),
                                    );
                                    if (val == null || val <= 0) continue;
                                    batch.add({
                                      'type': t.id,
                                      'value': val,
                                      'unit': t.unit,
                                      'date': dateKey(date),
                                      'comment': commentCtl.text.isNotEmpty
                                          ? commentCtl.text
                                          : null,
                                      'time_of_day': timeOfDay,
                                      'is_fasted': isFasted,
                                    });
                                  }
                                }
                                if (batch.isNotEmpty) {
                                  await repo.addBodyMeasurementsBatch(batch);
                                  if (ctx.mounted) {
                                    Navigator.pop(ctx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          loc.bodyTrackerSavedBatch(
                                            batch.length,
                                          ),
                                        ),
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  onSaved();
                                } else if (ctx.mounted) {
                                  // Something was typed but nothing is a
                                  // complete, positive value (for example
                                  // only the systolic pressure).
                                  showAppSnack(
                                    ctx,
                                    loc.bodyTrackerInvalidValue,
                                  );
                                }
                              }
                            : null,
                        icon: const Icon(Icons.save),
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

/// Builds the list of quick-measure fields for all measurement types.
List<Widget> _buildQuickMeasureFields(
  BuildContext context,
  ThemeData theme,
  Map<String, TextEditingController> controllers,
  Map<String, bool> hasValue,
  void Function(VoidCallback) setSheetState,
  List<MeasureType> types,
  Map<String, Map<String, dynamic>?> latestByType,
) {
  final loc = AppLocalizations.of(context)!;
  final items = <Widget>[];
  for (final t in types) {
    if (t.id == 'bloodPressure') {
      for (final part in ['systolic', 'diastolic']) {
        final key = '${t.id}_$part';
        final ctl = controllers[key]!;
        items.add(
          _buildQuickMeasureField(
            theme: theme,
            loc: loc,
            type: t,
            label: part == 'systolic'
                ? loc.bodyTrackerSystolic
                : loc.bodyTrackerDiastolic,
            controller: ctl,
            isFilled: hasValue[key] == true,
            latest: latestByType[t.id],
            onChanged: (v) => setSheetState(() => hasValue[key] = v),
          ),
        );
      }
    } else if (t.isBilateral) {
      for (final side in ['left', 'right']) {
        final key = '${t.id}_$side';
        final ctl = controllers[key]!;
        items.add(
          _buildQuickMeasureField(
            theme: theme,
            loc: loc,
            type: t,
            label:
                '${_typeLabel(t.id, context)} ${side == 'left' ? loc.bodyTrackerLeftAbbr : loc.bodyTrackerRightAbbr}.',
            controller: ctl,
            isFilled: hasValue[key] == true,
            latest: latestByType[t.id],
            onChanged: (v) => setSheetState(() => hasValue[key] = v),
          ),
        );
      }
    } else {
      final ctl = controllers[t.id]!;
      items.add(
        _buildQuickMeasureField(
          theme: theme,
          loc: loc,
          type: t,
          label: _typeLabel(t.id, context),
          controller: ctl,
          isFilled: hasValue[t.id] == true,
          latest: latestByType[t.id],
          onChanged: (v) => setSheetState(() => hasValue[t.id] = v),
        ),
      );
    }
  }
  return items;
}

/// Builds a single quick-measure field row.
Widget _buildQuickMeasureField({
  required ThemeData theme,
  required AppLocalizations loc,
  required MeasureType type,
  required String label,
  required TextEditingController controller,
  required bool isFilled,
  required Map<String, dynamic>? latest,
  required ValueChanged<bool> onChanged,
}) {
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
            controller: controller,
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
            onChanged: (v) => onChanged(v.isNotEmpty),
          ),
        ),
      ),
    ),
  );
}

/// Convenience wrapper for accessing typeName with a local context.
String _typeLabel(String typeId, BuildContext context) {
  return typeName(typeId, context);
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
