import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/repositories/export_import_repository.dart';
import 'package:workout_notes/services/export_service.dart';

import 'support/test_db.dart';

void main() {
  late Database database;
  late Directory backupsDirectory;
  late ExportService service;

  setUpAll(initSqfliteFfiForTests);

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'accent_color': 123,
      'app_locale': 'pt',
      'run_permission_onboarding_seen': true,
    });
    backupsDirectory = await Directory.systemTemp.createTemp(
      'workout_notes_export_test_',
    );
    database = await openTestDb();
    await database.insert('app_settings', {
      'key': 'current',
      'value': 'unchanged',
    });
    service = ExportService(
      exportRepo: ExportImportRepository(
        databaseProvider: () async => database,
      ),
      backupsDirectoryProvider: () async => backupsDirectory,
    );
  });

  tearDown(() async {
    await database.close();
    await backupsDirectory.delete(recursive: true);
  });

  Future<void> expectInvalidAndUnchanged(Future<int> Function() restore) async {
    await expectLater(restore, throwsA(isA<FormatException>()));
    expect(await database.query('app_settings'), [
      {'key': 'current', 'value': 'unchanged'},
    ]);
  }

  test('preview counts plans and logs without their component rows', () async {
    final backup = await service.prepareFromJsonString('''
      {"version":14,"exported_at":"unknown",
       "periodization_plans":[{}],"run_plans":[{},{}],
       "run_plan_workouts":[{},{}],"run_activities":[{}],
       "meal_logs":[{},{}],"meal_log_items":[{},{},{}],
       "sleep_entries":[{}],"sleep_monitor_sessions":[{},{}]}
    ''');

    expect(backup.preview.exportedAt, isNull);
    expect(backup.preview.plans, 3);
    expect(backup.preview.runs, 1);
    expect(backup.preview.meals, 2);
    expect(backup.preview.sleepEntries, 1);
    expect(backup.preview.medications, 0);
  });

  test('a mismatched manifest cannot reach confirmation', () async {
    final backup = _validBackup()..['workouts'] = [{}];
    await expectLater(
      service.prepareFromBytes(_bytes(backup)),
      throwsFormatException,
    );
    expect(await _settings(database), {'current': 'unchanged'});
  });

  test('restores a valid backup from bytes', () async {
    final count = await service.restoreFromBytes(_bytes(_validBackup()));

    expect(count, 1 + _sleepDefaultSettingCount);
    expect(await _settings(database), {
      'restored': 'yes',
      ..._sleepDefaultSettings,
    });
  });

  test(
    'exports valid JSON using UTF-8 bytes in the current backup format',
    () async {
      final bytes = await service.exportBackupBytes();
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;

      expect(data['version'], ExportImportRepository.currentBackupVersion);
      expect(data['settings'], [
        {'key': 'current', 'value': 'unchanged'},
      ]);
      expect(data['sleep_monitor_sessions'], isEmpty);
      // Raw diagnostics and rebuildable caches are never exported.
      expect(data, isNot(contains('sleep_monitor_segments')));
      expect(data, isNot(contains('sleep_stage_epochs')));
      expect(data, isNot(contains('ai_chat_threads')));
      expect(data, isNot(contains('ai_chat_messages')));
      expect(data, isNot(contains('ai_proposals')));
      expect(data, isNot(contains('ai_memories')));
      expect(data, isNot(contains('ai_chat_thread_summaries')));
      expect(data['preferences'], {'accent_color': 123, 'app_locale': 'pt'});
      expect(
        data['preferences'],
        isNot(contains('run_permission_onboarding_seen')),
      );
    },
  );

  test('exports AI provider choices without the fetched model cache', () async {
    SharedPreferences.setMockInitialValues({
      'ai_providers_v1': jsonEncode([
        {
          'id': 'provider-1',
          'name': 'Local',
          'baseUrl': 'http://localhost:1234/v1',
          'availableModels': ['cached-model'],
          'selectedModel': 'selected-model',
          'reasoningEffortByModel': {'selected-model': 'high'},
          'createdAt': '2026-08-29T08:00:00.000Z',
        },
      ]),
    });
    final exportService = ExportService(
      exportRepo: ExportImportRepository(
        databaseProvider: () async => database,
      ),
    );

    final data =
        jsonDecode(utf8.decode(await exportService.exportBackupBytes()))
            as Map<String, dynamic>;
    final providerJson =
        (data['preferences'] as Map<String, dynamic>)['ai_providers_v1']
            as String;
    final provider = (jsonDecode(providerJson) as List).single as Map;

    expect(provider['selectedModel'], 'selected-model');
    expect(provider['reasoningEffortByModel'], {'selected-model': 'high'});
    expect(provider['availableModels'], isEmpty);
  });

  test('restores portable preferences and removes stale choices', () async {
    final backup = _validBackup();
    backup['preferences'] = <String, Object>{
      'accent_color': 456,
      'app_locale': 'en',
      'section_plan_enabled': false,
    };
    backup['preference_count'] = 3;

    await service.restoreFromBytes(_bytes(backup));

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getInt('accent_color'), 456);
    expect(preferences.getString('app_locale'), 'en');
    expect(preferences.getBool('section_plan_enabled'), isFalse);
    expect(preferences.containsKey('theme_mode'), isFalse);
  });

  test('rolls preferences back when the database restore fails', () async {
    final backup = _validBackup();
    backup['categories'] = [
      {'id': 'bad-category', 'unknown_column': 'invalid'},
    ];
    (backup['record_counts'] as Map<String, dynamic>)['categories'] = 1;
    backup['preferences'] = <String, Object>{'accent_color': 999};
    backup['preference_count'] = 1;

    await expectLater(
      () => service.restoreFromBytes(_bytes(backup)),
      throwsA(anything),
    );

    expect(await database.query('app_settings'), [
      {'key': 'current', 'value': 'unchanged'},
    ]);
    expect((await SharedPreferences.getInstance()).getInt('accent_color'), 123);
  });

  test('passes bytes to the save picker and handles cancellation', () async {
    Uint8List? receivedBytes;
    String? receivedFileName;
    String? receivedDialogTitle;
    final saveService = ExportService(
      exportRepo: ExportImportRepository(
        databaseProvider: () async => database,
      ),
      saveFile:
          ({required dialogTitle, required fileName, required bytes}) async {
            receivedDialogTitle = dialogTitle;
            receivedFileName = fileName;
            receivedBytes = bytes;
            return null;
          },
    );

    final selectedPath = await saveService.saveJsonBackup(
      dialogTitle: 'Salvar backup JSON',
    );

    expect(selectedPath, isNull);
    expect(receivedDialogTitle, 'Salvar backup JSON');
    expect(
      receivedFileName,
      matches(RegExp(r'^backup_\d{4}-\d{2}-\d{2}_\d{6}\.json$')),
    );
    expect(
      jsonDecode(utf8.decode(receivedBytes!)),
      isA<Map<String, dynamic>>(),
    );
  });

  test(
    'keeps the existing share flow and shares the generated JSON file',
    () async {
      String? sharedPath;
      String? sharedText;
      final sharingService = ExportService(
        exportRepo: ExportImportRepository(
          databaseProvider: () async => database,
        ),
        backupsDirectoryProvider: () async => backupsDirectory,
        shareFile: (file, text) async {
          sharedPath = file.path;
          sharedText = text;
        },
      );

      final exportedPath = await sharingService.shareJsonBackup();

      expect(sharedPath, exportedPath);
      expect(sharedText, 'Workout Notes - Backup');
      expect(
        jsonDecode(await File(exportedPath).readAsString()),
        isA<Map<String, dynamic>>(),
      );
    },
  );

  test('rejects invalid JSON without changing current data', () async {
    await expectInvalidAndUnchanged(
      () => service.restoreFromBytes(
        Uint8List.fromList(utf8.encode('{invalid json')),
      ),
    );
  });

  test(
    'rejects JSON that is not an object without changing current data',
    () async {
      await expectInvalidAndUnchanged(
        () => service.restoreFromBytes(_bytes([1, 2, 3])),
      );
    },
  );

  test(
    'rejects a backup without version without changing current data',
    () async {
      final backup = _validBackup()..remove('version');

      await expectInvalidAndUnchanged(
        () => service.restoreFromBytes(_bytes(backup)),
      );
    },
  );

  test(
    'rejects an incomplete current backup without changing current data',
    () async {
      final backup = _validBackup()..remove('workouts');

      await expectInvalidAndUnchanged(
        () => service.restoreFromBytes(_bytes(backup)),
      );
    },
  );

  test(
    'rejects an incompatible backup version without changing current data',
    () async {
      final backup = _validBackup()..['version'] = 999;

      await expectInvalidAndUnchanged(
        () => service.restoreFromBytes(_bytes(backup)),
      );
    },
  );

  test(
    'a version number without any backup collection cannot wipe data',
    () async {
      await expectInvalidAndUnchanged(
        () => service.restoreFromJsonString('{"version":2,"unrelated":[]}'),
      );
    },
  );

  test('an empty legacy collection is still a valid backup', () async {
    await service.restoreFromJsonString('{"version":2,"workouts":[]}');
    expect(await _settings(database), _sleepDefaultSettings);
  });

  test('accepts a version 2 backup without sleep records', () async {
    final backup = _validBackup()
      ..['version'] = ExportImportRepository.minimumSupportedBackupVersion
      ..remove('sleep_entries');

    final count = await service.restoreFromBytes(_bytes(backup));

    expect(count, 1 + _sleepDefaultSettingCount);
    expect(await database.query('sleep_entries'), isEmpty);
  });

  test('accepts a version 3 backup without monitoring records', () async {
    final backup = _validBackup()
      ..['version'] = 3
      ..remove('sleep_monitor_sessions');

    final count = await service.restoreFromBytes(_bytes(backup));

    expect(count, 1 + _sleepDefaultSettingCount);
    expect(await database.query('sleep_monitor_sessions'), isEmpty);
  });

  test('restores the alarm time from a version 5 backup', () async {
    final backup = _validBackup();
    backup['sleep_monitor_sessions'] = [
      _session('night-1', alarmAt: '2026-08-01T10:00:00.000Z'),
    ];
    (backup['record_counts']
            as Map<String, dynamic>)['sleep_monitor_sessions'] =
        1;

    await service.restoreFromBytes(_bytes(backup));

    expect(
      await database.query(
        'sleep_monitor_sessions',
        columns: ['id', 'alarm_at', 'monitor_mode'],
      ),
      [
        {
          'id': 'night-1',
          'alarm_at': '2026-08-01T10:00:00.000Z',
          'monitor_mode': 'alarm_without_mission',
        },
      ],
    );
  });

  test('accepts a version 16 backup without plan adaptations', () async {
    final backup = _validBackup()..['version'] = 16;
    backup.remove('run_plan_adaptations');
    (backup['record_counts'] as Map<String, dynamic>).remove(
      'run_plan_adaptations',
    );

    final count = await service.restoreFromBytes(_bytes(backup));

    expect(count, 1 + _sleepDefaultSettingCount);
    expect((await _settings(database))['restored'], 'yes');
  });

  test(
    'rejects a current backup without plan adaptations without changing data',
    () async {
      final backup = _validBackup()..remove('run_plan_adaptations');

      await expectInvalidAndUnchanged(
        () => service.restoreFromBytes(_bytes(backup)),
      );
    },
  );

  test('accepts a version 4 session without alarm time', () async {
    final backup = _validBackup()..['version'] = 4;
    backup['sleep_monitor_sessions'] = [_session('night-legacy')];

    await service.restoreFromBytes(_bytes(backup));

    expect(
      await database.query(
        'sleep_monitor_sessions',
        columns: ['id', 'alarm_at', 'monitor_mode'],
      ),
      [
        {
          'id': 'night-legacy',
          'alarm_at': null,
          'monitor_mode': 'monitoring_only',
        },
      ],
    );
  });
}

