import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/main.dart';
import 'package:workout_notes/screens/settings/ai_settings_screen.dart';
import 'package:workout_notes/screens/settings/data_privacy_screen.dart';
import 'package:workout_notes/screens/settings/general_settings_screen.dart';
import 'package:workout_notes/screens/settings/settings_catalog.dart';
import 'package:workout_notes/screens/settings/settings_screen.dart';
import 'package:workout_notes/state/ai_settings_notifier.dart';
import 'package:workout_notes/state/sections_notifier.dart';

Widget _app(Widget child, {String locale = 'pt'}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: Locale(locale),
  home: child,
);

void main() {
  testWidgets('settings hub separates app and section settings', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app(const AppSettingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Configurações'), findsOneWidget);
    expect(find.text('Preferências do aplicativo'), findsOneWidget);
    expect(find.text('Treino'), findsOneWidget);
    expect(find.text('Sono'), findsOneWidget);
    expect(find.text('Alimentação'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Inteligência artificial'), findsOneWidget);
    expect(find.text('Dados e privacidade'), findsOneWidget);
  });

  final pt = lookupAppLocalizations(const Locale('pt'));
  final en = lookupAppLocalizations(const Locale('en'));

  test('search folds accents, splits words and only indexes public labels', () {
    Iterable<String> titles(String query) =>
        searchSettings(query).map((match) => match.entry.title(pt));
    expect(titles('  PROTEINA   alimentação '), [pt.nutritionProgressProtein]);
    expect(titles('SENSIBILIDADE'), [pt.sleepSmartWakeTitle]);
    expect(titles('snooze'), contains(pt.sleepSettingsSnoozeToggle));
    expect(titles('co\u0301digo barras'), [pt.sleepMissionToggle]);
    expect(titles('vibracao'), contains(pt.settingsRestTimerNotif));
    expect(titles('API key'), [pt.aiSettingsProvidersCard]);
    expect(titles('memoria'), [pt.aiSettingsMemory]);
    expect(titles('backup'), [
      pt.settingsExportBackup,
      pt.settingsImportBackup,
    ]);
    expect(titles(pt.settingsGenerateTestData), isEmpty);
    expect(titles('   '), isEmpty);
  });

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
  }

  testWidgets('a deep result reveals the row and returns to the same query', (
    tester,
  ) async {
    WorkoutNotesApp.themeNotifier = ThemeNotifier(
      AccentColors.defaultColor,
      ThemeMode.light,
    );
    await tester.binding.setSurfaceSize(const Size(360, 420));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(const AppSettingsScreen()));
    await tester.pumpAndSettle();
    await search(tester, 'ingles');
    expect(find.text(pt.settingsLanguage), findsOneWidget);
    await tester.tap(find.text(pt.settingsLanguage));
    await tester.pumpAndSettle();
    expect(find.byType(GeneralSettingsScreen), findsOneWidget);
    expect(find.text(pt.settingsLanguage).hitTestable(), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('ingles'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byTooltip(pt.commonClearSearch));
    await tester.pumpAndSettle();
    expect(find.text(pt.tabWorkout), findsOneWidget);
    expect(find.byTooltip(pt.commonClearSearch), findsNothing);
  });

  testWidgets('empty state, submit, back and clear recover the original list', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const AppSettingsScreen(), locale: 'en'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text(en.settingsDataPrivacyTitle));
    await search(tester, 'xyzzz');
    expect(find.text(en.settingsSearchEmpty), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(en.settingsSearchEmpty), findsNothing);
    expect(tester.getTopLeft(find.text(en.settingsDataPrivacyTitle)), before);
    await search(tester, 'restaurar');
    await tester.tap(find.text(en.settingsImportBackup));
    await tester.pumpAndSettle();
    expect(find.byType(DataPrivacyScreen), findsOneWidget);
    expect(find.text(en.settingsImportBackup).hitTestable(), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('hidden Progress tab can be re-enabled from search', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    WorkoutNotesApp.sections = SectionsNotifier(false);
    await tester.pumpWidget(_app(const AppSettingsScreen()));
    await tester.pumpAndSettle();
    await search(tester, 'mostrar progresso');
    await tester.tap(find.text(pt.settingsPlanSectionToggle));
    await tester.pumpAndSettle();
    expect(WorkoutNotesApp.sections.planEnabled, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(WorkoutNotesApp.sections.planEnabled, isTrue);
  });

  testWidgets(
    'coach shortcut respects setup and ignores personal instructions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final ai = AiSettingsNotifier(
        prefs: await SharedPreferences.getInstance(),
      );
      WorkoutNotesApp.aiSettings = ai;
      await ai.setCustomInstructions('private-example');
      await tester.pumpWidget(_app(const AppSettingsScreen()));
      await tester.pumpAndSettle();
      await search(tester, 'private-example');
      expect(find.text(pt.settingsSearchEmpty), findsOneWidget);
      await search(tester, 'chat');
      await tester.tap(find.text(pt.aiCoachEntry));
      await tester.pumpAndSettle();
      expect(find.byType(AiSettingsScreen), findsOneWidget);
      expect(find.text(pt.aiCoachConfigureBeforeChat), findsOneWidget);
    },
  );
}
