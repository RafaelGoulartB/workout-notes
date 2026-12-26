import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/main.dart';
import 'package:workout_notes/repositories/agenda_repository.dart';
import 'package:workout_notes/screens/main_shell.dart';
import 'package:workout_notes/screens/nutrition/nutrition_day_detail_screen.dart';
import 'package:workout_notes/screens/today/week_planner_screen.dart';
import 'package:workout_notes/services/agenda_service.dart';
import 'package:workout_notes/state/sections_notifier.dart';
import 'package:workout_notes/utils/date_utils.dart';

import 'support/strength_home_fixtures.dart';
import 'support/test_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Database db;
  final today = dayOf(DateTime.now());
  setUp(() async {
    db = await installTestDb(seedMealTypes: true);
    WorkoutNotesApp.sections = SectionsNotifier(false);
  });
  tearDown(() async {
    WorkoutNotesApp.sections.dispose();
    await uninstallTestDb();
  });

  Future<void> seed() async {
    await seedStrengthCatalog(db);
    await seedRoutine(
      db,
      id: 'r',
      name: 'A/B',
      days: [
        (id: 'a', name: 'Upper'),
        (id: 'empty', name: 'Empty'),
        (id: 'b', name: 'Lower'),
      ],
    );
    await seedRoutineExercise(db, id: 'ra', dayId: 'a', exerciseId: 'bench');
    await seedRoutineExercise(db, id: 'rb', dayId: 'b', exerciseId: 'squat');
  }

  test(
    'rotation skips empty days, wraps and follows date order rather than tap order',
    () async {
      await seed();
      final routine =
          (await DatabaseHelper.instance.routineRepo.getRoutineSummaries())
              .single;
      final dates = {addDays(today, 5), today, addDays(today, 3)};
      final result = rotateDays(routine, 'b', dates);
      expect(result.keys, [today, addDays(today, 3), addDays(today, 5)]);
      expect(result.values.map((d) => d.id), ['b', 'a', 'b']);
    },
  );

  test(
    'an explicit session replaces a suggestion, and only today suggests a routine',
    () async {
      await seed();
      final service = AgendaService();
      final snapshot = await service.load(today);
      expect(snapshot.routine?.routineDayId, 'a');
      expect(snapshot.total((m) => m.calories), isNull);
      final monday = mondayOf(today);
      final other = await service.load(
        addDays(monday, 3),
        cached: snapshot.week,
      );
      expect(other.week, same(snapshot.week));
      final previous = await service.load(
        addDays(monday, -1),
        cached: snapshot.week,
      );
      expect(previous.week, isNot(same(snapshot.week)));
      expect(previous.routine, isNull);
      await AgendaRepository().schedule({today: 'b'});
      final refreshed = await service.load(today);
      expect(refreshed.week.marks(today), {AgendaMark.activity});
      expect(refreshed.workouts.single.name, 'Lower');
      expect(refreshed.routine, isNull);
    },
  );

  Future<void> settle(WidgetTester t, {Widget? root, Finder? tap}) async {
    await t.runAsync(() async {
      if (root != null) await t.pumpWidget(root);
      if (tap != null) await t.tap(tap);
      await t.pump();
      await Future<void>.delayed(const Duration(milliseconds: 350));
      await t.pump();
    });
    await t.pump(const Duration(milliseconds: 550));
  }

  Future<void> mount(WidgetTester t, {double scale = 1}) async {
    t.view.physicalSize = const Size(320, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await settle(
      t,
      root: MaterialApp(
        locale: const Locale('pt'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const MainShell(),
      ),
    );
  }

  testWidgets(
    'the empty home opens a previous date and passes that date into the diary',
    (t) async {
      await mount(t, scale: 1.35);
      expect(find.text('Progresso'), findsNothing);
      expect(find.text('Treinar'), findsOneWidget);
      expect(find.text('Correr'), findsOneWidget);
      await settle(t, tap: find.byTooltip('Semana anterior'));
      expect(find.text('Treinar'), findsNothing);
      await settle(t, tap: find.byKey(const Key('agenda-food')));
      expect(
        t
            .widget<NutritionDayDetailScreen>(
              find.byType(NutritionDayDetailScreen),
            )
            .initialDate,
        addDays(today, -7),
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'the planner previews changes and returns to a persisted session',
    (t) async {
      await t.runAsync(seed);
      await mount(t);
      await settle(t, tap: find.byKey(const Key('agenda-plan')));
      expect(find.byType(WeekPlannerScreen), findsOneWidget);
      final save = find.byKey(const Key('save-week'));
      expect(t.widget<FilledButton>(save).onPressed, isNull);
      for (final offset in [1, 0]) {
        final slot = find.byKey(
          ValueKey('slot-${dateKey(addDays(today, offset))}'),
        );
        await t.ensureVisible(slot);
        await t.pumpAndSettle();
        await t.tap(slot);
        await t.pumpAndSettle();
      }
      expect(find.textContaining('2 treinos'), findsOneWidget);
      await t.runAsync(() async {
        expect(await db.query('workouts'), isEmpty);
      });
      await settle(t, tap: save);
      await settle(t);
      expect(find.byType(WeekPlannerScreen), findsNothing);
      expect(find.byTooltip('Mover treino'), findsOneWidget);
      await t.runAsync(() async {
        final saved = await AgendaRepository().workouts(today);
        expect(saved.map((w) => w.name), ['Upper', 'Lower']);
      });
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
