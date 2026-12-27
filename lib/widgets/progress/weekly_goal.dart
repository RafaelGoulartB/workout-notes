import 'package:flutter/material.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

class WeeklyGoalRing extends StatelessWidget {
  final double ratio;

  const WeeklyGoalRing({super.key, required this.ratio});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reached = ratio >= 1;

    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: CircularProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              strokeWidth: 7,
              strokeCap: StrokeCap.round,
              backgroundColor: colors.surfaceContainerHighest,
              color: reached ? colors.tertiary : colors.primary,
            ),
          ),
          if (reached)
            Icon(Icons.check_rounded, color: colors.tertiary, size: 28)
          else
            Text(
              '${(ratio * 100).round()}%',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: AppUi.tabular,
              ),
            ),
        ],
      ),
    );
  }
}

class WeeklyGoalLine extends StatelessWidget {
  final String progress;
  final String detail;
  final bool reached;
  final String editLabel;
  final VoidCallback? onEdit;

  const WeeklyGoalLine({
    super.key,
    required this.progress,
    required this.detail,
    required this.reached,
    required this.editLabel,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                progress,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppUi.tabular,
                ),
              ),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: reached ? colors.tertiary : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (onEdit != null)
          IconButton(
            tooltip: editLabel,
            visualDensity: VisualDensity.compact,
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
      ],
    );
  }
}

/// A null route result means cancel. Clearing a saved goal returns [clearResult].
Future<T?> showWeeklyGoalDialog<T extends Object>(
  BuildContext context, {
  required Key fieldKey,
  required String title,
  required String? initialValue,
  required InputDecoration decoration,
  required String invalidMessage,
  required String clearLabel,
  required T clearResult,
  required T? Function(String) tryParse,
  TextInputType keyboard = TextInputType.number,
}) {
  var value = initialValue ?? '';
  var invalid = false;
  return showDialog<T>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final material = MaterialLocalizations.of(context);
        void save(String text) {
          final result = tryParse(text.trim());
          if (result != null) {
            Navigator.pop(context, result);
          } else {
            setState(() => invalid = true);
          }
        }

        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            key: fieldKey,
            initialValue: initialValue,
            autofocus: true,
            keyboardType: keyboard,
            decoration: decoration.copyWith(
              errorText: invalid ? invalidMessage : null,
            ),
            onChanged: (text) => value = text,
            onFieldSubmitted: save,
          ),
          actions: [
            if (initialValue != null)
              TextButton(
                onPressed: () => Navigator.pop(context, clearResult),
                child: Text(clearLabel),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(material.cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => save(value),
              child: Text(material.saveButtonLabel),
            ),
          ],
        );
      },
    ),
  );
}
