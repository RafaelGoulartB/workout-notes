import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/screens/workout/routine_day_editor_screen.dart';
import 'package:workout_notes/screens/workout/routines_screen.dart';

import 'package:workout_notes/widgets/strength/routines/routine_exercise_card.dart';

import 'support/ai_test_db.dart';
import 'support/strength_routines_seed.dart';

Widget _app(Widget home, {String language = 'pt'}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: Locale(language),
  home: home,
);

/// Lets real (sqflite ffi) I/O complete between frames.
Future<void> _settle(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Database db;

  setUpAll(() async {
    await initializeDateFormatting('pt');
    Intl.defaultLocale = 'pt';
  });

  setUp(() async {
    db = await installAiTestDb();
    await seedStrengthRoutines(db);
  });

  tearDown(() async => uninstallAiTestDb());

  testWidgets('routines list pins the routine in use with its days', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => seedRoutineWorkout(
        db,
        'w1',
        '2026-09-10',
        routineId: 'r1',
        dayId: 'd1',
      ),
    );

    await tester.pumpWidget(_app(const RoutinesScreen()));
    await _settle(tester);

    expect(find.text('EM USO'), findsOneWidget); // section header
    // Why it is in use, next to the section header.
    expect(find.text('Treinada mais recentemente'), findsOneWidget);
    expect(find.text('PPL'), findsOneWidget);
    expect(find.text('SUAS ROTINAS'), findsOneWidget);
    expect(find.text('Full body'), findsOneWidget);
    // Days of the active routine, each with a start button.
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Pull'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNWidgets(2));
    // Push was trained last, so Pull is next.
    expect(find.text('Próximo'), findsOneWidget);
    expect(find.textContaining('Último treino:'), findsWidgets);
    expect(find.text('Ainda não treinada'), findsOneWidget);
    expect(find.text('Nova rotina'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('duplicate and delete (with confirmation) from the menu', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const RoutinesScreen()));
    await _settle(tester);

    // Open the menu of the "Full body" card (the last popup button).
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicar'));
    await _settle(tester);
    expect(find.text('Full body (cópia)'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();
    // Confirmation first; cancelling keeps the routine.
    expect(find.textContaining('Excluir "'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('(cópia)'), findsOneWidget);
  });

  testWidgets('empty state offers to create a routine', (tester) async {
    await tester.runAsync(() => db.delete('routines'));
    await tester.pumpWidget(_app(const RoutinesScreen()));
    await _settle(tester);
    expect(find.text('Nenhuma rotina ainda'), findsOneWidget);
    expect(find.text('Nova rotina'), findsOneWidget);
  });

  testWidgets('routine form shows the hero, weekly muscles and days', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(const RoutineFormScreen(routineId: 'r1')));
    await _settle(tester);

    expect(find.text('desc'), findsOneWidget);
    expect(find.text('Músculos por semana'), findsOneWidget);
    expect(find.text('Recomendado: 10–20 séries'), findsOneWidget);
    expect(find.text('Baixo'), findsWidgets); // 3 and 2 sets, under 10
    expect(find.text('Push'), findsOneWidget);
    expect(find.text('Pull'), findsOneWidget);
    expect(find.text('Adicionar Dia'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.info_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('10 a 20 séries'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> openDays(WidgetTester tester, {String language = 'pt'}) async {
    tester.view.physicalSize = const Size(360, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(const RoutineFormScreen(routineId: 'r1'), language: language),
    );
    await _settle(tester);
  }

  Future<void> openOptions(WidgetTester tester, String tooltip) async {
    final button = find.byTooltip(tooltip);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<List<String>?> dayNames(WidgetTester tester) =>
      tester.runAsync(() async {
        final days = await DatabaseHelper.instance.routineRepo.getRoutineDays(
          'r1',
        );
        return days.map((d) => d['name'] as String).toList();
      });

  testWidgets(
    'duplicate suggests a name, allows cancel and saves a renamed day',
    (tester) async {
      await openDays(tester);
      Future<void> duplicate() async {
        await openOptions(tester, 'Opções de Push');
        expect(find.text('Mover para cima'), findsNothing);
        await tester.tap(find.text('Duplicar dia'));
        await tester.pumpAndSettle();
      }

      await duplicate();
      expect(find.text('Push (cópia)'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Duplicar'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(await dayNames(tester), ['Push', 'Pull']);
      await duplicate();
      await tester.enterText(find.byType(TextField), '  Peito B ');
      await tester.pump();
      await tester.tap(find.text('Duplicar'));
      await _settle(tester);
      expect(await dayNames(tester), ['Push', 'Pull', 'Peito B']);
      expect(find.text('Peito B'), findsOneWidget);
      expect(find.byTooltip('Opções de Peito B'), findsOneWidget);
    },
  );

  testWidgets('day menu persists moves and reflects the new boundaries', (
    tester,
  ) async {
    await openDays(tester, language: 'en');
    await openOptions(tester, 'Options for Push');
    expect(find.text('Move up'), findsNothing);
    expect(find.text('Duplicate day'), findsOneWidget);
    await tester.tap(find.text('Move down'));
    await _settle(tester);
    expect(await dayNames(tester), ['Pull', 'Push']);
    expect(
      tester.getTopLeft(find.text('Pull')).dy,
      lessThan(tester.getTopLeft(find.text('Push')).dy),
    );
    await openOptions(tester, 'Options for Push');
    expect(find.text('Move down'), findsNothing);
    await tester.tap(find.text('Move up'));
    await _settle(tester);
    expect(await dayNames(tester), ['Push', 'Pull']);
  });

  testWidgets(
    'a stale move reloads the remaining day and explains the failure',
    (tester) async {
      await openDays(tester);
      await openOptions(tester, 'Opções de Push');
      await tester.runAsync(
        () => DatabaseHelper.instance.routineRepo.deleteRoutineDay('d2'),
      );
      await tester.tap(find.text('Mover para baixo'));
      await _settle(tester);
      expect(find.text('Erro ao reordenar.'), findsOneWidget);
      expect(find.text('Pull'), findsNothing);
      expect(find.textContaining('Toque e segure'), findsNothing);
      await openOptions(tester, 'Opções de Push');
      expect(find.text('Duplicar dia'), findsOneWidget);
      expect(find.textContaining('Mover para'), findsNothing);
    },
  );

  testWidgets('dragging a day down persists the final drop position', (
    tester,
  ) async {
    await openDays(tester);
    final from = tester.getCenter(find.byKey(const ValueKey('d1')));
    final nextHeight = tester.getSize(find.byKey(const ValueKey('d2'))).height;
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveTo(from + Offset(0, nextHeight * 0.75));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    await _settle(tester, rounds: 10);
    expect(await dayNames(tester), ['Pull', 'Push']);
  });

  testWidgets('day editor summarizes the day and confirms removals', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        const RoutineDayEditorScreen(
          routineDayId: 'd1',
          routineId: 'r1',
          dayName: 'Push',
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('bench'), findsOneWidget);
    expect(find.text('1:00'), findsOneWidget); // rest of the exercise
    expect(find.text('80'), findsNWidgets(3)); // kg without a trailing ,0
    expect(find.text('A'), findsOneWidget); // warm-up letter (aquecimento)

    // Removing the exercise asks first.
    await tester.tap(
      find.descendant(
        of: find.byType(RoutineExerciseCard),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remover exercício'));
    await tester.pumpAndSettle();
    expect(find.text('Remover Exercício?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('bench'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
