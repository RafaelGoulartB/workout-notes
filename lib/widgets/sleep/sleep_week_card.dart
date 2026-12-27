import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/sleep_entry.dart';
import 'package:workout_notes/utils/sleep_stats.dart';
import 'package:workout_notes/widgets/sleep/sleep_duration_chart.dart';
import 'package:workout_notes/widgets/sleep/sleep_schedule_chart.dart';
import 'package:workout_notes/widgets/sleep/sleep_ui.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

enum SleepWeekView { schedule, duration }

/// One card for the selected week: average, regularity, efficiency and
/// nights recorded, then a duration or schedule chart behind a tab switch.
class SleepWeekCard extends StatefulWidget {
  final List<SleepEntry> entries;
  final List<DateTime> days;
  final int goalMinutes;

  const SleepWeekCard({
    super.key,
    required this.entries,
    required this.days,
    required this.goalMinutes,
  });

  @override
  State<SleepWeekCard> createState() => _SleepWeekCardState();
}

class _SleepWeekCardState extends State<SleepWeekCard> {
  SleepWeekView _view = SleepWeekView.schedule;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final loc = AppLocalizations.of(context)!;
    final stats = SleepStats(widget.entries);

    final metrics = <Widget>[
      AppStatTile(
        label: loc.sleepAverageSleep,
        value: SleepUi.duration(loc, stats.averageMinutes?.round()),
      ),
      Tooltip(
        message: loc.sleepRegularityInfo,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 5),
        child: AppStatTile(
          label: loc.sleepRegularity,
          value: stats.regularity == null
              ? '--'
              : '${stats.regularity!.round()}%',
        ),
      ),
      AppStatTile(
        label: loc.sleepEfficiency,
        value: stats.efficiency == null
            ? '--'
            : '${stats.efficiency!.round()}%',
        color: SleepUi.efficiencyColor(colors, stats.efficiency),
      ),
      AppStatTile(
        label: loc.sleepNightsShort,
        value: '${widget.entries.length}/7',
      ),
    ];
    return AppSectionCard(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth >=
                  MediaQuery.textScalerOf(context).scale(11) * 29) {
                return AppStatRow(children: metrics);
              }
              return Column(
                children: [
                  AppStatRow(children: metrics.take(2).toList()),
                  const SizedBox(height: 12),
                  AppStatRow(children: metrics.skip(2).toList()),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          AppSegmentedTabs<SleepWeekView>(
            values: SleepWeekView.values,
            selected: _view,
            labelOf: (view) => switch (view) {
              SleepWeekView.duration => loc.sleepWeekTabDuration,
              SleepWeekView.schedule => loc.sleepWeekTabSchedule,
            },
            onChanged: (view) => setState(() => _view = view),
          ),
          const SizedBox(height: 16),
          switch (_view) {
            SleepWeekView.duration => SleepDurationChart(
              entries: widget.entries,
              days: widget.days,
              goalMinutes: widget.goalMinutes,
            ),
            SleepWeekView.schedule => SleepScheduleChart(
              entries: widget.entries,
              days: widget.days,
            ),
          },
        ],
      ),
    );
  }
}