/// Default sleep-mission settings a restore adds when the backup has none.
const _sleepDefaultSettings = <String, String>{
  'sleep_mission_enabled': 'false',
  'sleep_mission_type': 'barcode',
  'sleep_mission_barcode_hash': '',
  'sleep_mission_barcode_salt': '',
  'sleep_mission_barcode_format': '',
  'sleep_mission_registered_at': '',
  'sleep_monitor_default_mode': 'alarm_without_mission',
};
final _sleepDefaultSettingCount = _sleepDefaultSettings.length;

Future<Map<String, Object?>> _settings(Database database) async => {
  for (final row in await database.query('app_settings'))
    row['key'] as String: row['value'],
};

Map<String, Object?> _session(String id, {String? alarmAt}) => {
  'id': id,
  'status': 'completed',
  'started_at': '2026-08-01T00:00:00.000Z',
  'utc_offset_start_minutes': 0,
  'algorithm_version': 'test',
  'created_at': '2026-08-01T00:00:00.000Z',
  'alarm_at': alarmAt,
};

Uint8List _bytes(Object data) =>
    Uint8List.fromList(utf8.encode(jsonEncode(data)));

Map<String, dynamic> _validBackup() {
  final backup = <String, dynamic>{
    'backup_type': ExportImportRepository.backupType,
    'version': ExportImportRepository.currentBackupVersion,
    for (final key in ExportImportRepository.currentCollectionKeys)
      key: <Map<String, dynamic>>[],
    'preferences': <String, Object>{},
    'preference_count': 0,
    'media_files': <Map<String, dynamic>>[],
    'media_count': 0,
  };
  backup['settings'] = [
    {'key': 'restored', 'value': 'yes'},
  ];
  backup['record_counts'] = {
    for (final key in ExportImportRepository.currentCollectionKeys)
      key: (backup[key] as List).length,
  };
  return backup;
}
