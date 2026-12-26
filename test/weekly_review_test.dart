import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/screens/nutrition/nutrition_day_detail_screen.dart';
import 'package:workout_notes/screens/planning/periodization_home_screen.dart';
import 'package:workout_notes/screens/planning/weekly_review_screen.dart';
import 'package:workout_notes/services/weekly_review.dart';
import 'package:workout_notes/utils/app_locale.dart';
import 'package:workout_notes/utils/date_utils.dart';

import 'support/sql_capture.dart';
import 'support/strength_workout_seed.dart';
import 'support/test_db.dart';

final monday = DateTime(2025, 12, 8);
String _date(int offset) => dateKey(addDays(monday, offset));

Future<void> runEntry(
  Database db,
  int day,
  int meters, {
  String type = 'running',
  String status = 'completed',
}) async {
  final date = _date(day);
  await db.insert('run_activities', {
    'id': '$day-$type-$status',
    'started_at': '${date}T07:00:00.000',
    'activity_type': type,
    'status': status,
    'distance_meters': meters,
    'duration_seconds': (meters * .36).round(),
    'created_at': date,
    'updated_at': date,
  });
}

Future<void> night(
  Database db,
  int day,
  int minutes,
  int bedtime, {
  int? actual,
  int? estimate,
}) async {
  final date = _date(day);
  await db.insert('sleep_entries', {
    'id': date,
    'date': date,
    'sleep_minutes': minutes,
    'actual_sleep_minutes': actual,
    'estimated_sleep_minutes': estimate,
    'bedtime_minutes': bedtime,
    'wake_time_minutes': (bedtime + minutes) % 1440,
    'created_at': date,
  });
}

Future<void> meal(
  Database db,
  int day,
  int kcal,
  double? protein, {
  String type = 'lunch',
}) async {
  final date = _date(day);
  final id = '$date-$type';
  await db.insert('meal_logs', {
    'id': id,
    'date': date,
    'meal_type': type,
    'created_at': date,
  });
  await db.insert('meal_log_items', {
    'id': id,
    'meal_log_id': id,
    'food_name_snapshot': 'Arroz e feijão',
    'quantity': 1,
    'unit': 'g',
    'calories': kcal,
    'protein_g': protein,
    'nutrition_snapshot_json': '{}',
    'created_at': date,
  });
}

