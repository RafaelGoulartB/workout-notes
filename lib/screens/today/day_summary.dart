import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/screens/today/agenda_week_strip.dart';
import 'package:workout_notes/services/agenda_service.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/sleep/sleep_ui.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

class DaySummary extends StatelessWidget {
  final AgendaDay day;
  final VoidCallback? onSleep;
  final VoidCallback onMeals;
  const DaySummary({
    super.key,
    required this.day,
    required this.onSleep,
    required this.onMeals,
  });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final minutes = day.sleep?.effectiveSleepMinutes;
    final kcal = day.total((m) => m.calories);
    final protein = day.total((m) => m.protein);
    final sleep = AgendaMark.sleep.color(context);
    final food = AgendaMark.food.color(context);
    final theme = Theme.of(context);
    final empty = day.meals.isEmpty;
    final today = isSameDay(day.date, DateTime.now());
    return AppSectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          if (onSleep != null) ...[
            InkWell(
              onTap: onSleep,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _Metric(
                  icon: Icons.nightlight_round,
                  color: sleep,
                  title: l.tabSleep,
                  value: minutes == null
                      ? (today ? l.sleepMonitorCta : l.agendaNoSleep)
                      : SleepUi.duration(l, minutes),
                  target: minutes == null
                      ? null
                      : SleepUi.duration(l, day.week.sleepGoal),
                  ratio: minutes == null ? null : minutes / day.week.sleepGoal,
                ),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
          ],
          InkWell(
            key: const Key('agenda-food'),
            onTap: onMeals,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (empty)
                    Row(
                      children: [
                        Icon(Icons.restaurant_rounded, color: food, size: 20),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            l.agendaNoMeals,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        Icon(Icons.add_circle_outline, color: food, size: 21),
                      ],
                    ),
                  if (!empty || day.goal != null) ...[
                    if (empty) const SizedBox(height: 14),
                    for (final item in [
                      (
                        l.nutritionProgressCalories,
                        kcal,
                        day.goal?.calories,
                        'kcal',
                        Icons.local_fire_department_outlined,
                      ),
                      (
                        l.nutritionProgressProtein,
                        protein,
                        day.goal?.proteinG,
                        'g',
                        Icons.egg_outlined,
                      ),
                    ])
                      if (!empty || item.$3 != null)
                        Padding(
                          padding: EdgeInsets.only(
                            top: item.$4 == 'g' ? 13 : 0,
                          ),
                          child: _Metric(
                            icon: item.$5,
                            color: food,
                            title: item.$1,
                            value: item.$2 == null
                                ? (empty ? '—' : l.agendaUnknown)
                                : '${item.$2!.round()} ${item.$4}',
                            target: item.$3 == null
                                ? null
                                : '${item.$3!.round()} ${item.$4}',
                            ratio: item.$2 != null && (item.$3 ?? 0) > 0
                                ? (item.$2 ?? 0) / item.$3!
                                : null,
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, value;
  final String? target;
  final double? ratio;
  const _Metric({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    this.target,
    this.ratio,
  });
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      children: [
        Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 8),
            Flexible(child: Text(title, style: t.textTheme.titleSmall)),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: value,
                      style: t.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (target != null)
                      TextSpan(
                        text: ' / $target',
                        style: t.textTheme.bodySmall?.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
        if (ratio != null) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: ratio!.clamp(0, 1),
            color: color,
            backgroundColor: color.withValues(alpha: .13),
            borderRadius: BorderRadius.circular(8),
            minHeight: 6,
          ),
        ],
      ],
    );
  }
}
