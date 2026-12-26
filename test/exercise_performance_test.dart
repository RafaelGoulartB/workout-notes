import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/repositories/workout_performance_repository.dart';
import 'package:workout_notes/screens/workout/active_workout_screen.dart';
import 'package:workout_notes/widgets/workout/exercise_history.dart';

import 'support/exercise_performance_seed.dart';
import 'support/sql_capture.dart';
import 'support/strength_workout_seed.dart';
import 'support/test_db.dart';

void main() {
  late Database db;
  late SqlLog sql;
  final repo = DatabaseHelper.instance.workoutRepo;
  setUp(() async {
    Intl.defaultLocale = 'en';
    (db, sql) = await installCountingTestDb();
    await seedExercisePerformance(db);
  });
  tearDown(() async {
    Intl.defaultLocale = null;
    await uninstallTestDb();
  });

  Future<ExerciseWithSets> bench() async => ExerciseWithSets(
    entryId: 'live-e0',
    exerciseId: 'bench',
    name: 'Bench Press',
    exerciseType: 'weightReps',
    categoryName: 'Chest',
    categoryColor: Colors.red,
    sets: (await repo.getWorkoutSetsByEntry('live'))['live-e0']!,
  );

  test(
    'latest five per exercise exclude future, draft and unchecked sessions',
    () async {
      for (final (id, day) in [
        ('older', 1),
        ('old', 2),
        ('draft', 19),
        ('skipped', 20),
        ('early', 24),
        ('late', 24),
        ('future', 26),
      ]) {
        await seedWorkout(
          db,
          id,
          date: '2026-09-${day < 10 ? "0" : ""}$day',
          finished: id != 'draft',
          exercises: [
            ('bench', [seedSet(80, 8, done: id != 'skipped')]),
          ],
        );
      }
      await db.update('workouts', {
        'start_time': '2026-09-24T07:00:00',
        'end_time': '2026-09-24T08:00:00',
      }, where: "id='early'");
      final history = await repo.recentPerformances('live');
      expect(sql.total, 1);
      expect(history['bench']!.map((h) => h.date.day), [24, 17, 10, 3, 2]);
      expect(history['bench']!.first.startedAt!.hour, 7);
      expect(history['row']!.length, 3);
      expect(history['row']!.first.volume, 1620);
    },
  );

  test(
    'repeated entries, skipped slots and separate warm-up positions',
    () async {
      await seedWorkout(
        db,
        'split',
        date: '2026-09-21',
        exercises: [
          (
            'bench',
            [seedSet(85, 5), seedSet(80, 6, done: false), seedSet(72, 10)],
          ),
          ('bench', [seedSet(20, 16, warmup: true), seedSet(65, 12)]),
        ],
      );
      final session = (await repo.recentPerformances('live'))['bench']!.first;
      expect(session.volume, 1925);
      final target = await bench();
      final refs = session.references(target, 0);
      expect(refs.map((r) => r.row?['weight']), [null, 85, null, 72]);
      expect(refs[1].change, isNull);
      expect(session.references(target, 1).map((r) => r.row?['weight']), [
        20,
        65,
        null,
        null,
      ]);
      expect(session.references(target, 2).every((r) => r.row == null), isTrue);
    },
  );

  test(
    'partial results preserve other values, undo respects later edits and completion',
    () async {
      await db.update('sets', {
        'weight': null,
        'rpe': 9,
        'distance': 5,
        'comment': 'past',
      }, where: "id='2026-09-17-e0-s2'");
      await db.update('sets', {
        'rpe': 6,
        'distance': 2,
      }, where: "id='live-e0-s2'");
      await db.update('sets', {'weight': null}, where: "id='live-e0-s3'");
      final source = (await repo.recentPerformances('live'))['bench']!.first;
      final changes = source
          .references(await bench(), 0)
          .map((r) => r.change)
          .nonNulls
          .toList();
      expect(changes, hasLength(2));
      final before = (await repo.getSet('live-e0-s2'))!;
      sql.clear();
      final applied = await repo.applySetValues(changes);
      expect(sql.total, 1);
      expect(applied, hasLength(2));
      expect(await repo.getSet('live-e0-s2'), {...before, 'reps': 9});
      expect((await repo.getSet('live-e0-s3'))!['weight'], 72.5);
      expect(await repo.applySetValues(changes), isEmpty);
      await repo.updateSet('live-e0-s2', reps: 11);
      await repo.toggleSetComplete('live-e0-s3');
      expect(
        await repo.applySetValues(applied.map((c) => c.reversed).toList()),
        isEmpty,
      );
      expect((await repo.getSet('live-e0-s2'))!['reps'], 11);
      expect((await repo.getSet('live-e0-s3'))!['weight'], 72.5);
      await repo.toggleSetComplete('live-e0-s3');
      await repo.applySetValues([applied.last.reversed]);
      expect((await repo.getSet('live-e0-s3'))!['weight'], isNull);
      await db.update('workouts', {
        'end_time': '2026-09-24T19:00:00',
      }, where: "id='live'");
      expect(await repo.applySetValues(changes), isEmpty);
    },
  );

  test(
    'zero load with reps is bodyweight, an empty set never clears a plan',
    () async {
      await db.update('sets', {
        'weight': 0,
        'reps': 0,
      }, where: "id='2026-09-17-e0-s2'");
      await db.update('sets', {
        'weight': 0,
        'reps': 12,
      }, where: "id='2026-09-17-e0-s3'");
      final source = (await repo.recentPerformances('live'))['bench']!.first;
      final refs = source.references(await bench(), 0);
      expect(refs[2].change, isNull);
      expect(refs[3].change!.after, {'weight': 0, 'reps': 12});
    },
  );

  test(
    'labels use the actual fields, localized decimals and duration',
    () async {
      Intl.defaultLocale = 'pt_BR';
      final loc = await AppLocalizations.delegate.load(const Locale('pt'));
      String label(String type) => performanceLabel(loc, type, {
        'weight': 22.25,
        'distance': 1.25,
        'time_seconds': 95,
        'reps': 12,
      });
      expect(label('weightReps'), '22,25 kg × 12');
      expect(label('distanceTime'), '1,25 km · 1:35');
      expect(label('weightDistance'), '22,25 kg · 1,25 km');
      expect(label('repsOnly'), '12 rep.');
      expect(label('timeOnly'), '1:35');
      expect(performanceLabel(loc, 'weightTime', {'time_seconds': 45}), '45s');
    },
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
    'phone: copy one set, undo, then use an older session for pending sets only',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ActiveWorkoutScreen(workoutId: 'live'),
        ),
      );
      await settle(tester);
      expect(find.text('Sep 17, 2026'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('live-e0')),
          matching: find.byTooltip('Copy to set 2'),
        ),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Copy to set 3').first);
      await settle(tester);
      expect(find.text('75 kg × 9'), findsNWidgets(2));
      expect(find.text('1 set updated'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.text('75 kg × 9'), findsOneWidget);
      await tester.tap(find.text('Recent workouts').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sep 10, 2026'), findsOneWidget);
      final action = find.text('Copy to 2 pending sets').at(1);
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await settle(tester);
      expect(find.text('2 sets updated'), findsOneWidget);
      expect(find.text('72.5 kg × 9'), findsOneWidget);
      final saved = await tester.runAsync(
        () => repo.getWorkoutSetsByEntry('live'),
      );
      final rows = saved!['live-e0']!;
      expect(rows.map((s) => s['weight']), [40, 77.5, 72.5, 70]);
      expect(rows.map((s) => s['is_complete']), [1, 1, 0, 0]);
      expect(rows[2]['comment'], 'Pausa curta');
      expect(saved['live-e1']!.every((s) => s['weight'] == 62.5), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('narrow Portuguese layout copies only distance and time', (
    tester,
  ) async {
    Intl.defaultLocale = 'pt_BR';
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      await db.update('exercises', {
        'name': 'Esteira',
        'type': 'distanceTime',
      }, where: "id='bench'");
      await db.update('sets', {
        'distance': 1.25,
        'time_seconds': 390,
      }, where: "id='2026-09-17-e0-s2'");
    });
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('pt'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ActiveWorkoutScreen(workoutId: 'live'),
      ),
    );
    await settle(tester);
    expect(find.text('1,25 km · 6:30'), findsOneWidget);
    await tester.tap(find.byTooltip('Copiar para a série 3').first);
    await settle(tester);
    expect(find.text('1 série atualizada'), findsOneWidget);
    final saved = await tester.runAsync(() => repo.getSet('live-e0-s2'));
    expect(saved!['distance'], 1.25);
    expect(saved['time_seconds'], 390);
    expect(saved['weight'], 77.5);
    expect(saved['reps'], 10);
    await tester.tap(find.text('Treinos anteriores').first);
    await tester.pumpAndSettle();
    expect(find.text('Aquecimento'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
