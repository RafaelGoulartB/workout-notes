import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_screen.dart';

import 'support/sql_capture.dart';
import 'support/test_app.dart';
import 'support/test_db.dart';

void main() {
  late Database db;
  late SqlLog log;
  final app = DatabaseHelper.instance;
  final apply = find.widgetWithText(FilledButton, 'Aplicar gasto diário');

  setUp(() async {
    (db, log) = await installCountingTestDb();
    await app.settingsRepo.setSettings({
      'nutrition_profile_sex': 'male',
      'nutrition_profile_age': '23',
      'nutrition_profile_height_cm': '179',
      'nutrition_profile_weight_kg': '75,5',
      'nutrition_profile_activity': 'light',
    });
  });
  tearDown(uninstallTestDb);

  Future<void> open(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    log.clear();
    await tester.pumpWidget(
      TestApp.pt(NutritionSettingsScreen(repository: app.nutritionRepo)),
    );
    await tester.pumpAndSettle();
    expect(
      log.statements.where((s) => s == 'query nutrition_goals'),
      hasLength(1),
    );
    final suggest = find.byIcon(Icons.calculate_outlined);
    await tester.scrollUntilVisible(suggest, 250);
    await tester.pumpAndSettle();
    log.clear();
    await tester.tap(suggest);
    await tester.pumpAndSettle();
    expect(log.reads, 2); // Latest body weight and profile settings.
  }

  testWidgets('latest weight wins and all profile edits commit together', (
    tester,
  ) async {
    await db.insert('body_measurements', {
      'id': 'w',
      'type': 'weight',
      'value': 80.0,
      'unit': 'kg',
      'date': '2026-09-11',
      'created_at': '2026-09-11',
    });
    final previous = await app.nutritionRepo.saveGoal(
      tdee: 2000,
      adjustmentKind: 'cut',
      adjustmentPercent: -10,
    );
    await open(tester);
    expect(find.text('2487 kcal'), findsOneWidget);
    expect(find.text('Déficit'), findsNothing);
    expect(find.text('Superávit'), findsNothing);
    expect(find.text('Objetivo'), findsNothing);
    expect(find.text('Distribuição de macros'), findsOneWidget);
    expect(
      find.text('Carboidratos usam as calorias restantes.'),
      findsOneWidget,
    );
    final protein = find.byType(TextField).at(3);
    await tester.enterText(protein, '8');
    await tester.pump();
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tester.enterText(protein, '2,0');
    await tester.pump();
    expect(find.text('160 g'), findsOneWidget);

    await db.execute("""
      CREATE TRIGGER fail_profile BEFORE INSERT ON app_settings
      WHEN NEW.key = 'nutrition_profile_macro_fat_g_kg'
      BEGIN SELECT RAISE(ABORT, 'fail last setting'); END
    """);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect((await app.nutritionRepo.getActiveGoal())?.id, previous.id);
    expect(find.text('Meta sugerida aplicada'), findsNothing);
    expect(find.text('Algo deu errado. Tente novamente.'), findsOneWidget);
    final saved = await app.settingsRepo.getSettings();
    expect(saved['nutrition_profile_weight_kg'], '75,5');
    expect(saved.containsKey('nutrition_profile_macro_protein_g_kg'), isFalse);
    await db.execute('DROP TRIGGER fail_profile');
    log.clear();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    // Retire the old goal, insert its replacement and save the profile.
    expect(log.writes, 3);
    expect(find.text('Meta sugerida aplicada'), findsOneWidget);
    final goal = (await app.nutritionRepo.getActiveGoal())!;
    expect(goal.proteinG, 160);
    expect(goal.adjustmentKind, 'cut');
    expect(goal.adjustmentPercent, -10);
    expect(goal.calories, closeTo(2487 * .9, .001));
    expect(goal.carbsG, 220);
    final updated = await app.settingsRepo.getSettings();
    expect(updated['nutrition_profile_macro_protein_g_kg'], '2.0');
    expect(updated['nutrition_profile_macro_fat_g_kg'], '1.0');
    expect(
      updated.containsKey('nutrition_profile_macro_maintenance_protein_g_kg'),
      isFalse,
    );
  });

  testWidgets('reads a comma-decimal profile and legacy maintenance ratios', (
    tester,
  ) async {
    await app.settingsRepo.setSettings({
      'nutrition_profile_macro_maintenance_protein_g_kg': '2.4',
      'nutrition_profile_macro_maintenance_fat_g_kg': '0.9',
    });
    await open(tester);
    expect(find.text('181 g'), findsOneWidget);
    expect(find.text('68 g'), findsOneWidget);
  });
}
