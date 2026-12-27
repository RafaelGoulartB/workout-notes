import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/sleep_entry.dart';
import 'package:workout_notes/models/sleep_night_summary.dart';
import 'package:workout_notes/screens/sleep/sleep_tracker_screen.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/sleep/sleep_duration_chart.dart';
import 'package:workout_notes/widgets/sleep/sleep_history_row.dart';
import 'package:workout_notes/widgets/sleep/sleep_last_night_card.dart';
import 'package:workout_notes/widgets/sleep/sleep_schedule_chart.dart';
import 'package:workout_notes/widgets/sleep/sleep_trend_card.dart';
import 'package:workout_notes/widgets/sleep/sleep_ui.dart';
import 'package:workout_notes/widgets/sleep/sleep_week_card.dart';

import 'support/sql_capture.dart';
import 'support/test_app.dart';
import 'support/test_db.dart';

Widget _localized(Widget child, {ThemeData? theme}) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: theme,
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

void main() {
  testWidgets('last night card compares sleep with the goal', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _localized(
        SleepLastNightCard(
          entry: _entry(
            date: DateTime.now(),
            sleepMinutes: 480,
            actualSleepMinutes: 420,
            bedtimeMinutes: 1380,
            wakeTimeMinutes: 420,
          ),
          goalMinutes: 480,
          onTap: () => tapped = true,
        ),
        theme: ThemeData.dark(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Last night'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SleepBigDuration && widget.minutes == 420,
      ),
      findsOneWidget,
    );
    expect(find.text('88%'), findsWidgets);
    expect(find.text('23:00 → 07:00'), findsOneWidget);
    expect(find.text('1h 0min short'), findsOneWidget);
    // No time in bed recorded: the tile keeps the missing value visible.
    expect(find.text('--'), findsOneWidget);

    await tester.tap(find.text('Last night'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('last night card fits a compact phone', (tester) async {
    tester.view.physicalSize = const Size(300, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _localized(
        SleepLastNightCard(
          entry: _entry(date: DateTime(2000, 7, 26), sleepMinutes: 510),
          goalMinutes: 480,
          onTap: () {},
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Goal reached'), findsOneWidget);
    expect(find.text('Latest entry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('weekly metrics and chart tooltips agree across midnight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final days = _days();

    await tester.pumpWidget(
      _localized(
        SleepWeekCard(
          entries: [
            _entry(
              date: days[5],
              actualSleepMinutes: 390,
              bedtimeMinutes: 1430,
              wakeTimeMinutes: 430,
            ),
            _entry(date: days[6], bedtimeMinutes: 10, wakeTimeMinutes: 450),
          ],
          days: days,
          goalMinutes: 480,
        ),
      ),
    );
    await tester.pump();

    // Average of 6h 30min and 8h 0min.
    expect(find.text('7h 15min'), findsOneWidget);
    expect(find.text('94%'), findsOneWidget);
    expect(find.text('81%'), findsOneWidget);
    expect(find.text('2/7'), findsOneWidget);
    // The schedule is the default view.
    expect(find.byType(SleepScheduleChart), findsOneWidget);
    expect(find.byKey(const Key('sleep-schedule-chart')), findsOneWidget);

    expect(find.text('Avg. bedtime 00:00'), findsOneWidget);
    expect(find.text('Avg. wake-up 07:20'), findsOneWidget);

    final chart = tester.widget<BarChart>(find.byType(BarChart));
    final group = chart.data.barGroups[5];
    // Time runs downward: the rod spans from the wake-up (lower) to bedtime.
    expect(group.barRods.first.toY, closeTo(-(1430 / 60), 0.001));
    expect(group.barRods.first.fromY, closeTo(-(24 + 430 / 60), 0.001));
    final tooltip = chart.data.barTouchData.touchTooltipData.getTooltipItem(
      group,
      5,
      group.barRods.first,
      0,
    );
    final tooltipText = tooltip?.text;
    expect(tooltipText, isNotNull);
    expect(tooltipText, contains('Bedtime: 23:50'));
    expect(tooltipText, contains('Wake-up time: 07:10'));
    expect(tooltipText, contains('Recorded duration: 8h 0min'));
    expect(tooltipText, contains('Actual / estimated: 6h 30min'));

    final missingGroup = chart.data.barGroups[0];
    final missingTooltip = chart.data.barTouchData.touchTooltipData
        .getTooltipItem(missingGroup, 0, missingGroup.barRods.first, 0);
    expect(missingTooltip?.text, contains('No sleep record for this day'));
    expect(chart.data.barTouchData.allowTouchBarBackDraw, isTrue);

    await tester.tap(find.text('Duration'));
    await tester.pump();
    expect(find.byType(SleepDurationChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'browsing past weeks and paging history keeps the latest night in place',
    (tester) async {
      final (database, log) = await installCountingTestDb();
      addTearDown(uninstallTestDb);
      final today = dayOf(DateTime.now());
      for (var i = 0; i < 33; i++) {
        await database.insert(
          'sleep_entries',
          _entry(date: addDays(today, -i)).toMap(),
        );
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 5000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const TestApp.en(SleepTrackerScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(SleepHistoryRow), findsNWidgets(5));
      expect(
        log.statements.where((q) => q == 'query sleep_entries'),
        hasLength(1),
      );

      log.clear();
      for (var week = 1; week <= 4; week++) {
        await tester.tap(find.byKey(const Key('sleep-previous-week')));
        await tester.pumpAndSettle();
        final card = tester.widget<SleepWeekCard>(find.byType(SleepWeekCard));
        expect(card.entries.first.date, addDays(today, -7 * week));
        expect(card.entries.length, week == 4 ? 5 : 7);
      }
      // Only the fourth week extends past the first 30 nights.
      expect(log.reads, 1);
      final latest = tester.widget<SleepLastNightCard>(
        find.byType(SleepLastNightCard),
      );
      expect(latest.entry.date, today);

      final more = find.text('Load 5 more');
      for (var page = 0; page < 6; page++) {
        await tester.tap(more);
        await tester.pumpAndSettle();
      }
      expect(find.byType(SleepHistoryRow), findsNWidgets(33));
      expect(more, findsNothing);
    },
    // The dashboard uses local history without the Android monitoring channel.
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('duration chart pairs recorded and actual sleep per night', (
    tester,
  ) async {
    final days = _days();
    await tester.pumpWidget(
      _localized(
        SleepDurationChart(
          entries: [
            _entry(date: days[4], actualSleepMinutes: 390),
            _entry(date: days[6], estimatedSleepMinutes: 500),
          ],
          days: days,
          goalMinutes: 480,
        ),
      ),
    );
    await tester.pump();

    final chart = tester.widget<BarChart>(find.byType(BarChart));
    expect(chart.data.barGroups[0].barRods, isEmpty);
    // Recorded duration next to the actual sleep.
    expect(chart.data.barGroups[4].barRods.map((rod) => rod.toY), [8, 6.5]);
    expect(chart.data.extraLinesData.horizontalLines.single.y, 8);
    expect(find.text('Recorded duration'), findsOneWidget);
    expect(find.text('Actual / estimated'), findsOneWidget);
    expect(find.text('Target 8h 0min'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trend card needs two nights and then shows the average', (
    tester,
  ) async {
    final day = dayOf(DateTime.now());
    await tester.pumpWidget(
      _localized(
        SleepTrendCard(
          entries: [_entry(date: day, actualSleepMinutes: 420)],
          end: day,
          goalMinutes: 480,
        ),
      ),
    );
    expect(
      find.text('Add at least 2 records to see the trend.'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _localized(
        SleepTrendCard(
          entries: [
            _entry(date: day, actualSleepMinutes: 420),
            _entry(date: addDays(day, -1), actualSleepMinutes: 510),
          ],
          end: day,
          goalMinutes: 480,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('7h 45min'), findsOneWidget);
    expect(find.text('1 of 2 on goal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('history row shows window, time in bed and efficiency', (
    tester,
  ) async {
    await tester.pumpWidget(
      _localized(
        SleepHistoryRow(
          night: SleepNightSummary(
            session: null,
            entry: SleepEntry(
              id: 'night',
              date: DateTime(2026, 7, 26),
              sleepMinutes: 450,
              estimatedSleepMinutes: 400,
              bedtimeMinutes: 1400,
              wakeTimeMinutes: 410,
              timeInBedMinutes: 450,
              createdAt: DateTime(2026, 7, 26),
            ),
          ),
          goalMinutes: 480,
          onTap: () {},
        ),
      ),
    );

    expect(find.text('6h 40min'), findsOneWidget);
    expect(find.text('23:20 → 06:50 · In bed 7h 30min'), findsOneWidget);
    expect(find.text('89%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

List<DateTime> _days() {
  final end = DateTime(2026, 7, 26);
  return List.generate(7, (index) => addDays(end, index - 6));
}

SleepEntry _entry({
  required DateTime date,
  int sleepMinutes = 480,
  int? actualSleepMinutes,
  int? estimatedSleepMinutes,
  int? bedtimeMinutes,
  int? wakeTimeMinutes,
}) => SleepEntry(
  id: 'entry-${date.toIso8601String()}',
  date: date,
  sleepMinutes: sleepMinutes,
  actualSleepMinutes: actualSleepMinutes,
  estimatedSleepMinutes: estimatedSleepMinutes,
  bedtimeMinutes: bedtimeMinutes,
  wakeTimeMinutes: wakeTimeMinutes,
  createdAt: date,
);
