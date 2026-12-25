import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/services/backup_actions.dart';
import 'package:workout_notes/services/backup_exception.dart';
import 'package:workout_notes/services/export_service.dart';
import 'package:workout_notes/utils/app_locale.dart';
import 'package:workout_notes/utils/clock_format.dart';

/// A single cancellable dialog owns the read. Dismissing it at any point
/// returns null, including while a large file is still being decoded.
class BackupRestoreDialog extends StatefulWidget {
  const BackupRestoreDialog({
    super.key,
    required this.actions,
    required this.source,
  });

  final BackupActions actions;
  final BackupSource source;

  @override
  State<BackupRestoreDialog> createState() => _BackupRestoreDialogState();
}

class _BackupRestoreDialogState extends State<BackupRestoreDialog> {
  late final _backup = widget.actions.prepare(widget.source);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<PreparedBackup>(
      future: _backup,
      builder: (context, snapshot) {
        final backup = snapshot.data;
        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          title: Text(loc.settingsImportPreview),
          content: switch (snapshot) {
            AsyncSnapshot(:final error?) => Text(
              describeBackupError(loc, error),
            ),
            AsyncSnapshot(:final data?) => _Preview(data.preview),
            _ => const LinearProgressIndicator(),
          },
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                snapshot.hasError ? loc.commonClose : loc.commonCancel,
              ),
            ),
            if (backup != null)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                ),
                onPressed: () => Navigator.pop(context, backup),
                child: Text(loc.settingsImportReplace),
              ),
          ],
        );
      },
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.preview);

  final BackupPreview preview;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final locale = AppLocale.intlName(loc.localeName);
    final date = preview.exportedAt;
    final numbers = NumberFormat.decimalPattern(locale);
    final rows = [
      (Icons.fitness_center, loc.strengthHomeStatWorkouts, preview.workouts),
      (Icons.directions_run, loc.runStatsRunCount, preview.runs),
      (Icons.repeat, loc.routinesTitle, preview.routines),
      (Icons.calendar_month_outlined, loc.settingsImportPlans, preview.plans),
      (Icons.flag_outlined, loc.progressGoals, preview.goals),
      (Icons.restaurant_outlined, loc.nutritionHomeToolMeals, preview.meals),
      (Icons.bedtime_outlined, loc.settingsImportSleep, preview.sleepEntries),
      (Icons.straighten, loc.settingsImportMeasurements, preview.measurements),
      (Icons.photo_outlined, loc.settingsImportPhotos, preview.photos),
      (Icons.alarm, loc.alarmTitle, preview.alarms),
      (Icons.medication_outlined, loc.alarmTabMedications, preview.medications),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          date == null
              ? loc.settingsImportUnknownDate
              : loc.settingsImportExportedAt(
                  DateFormat.yMMMd(locale).format(date),
                  ClockFormat.format(context, date),
                ),
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(loc.settingsImportWarning, style: theme.textTheme.bodyMedium),
        const Divider(height: 24),
        for (final (icon, label, count) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(child: Text(label)),
                const SizedBox(width: 8),
                Text(numbers.format(count), style: theme.textTheme.titleSmall),
              ],
            ),
          ),
        const Divider(height: 24),
        Text(loc.settingsImportExcluded, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
