import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/services/backup_actions.dart';
import 'package:workout_notes/services/export_service.dart';
import 'package:workout_notes/widgets/settings/backup_flows.dart';

class _Actions extends BackupActions {
  final preparation = Completer<PreparedBackup>();
  final restored = <PreparedBackup>[];

  @override
  Future<String> backupsPathDescription(AppLocalizations loc) async =>
      'Backups';

  @override
  Future<PickedBackup?> pickBackupFile() async =>
      const PickedBackup(BackupFileSource('private.json'));

  @override
  Future<PreparedBackup> prepare(BackupSource source) => preparation.future;

  @override
  Future<int> restore(PreparedBackup backup) async {
    restored.add(backup);
    return 2;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PreparedBackup backup;
  late _Actions actions;

  setUpAll(() async {
    backup = await ExportService().prepareFromJsonString('''
      {"version":2,"exported_at":"2026-01-23T15:30:00",
       "workouts":[{"notes":"private notes"},{}],
       "record_counts":{"workouts":999}}
    ''');
  });

  Future<void> open(WidgetTester tester, {String language = 'en'}) async {
    actions = _Actions();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: BackupFlows(context, actions: actions).importBackup,
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.attach_file));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  testWidgets('shows only actual counts and date, cancel leaves data alone', (
    tester,
  ) async {
    await open(tester, language: 'pt');
    actions.preparation.complete(backup);
    await tester.pumpAndSettle();
    expect(find.text('Prévia do backup'), findsOneWidget);
    expect(find.textContaining('23 de jan. de 2026'), findsOneWidget);
    expect(find.text('Treinos'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
    expect(find.textContaining('private'), findsNothing);
    expect(find.textContaining('999'), findsNothing);
    expect(actions.restored, isEmpty);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(actions.restored, isEmpty);
  });

  testWidgets('cancelling during preparation ignores a late result', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Replace data'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    actions.preparation.complete(backup);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(actions.restored, isEmpty);
  });

  testWidgets('invalid data offers no restore and exposes no parser excerpt', (
    tester,
  ) async {
    await open(tester);
    actions.preparation.completeError(const FormatException('private notes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Invalid or incomplete backup'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    expect(find.text('Replace data'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(actions.restored, isEmpty);
  });

  testWidgets('compact preview handles a missing export date and system back', (
    tester,
  ) async {
    final legacy = await tester.runAsync(
      () =>
          ExportService().prepareFromJsonString('{"version":2,"settings":[]}'),
    );
    await open(tester);
    tester.view.physicalSize = const Size(320, 520);
    actions.preparation.complete(legacy);
    await tester.pumpAndSettle();
    expect(find.text('Export date unavailable'), findsOneWidget);
    expect(find.text('Replace data').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(actions.restored, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('confirmation restores exactly the previewed snapshot once', (
    tester,
  ) async {
    await open(tester);
    actions.preparation.complete(backup);
    await tester.pumpAndSettle();
    expect(find.textContaining('Jan 23, 2026'), findsOneWidget);
    expect(find.textContaining('cannot be undone'), findsOneWidget);
    expect(actions.restored, isEmpty);
    await tester.tap(find.text('Replace data'));
    await tester.pumpAndSettle();
    expect(actions.restored, [backup]);
    expect(find.textContaining('2 records imported'), findsOneWidget);
  });
}
