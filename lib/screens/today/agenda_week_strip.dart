import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/services/agenda_service.dart';
import 'package:workout_notes/utils/date_utils.dart';

extension AgendaColor on AgendaMark {
  Color color(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (this) {
      AgendaMark.activity =>
        dark ? const Color(0xff6ee0c1) : const Color(0xff00715c),
      AgendaMark.food =>
        dark ? const Color(0xffffbe76) : const Color(0xff9b5100),
      AgendaMark.sleep =>
        dark ? const Color(0xffb5abff) : const Color(0xff6151b2),
    };
  }

  String label(AppLocalizations l) => switch (this) {
    AgendaMark.activity => l.agendaActivity,
    AgendaMark.food => l.agendaMeals,
    AgendaMark.sleep => l.tabSleep,
  };
}

class AgendaWeekStrip extends StatelessWidget {
  const AgendaWeekStrip({
    super.key,
    required this.date,
    required this.week,
    required this.onDate,
  });
  final DateTime date;
  final AgendaWeek? week;
  final ValueChanged<DateTime> onDate;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = dayOf(DateTime.now());
    final start = mondayOf(date);
    final label = DateFormat.E(l.localeName);
    return GestureDetector(
      onHorizontalDragEnd: (e) {
        final v = e.primaryVelocity ?? 0;
        if (v.abs() > 100) onDate(addDays(date, v < 0 ? 7 : -7));
      },
      child: Row(
        children: List.generate(7, (i) {
          final day = addDays(start, i);
          final selected = day == date;
          final marks = week?.marks(day) ?? {};
          final ink = selected ? colors.onPrimaryContainer : colors.onSurface;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                label: [
                  DateFormat.yMMMMEEEEd(l.localeName).format(day),
                  if (day == today) l.commonToday,
                  for (final mark in marks) mark.label(l),
                ].join(', '),
                button: true,
                selected: selected,
                excludeSemantics: true,
                onTap: () => onDate(day),
                child: Material(
                  color: selected
                      ? colors.primaryContainer
                      : Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: day == today
                        ? BorderSide(color: colors.primary)
                        : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('agenda-${dateKey(day)}'),
                    onTap: () => onDate(day),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label
                                  .format(day)
                                  .replaceAll('.', '')
                                  .toUpperCase(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          SizedBox(
                            height: 6,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final mark in marks)
                                  Container(
                                    width: 5,
                                    height: 5,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: mark.color(context),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