Future<void> settleReview(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Database db;
  late SqlLog log;
  setUp(() async {
    (db, log) = await installCountingTestDb(seedMealTypes: true);
    await seedStrengthBasics(db);
  });
  tearDown(uninstallTestDb);

  test(
    'Wednesday compares Monday–Wednesday, even on a future initial date',
    () async {
      await seedWorkout(
        db,
        'old',
        date: _date(-7),
        exercises: [
          ('bench', [seedSet(55, 8), seedSet(60, 8)]),
        ],
      );
      await seedWorkout(
        db,
        'new',
        date: _date(0),
        exercises: [
          (
            'bench',
            [
              seedSet(65, 8),
              seedSet(75, 4),
              seedSet(80, 8, done: false),
              seedSet(20, 10, warmup: true),
            ],
          ),
          ('row', [seedSet(0, 10)]),
          ('treadmill', [seedSet(0, 30)]),
        ],
      );
      await db.update(
        'workouts',
        {'start_time': '2025-12-06T12:00:00.000'},
        where: 'id = ?',
        whereArgs: ['new'],
      );
      await seedWorkout(
        db,
        'open',
        date: _date(1),
        finished: false,
        exercises: [
          ('bench', [seedSet(100, 8)]),
        ],
      );
      await runEntry(db, -6, 5000);
      await runEntry(db, -3, 15000);
      await runEntry(db, 0, 4200);
      await runEntry(db, 1, 9000, type: 'stationary_bike');
      await runEntry(db, 1, 1800, status: 'recording');
      await runEntry(db, 2, 6000, type: 'treadmill');
      await runEntry(db, 3, 10000);
      final review = await WeeklyReview.load(
        addDays(monday, 12),
        today: addDays(monday, 2),
      );
      expect(log.reads, 4);
      expect(log.writes, 0);
      expect(review.previous.days.length, 3);
      expect(review.previous.distance, 5000);
      expect(review.current.trainingDays, 2);
      expect(review.current.workouts, 1);
      expect(review.current.volume, 820);
      expect(review.current.sets.length, 3);
      expect(review.current.distance, 10200);
      expect(review.current.runSeconds, 3672);
      expect(review.current.longestRun!.isTreadmill, isTrue);
      expect(review.liftGain!.gain, 5);
      expect(review.liftGain!.set.reps, 8);
    },
  );

  test(
    'averages use known daily totals, real zeroes and circular sleep times',
    () async {
      await meal(db, 0, 640, 32);
      await meal(db, 0, 510, 20, type: 'dinner');
      await meal(db, 1, 180, null);
      await meal(db, 1, 300, 12, type: 'dinner');
      await meal(db, 3, 140, 0);
      await night(db, 0, 480, 1430, actual: 430, estimate: 450);
      await night(db, 1, 480, 10, estimate: 460);
      await night(db, 6, 430, 0);
      final review = await WeeklyReview.load(monday, today: addDays(monday, 7));
      expect(review.current.loggedDays, 4);
      expect(review.current.averageCalories, 590);
      expect(review.current.averageProtein, 26);
      expect(review.current.protein.length, 2);
      expect(review.current.sleepMinutes, 440);
      expect(review.current.regularity, greaterThan(85));
      expect(review.previous.averageCalories, isNull);
      expect(review.previous.sleepMinutes, isNull);
      expect(review.previous.regularity, isNull);
      expect(review.previous.distance, isNull);
      expect(review.current.volume, isNull);
      expect(review.liftGain, isNull);
    },
  );

  test('Monday on a year boundary compares just one day', () async {
    final review = await WeeklyReview.load(
      DateTime(2024, 12, 30),
      today: DateTime(2024, 12, 30, 23),
    );
    expect(review.previous.start, DateTime(2024, 12, 23));
    expect(review.current.days.length, 1);
    expect(review.previous.days.length, 1);
    final next = await WeeklyReview.load(
      DateTime(2025, 1, 1),
      today: DateTime(2025, 1, 6),
    );
    expect(next.current.end, DateTime(2025, 1, 5));
    expect(next.previous.days.length, 7);
  });

  Future<void> pump(WidgetTester tester, String lang, Widget home) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() => AppLocale.apply(lang));
    await tester.pumpWidget(
      MaterialApp(
        locale: AppLocale.flutterLocale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );
    await settleReview(tester);
  }

  testWidgets(
    'Progress opens the current recap without a plan, with week controls',
    (tester) async {
      await pump(tester, 'en', const PeriodizationHomeScreen());
      await tester.tap(find.text('Weekly recap'));
      await settleReview(tester);
      expect(find.byType(WeeklyReviewScreen), findsOneWidget);
      expect(find.text('No entries this week'), findsOneWidget);
      IconButton next() => tester.widget(
        find.ancestor(
          of: find.byTooltip('Next week'),
          matching: find.byType(IconButton),
        ),
      );
      expect(next().onPressed, isNull);
      await tester.tap(find.byTooltip('Previous week'));
      await settleReview(tester);
      expect(next().onPressed, isNotNull);
      await tester.tap(find.byTooltip('Next week'));
      await settleReview(tester);
      expect(next().onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'large text preserves comparisons and hides unavailable changes',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.runAsync(() async {
        await meal(db, 0, 2100, 120);
        await night(db, 0, 452, 1420);
        await night(db, -7, 465, 1410);
      });
      await pump(tester, 'en', WeeklyReviewScreen(initialDate: monday));
      await tester.scrollUntilVisible(find.text('2100 kcal'), 300);
      expect(find.textContaining('Previously 7h'), findsOneWidget);
      expect(find.textContaining('Previously 0'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Portuguese recap on narrow screen opens the selected diary day',
    (tester) async {
      await tester.runAsync(() async {
        await runEntry(db, 0, 5120);
        await meal(db, 0, 560, 31.5);
        await night(db, 0, 455, 1400);
        await seedWorkout(
          db,
          'bench',
          date: _date(0),
          exercises: [
            ('bench', [seedSet(60, 8)]),
          ],
        );
      });
      await pump(tester, 'pt', WeeklyReviewScreen(initialDate: monday));
      expect(find.text('Resumo da semana'), findsOneWidget);
      expect(find.text('1 dia de treino'), findsOneWidget);
      expect(find.text('5,12 km'), findsOneWidget);
      expect(find.text('31,5 g'), findsOneWidget);
      await tester.tap(find.text('8').first);
      await settleReview(tester);
      expect(find.text('Diário alimentar'), findsOneWidget);
      await tester.tap(find.text('Diário alimentar'));
      await settleReview(tester);
      expect(
        tester
            .widget<NutritionDayDetailScreen>(
              find.byType(NutritionDayDetailScreen),
            )
            .initialDate,
        monday,
      );
      // Changes made in a detail route must be reflected on return.
      await tester.runAsync(() => meal(db, 0, 470, 24, type: 'dinner'));
      await tester.binding.handlePopRoute();
      await settleReview(tester);
      expect(find.text('1030 kcal'), findsOneWidget);
      expect(find.text('55,5 g'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
