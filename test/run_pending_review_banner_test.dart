import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/services/run_tracking_service.dart';
import 'package:workout_notes/widgets/run/run_pending_review_banner.dart';

import 'support/test_app.dart';
import 'support/test_db.dart';

Widget _app(Widget child) => TestApp.pt(Scaffold(body: child));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<Map<String, dynamic>> pending;
  late List<String> deleted;

  final spool = <String, dynamic>{
    'activity': <String, dynamic>{
      'id': 'lost-run',
      'status': 'pending_review',
      'started_at': '2026-08-25T10:00:00.000',
      'ended_at': '2026-08-25T10:30:00.000',
      'duration_seconds': 1800,
      'moving_time_seconds': 1750,
      'distance_meters': 5000.0,
    },
    'points': <Map<String, dynamic>>[],
  };

  setUp(() async {
    pending = [
      {'id': 'lost-run', 'status': 'pending_review'},
    ];
    deleted = [];
    messenger.setMockMethodCallHandler(RunTrackingService.methods, (
      call,
    ) async {
      switch (call.method) {
        case 'listPendingSpools':
          return pending;
        case 'readSpool':
          return spool;
        case 'deleteSpool':
          deleted.add(call.arguments as String);
          pending.removeWhere((row) => row['id'] == call.arguments);
          return true;
      }
      return true;
    });
    await installTestDb();
  });

  tearDown(() async {
    await uninstallTestDb();
    messenger.setMockMethodCallHandler(RunTrackingService.methods, null);
  });

  testWidgets('offers to review or discard a run that was never saved', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const RunPendingReviewBanner()));
    await tester.pumpAndSettle();

    expect(find.text('Você tem uma corrida não salva'), findsOneWidget);
    expect(find.text('Revisar'), findsOneWidget);
    expect(find.text('Descartar'), findsOneWidget);
  }, variant: android);

  testWidgets('discarding asks first and removes the native spool', (
    tester,
  ) async {
    var changed = 0;
    await tester.pumpWidget(
      _app(RunPendingReviewBanner(onChanged: () => changed++)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(find.text('Descartar esta corrida?'), findsOneWidget);

    // Cancelling keeps everything.
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);
    expect(find.text('Você tem uma corrida não salva'), findsOneWidget);

    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Descartar'));
    await tester.pumpAndSettle();

    expect(deleted, ['lost-run']);
    expect(changed, 1);
    expect(find.text('Você tem uma corrida não salva'), findsNothing);
  }, variant: android);

  testWidgets('refreshToken re-reads the pending list', (tester) async {
    pending = [];
    var token = 0;
    late StateSetter update;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return RunPendingReviewBanner(refreshToken: token);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Você tem uma corrida não salva'), findsNothing);

    pending = [
      {'id': 'lost-run', 'status': 'pending_review'},
    ];
    update(() => token++);
    await tester.pumpAndSettle();
    expect(find.text('Você tem uma corrida não salva'), findsOneWidget);
  }, variant: android);
}
