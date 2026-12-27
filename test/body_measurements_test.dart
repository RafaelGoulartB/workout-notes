import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/body_measurement_types.dart';
import 'package:workout_notes/utils/body_tracker_utils.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/body_tracker/chart_cards.dart';

import 'support/strength_workout_seed.dart';
import 'support/test_db.dart';

void main() {
  final repo = DatabaseHelper.instance.bodyMeasurementRepo;
  const weight = {
    'type': 'weight',
    'value': 72.0,
    'unit': 'kg',
    'date': '2026-05-03',
  };

  test(
    'quick entry rolls back earlier measurements if a later insert fails',
    () async {
      await installTestDb();
      addTearDown(uninstallTestDb);
      await expectLater(
        repo.addBodyMeasurementsBatch([
          weight,
          {...weight, 'value': null},
        ]),
        throwsA(isA<DatabaseException>()),
      );
      expect(await repo.getBodyMeasurements(), isEmpty);
    },
  );

  test(
    'a batch preserves blood pressure, fasting state, photos and same-day order',
    () async {
      final db = await installTestDb();
      addTearDown(uninstallTestDb);
      await repo.addBodyMeasurementsBatch([
        weight,
        {...weight, 'value': 73.0},
        {
          'type': 'bloodPressure',
          'value': 120.0,
          'secondary_value': 80.0,
          'unit': 'mmHg',
          'is_fasted': true,
          'photos_paths': ['log.jpg'],
        },
      ]);
      final pressure = (await repo.getBodyMeasurements(
        type: 'bloodPressure',
      )).single;
      final type = kBodyMeasureTypes.singleWhere(
        (t) => t.id == 'bloodPressure',
      );
      expect(formatMeasurementValue(pressure, type), '120/80 mmHg');
      expect(pressure['is_fasted'], 1);
      expect(pressure['photos_paths'], '["log.jpg"]');
      // Imported entries can have identical timestamps.
      await db.update('body_measurements', {
        'created_at': '2026-05-03T18:00:00',
      });
      final history = await repo.getBodyMeasurements(type: 'weight', limit: 1);
      expect(history.single['value'], 73);
      expect(await repo.getLatestWeightKg(), 73);
      final summary = await repo.getBodyMeasurementsSummary();
      expect(summary.singleWhere((m) => m['type'] == 'weight')['value'], 73);
    },
  );

  test(
    'composition and completed volume share one ordered row per weigh-in',
    () async {
      final db = await installTestDb();
      addTearDown(uninstallTestDb);
      await seedStrengthBasics(db);
      final today = DateTime.now();
      final day = dateKey(today);
      await repo.addBodyMeasurementsBatch([
        {...weight, 'date': dateKey(addDays(today, -1)), 'value': 71.0},
        {...weight, 'date': day},
        {...weight, 'date': day, 'value': 73.0},
        {'type': 'waist', 'value': 86.0, 'unit': 'cm', 'date': day},
        {'type': 'waist', 'value': 84.0, 'unit': 'cm', 'date': day},
      ]);
      await seedWorkout(
        db,
        'done',
        date: day,
        exercises: [
          (
            'bench',
            [
              seedSet(100, 10),
              seedSet(50, 10, done: false),
              seedSet(60, 5, warmup: true),
            ],
          ),
        ],
      );
      await seedWorkout(
        db,
        'open',
        date: day,
        finished: false,
        exercises: [
          ('bench', [seedSet(120, 10)]),
        ],
      );

      final trend = await repo.getBodyCompositionTrend();
      expect(trend.map((r) => r['weight']), [71, 72, 73]);
      expect(trend.map((r) => r['volume']), [0, 1000, 1000]);
      expect(trend.map((r) => r['waist']), [null, 84, 84]);
    },
  );

  testWidgets(
    'both sides use the same date axis without dropping repeat measurements',
    (tester) async {
      const readings = [
        {'date': '2026-05-03', 'side': 'right', 'value': 35},
        {'date': '2026-05-03', 'side': 'left', 'value': 34},
        {'date': '2026-05-02', 'side': 'right', 'value': 33},
        {'date': '2026-05-01', 'side': 'left', 'value': 32},
        {'date': '2026-05-01', 'side': 'left', 'value': 31},
      ];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BodyChartCard(
              type: kBodyMeasureTypes.singleWhere((t) => t.id == 'arm'),
              measurements: readings,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chart = tester.widget<LineChart>(find.byType(LineChart)).data;
      expect(chart.lineBarsData[0].spots, const [
        FlSpot(0, 31),
        FlSpot(1, 32),
        FlSpot(3, 34),
      ]);
      expect(chart.lineBarsData[1].spots, const [FlSpot(2, 33), FlSpot(3, 35)]);
      expect(find.text('05-02'), findsOneWidget);
    },
  );
}
