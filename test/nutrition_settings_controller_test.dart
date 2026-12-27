import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_controller.dart';
import 'package:workout_notes/utils/nutrition_goal_suggest.dart';

import 'support/test_db.dart';

void main() {
  test(
    'manual edits stay independent until the expenditure or adjustment changes',
    () async {
      await installTestDb();
      addTearDown(uninstallTestDb);
      final repo = DatabaseHelper.instance.nutritionRepo;
      final controller = NutritionSettingsController(repository: repo);
      addTearDown(controller.dispose);
      await controller.updateTdee(2500);
      await controller.saveMacro(NutritionMacro.protein, 150);
      await controller.saveMacro(NutritionMacro.carbs, 125);
      await controller.saveMacro(NutritionMacro.fat, 60);
      expect(controller.current?.carbsG, 125);
      await controller.updateAdjustment(-20);
      final adjusted = (await repo.getActiveGoal())!;
      expect(
        (adjusted.adjustmentKind, adjusted.calories, adjusted.carbsG),
        ('cut', 2000, 215),
      );
      await controller.saveMacro(NutritionMacro.fat, null);
      expect(controller.current?.fatG, isNull);
      await controller.updateTdee(2600);
      expect(controller.current?.carbsG, 215);
      expect(controller.current?.calories, 2080);
    },
  );

  group('resolveCarbs', () {
    test('never goes negative', () {
      expect(
        NutritionSettingsController.resolveCarbs(
          tdee: 1200,
          adjustmentPercent: -30,
          proteinG: 200,
          fatG: 100,
          carbsG: 50,
        ),
        0,
      );
    });

    test('keeps the given carbs when the goal cannot be derived', () {
      expect(
        NutritionSettingsController.resolveCarbs(
          tdee: null,
          adjustmentPercent: 0,
          proteinG: 150,
          fatG: 60,
          carbsG: 180,
        ),
        180,
      );
      expect(
        NutritionSettingsController.resolveCarbs(
          tdee: 2500,
          adjustmentPercent: 0,
          proteinG: null,
          fatG: 60,
          carbsG: 180,
        ),
        180,
      );
    });
  });

  group('formatting', () {
    test('percent labels are signed only when positive', () {
      expect(NutritionSettingsController.formatPercent(15.25), '+15.25%');
      expect(NutritionSettingsController.formatPercent(-15), '-15%');
      expect(NutritionSettingsController.formatPercent(0), '0%');
    });

    test('unknown adjustment kinds fall back to maintenance', () {
      expect(
        NutritionSettingsController.parseAdjustmentKind('bulk'),
        NutritionObjective.bulk,
      );
      expect(
        NutritionSettingsController.parseAdjustmentKind('nonsense'),
        NutritionObjective.maintenance,
      );
    });
  });
}
