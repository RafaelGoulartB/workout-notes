import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/run_voice_settings.dart';
import 'package:workout_notes/models/run_workout_step.dart';
import 'package:workout_notes/repositories/run_plan_repository.dart';
import 'package:workout_notes/screens/run/run_plan_workout_editor_screen.dart';
import 'package:workout_notes/widgets/run/run_plan_ui.dart';

import 'support/run_plan_fixtures.dart';
import 'support/test_db.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('pt'),
  home: child,
);

void main() {
  late RunPlanRepository repo;

  setUp(() async {
    await installTestDb();
    repo = RunPlanRepository();
  });

  tearDown(uninstallTestDb);

  /// The session's steps as `role:value:repeatCount` in order.
  Future<List<String>> stepsOf(String workoutId) async {
    final workout = (await repo.getWorkout(workoutId))!;
    final ordered = [...workout.steps]
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    return [
      for (final step in ordered)
        '${step.role.name}:${step.value}:${step.repeatCount}',
    ];
  }

  Future<String> openEditor(WidgetTester tester) async {
    final plan = await repo.createPlan(name: '10 km');
    final workoutId = (await seedIntervalSession(repo, plan.id)).id;
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _app(RunPlanWorkoutEditorScreen(workoutId: workoutId)),
    );
    await tester.pumpAndSettle();
    return workoutId;
  }

  final blockDelete = find.byTooltip('Excluir bloco');

  testWidgets(
    'deleting and undoing a repeat block restores every leg in place',
    (tester) async {
      final id = await openEditor(tester);
      expect(find.text('6x'), findsOneWidget);

      await tester.tap(blockDelete);
      await tester.pumpAndSettle();

      expect(find.text('6x'), findsNothing);
      expect(find.text('Bloco removido'), findsOneWidget);
      expect(find.text('Desfazer'), findsOneWidget);
      expect(await stepsOf(id), ['warmup:2000:1', 'cooldown:1000:1']);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      expect(find.text('6x'), findsOneWidget);
      expect(await stepsOf(id), [
        'warmup:2000:1',
        'work:800:6',
        'recovery:120:6',
        'cooldown:1000:1',
      ]);
      // Still one block, not two loose legs.
      final workout = await repo.getWorkout(id);
      final blocks = RunPlanUi.blocks(workout!.steps);
      expect(blocks.length, 3);
      expect(blocks[1].isRepeat, isTrue);
      expect(blocks[1].repeats, 6);
    },
  );

  testWidgets('undo does not merge into a block added after the delete', (
    tester,
  ) async {
    final id = await openEditor(tester);

    await tester.tap(blockDelete);
    await tester.pumpAndSettle();
    // A new block created meanwhile reuses group 1 (the highest is gone).
    await repo.addStep(
      workoutId: id,
      role: RunStepRole.work,
      metric: RunIntervalMetric.distance,
      value: 400,
      repeatGroup: 1,
      repeatCount: 4,
    );
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();

    final workout = await repo.getWorkout(id);
    final blocks = RunPlanUi.blocks(workout!.steps);
    expect(blocks.map((b) => b.steps.length).toList(), [1, 2, 1, 1]);
    expect(blocks[1].steps.first.value, 800);
    final added = blocks.singleWhere((b) => b.steps.first.value == 400);
    expect(added.steps.length, 1);
    expect(added.group, isNot(blocks[1].group));
  });

  testWidgets('deleting a single step still offers undo', (tester) async {
    final id = await openEditor(tester);

    await tester.tap(find.byTooltip('Excluir etapa').first);
    await tester.pumpAndSettle();
    expect(find.text('Etapa removida'), findsOneWidget);
    expect(await stepsOf(id), [
      'work:800:6',
      'recovery:120:6',
      'cooldown:1000:1',
    ]);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(await stepsOf(id), [
      'warmup:2000:1',
      'work:800:6',
      'recovery:120:6',
      'cooldown:1000:1',
    ]);
  });
}
