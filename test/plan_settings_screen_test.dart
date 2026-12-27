import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:workout_notes/main.dart';
import 'package:workout_notes/screens/settings/plan_settings_screen.dart';
import 'package:workout_notes/state/sections_notifier.dart';

import 'support/test_app.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WorkoutNotesApp.sections = SectionsNotifier();
  });

  testWidgets('toggling the switch disables the plan section', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const TestApp.pt(PlanSettingsScreen()));
    await tester.pumpAndSettle();

    expect(WorkoutNotesApp.sections.planEnabled, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(WorkoutNotesApp.sections.planEnabled, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(WorkoutNotesApp.sections.planEnabled, isTrue);
  });
}
