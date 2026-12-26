import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/l10n/l10n_exercises.dart';
import 'package:workout_notes/repositories/export_import_repository.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/services/ai_service.dart';
import 'package:workout_notes/services/backup_exception.dart';
import 'package:workout_notes/services/backup_media_service.dart';
import 'package:workout_notes/utils/app_number_format.dart';
import 'package:workout_notes/utils/csv_writer.dart';

typedef SaveFileCallback =
    Future<String?> Function({
      required String dialogTitle,
      required String fileName,
      required Uint8List bytes,
    });

typedef ShareFileCallback = Future<void> Function(XFile file, String text);

/// Information about a local backup file.
class BackupFileInfo {
  final String path;
  final String name;
  final DateTime createdAt;
  final int sizeBytes;

  BackupFileInfo({
    required this.path,
    required this.name,
    required this.createdAt,
    required this.sizeBytes,
  });

  String get sizeFormatted {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${AppNumberFormat.decimal(sizeBytes / 1024, 1)} KB';
    }
    return '${AppNumberFormat.decimal(sizeBytes / (1024 * 1024), 1)} MB';
  }
}

/// Only aggregate information leaves the service for the confirmation dialog.
/// Count actual top-level records, never the supplied manifest or child rows.
typedef BackupPreview = ({
  DateTime? exportedAt,
  int workouts,
  int runs,
  int routines,
  int plans,
  int goals,
  int meals,
  int sleepEntries,
  int measurements,
  int photos,
  int alarms,
  int medications,
});

BackupPreview _previewOf(Map<String, dynamic> data) {
  final timestamp = data['exported_at'];
  int count(String key) {
    final rows = data[key];
    return rows is List ? rows.length : 0;
  }

  return (
    exportedAt: timestamp is String
        ? DateTime.tryParse(timestamp)?.toLocal()
        : null,
    workouts: count('workouts'),
    runs: count('run_activities'),
    routines: count('routines'),
    plans: count('periodization_plans') + count('run_plans'),
    goals: count('user_goals'),
    meals: count('meal_logs'),
    sleepEntries: count('sleep_entries'),
    measurements: count('body_measurements'),
    photos: count('media_files'),
    alarms: count('traditional_alarms'),
    medications: count('medications'),
  );
}

/// The exact snapshot checked for the preview. No second read of a possibly
/// changed file, and no writes until the caller explicitly restores it.
class PreparedBackup {
  PreparedBackup._(this._data, this._materialize) : preview = _previewOf(_data);

  final BackupPreview preview;
  final Map<String, dynamic> _data;
  final Future<Directory?> Function() _materialize;
}

class ExportService {
  final _workoutRepo = DatabaseHelper.instance.workoutRepo;
  final ExportImportRepository _exportRepo;
  final SaveFileCallback _saveFile;
  final ShareFileCallback _shareFile;
  final BackupMediaService _backupMedia;
  final Future<SharedPreferences> Function() _preferencesProvider;
  final Future<Directory> Function()? backupsDirectoryProvider;
  final Future<Directory> Function()? temporaryDirectoryProvider;
  final Future<void> Function(String key) _deleteSecret;

  ExportService({
    ExportImportRepository? exportRepo,
    SaveFileCallback? saveFile,
    ShareFileCallback? shareFile,
    BackupMediaService? backupMedia,
    Future<SharedPreferences> Function()? preferencesProvider,
    this.backupsDirectoryProvider,
    this.temporaryDirectoryProvider,
    Future<void> Function(String key)? deleteSecret,
  }) : _deleteSecret =
           deleteSecret ??
           ((key) => const FlutterSecureStorage().delete(key: key)),
       _exportRepo = exportRepo ?? DatabaseHelper.instance.exportImportRepo,
       _saveFile = saveFile ?? _saveFileWithPicker,
       _shareFile = shareFile ?? _shareFileWithSheet,
       _backupMedia = backupMedia ?? BackupMediaService(),
       _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  static const _backupFolderName = 'WorkoutNotes';
  static const _portablePreferenceKeys = <String>[
    'accent_color',
    'theme_mode',
    'app_locale',
    'section_plan_enabled',
    'ai_providers_v1',
    'ai_active_provider_id_v1',
    'ai_system_prompt_v1',
    'ai_context_mode_v1',
    'ai_response_style_v1',
    'ai_show_message_timestamps_v1',
    'ai_auto_expand_tool_details_v1',
  ];

  // ===================================================================
  // Backups directory
  // ===================================================================

  /// Returns the directory for saving/reading backup files.
  ///
  /// On Android, tries the public Downloads folder first so the user
  /// can easily find the files. Falls back to the app's documents
  /// directory if Downloads is not accessible (Android 11+ scoped
  /// storage).
  Future<Directory> getBackupsDirectory() async {
    final provider = backupsDirectoryProvider;
    if (provider != null) {
      return provider();
    }

    // Try public Downloads (Android 10-)
    try {
      final dirs = await getExternalStorageDirectories(
        type: StorageDirectory.downloads,
      );
      if (dirs != null && dirs.isNotEmpty) {
        final dir = Directory('${dirs.first.path}/$_backupFolderName');
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      }
    } catch (_) {
      // Public Downloads is unavailable: fall back to app documents.
    }

    // Fallback: app's documents
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/$_backupFolderName');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Human-readable path description to show the user.
  Future<String> getBackupsPathDescription(AppLocalizations loc) async {
    try {
      return (await getBackupsDirectory()).path;
    } catch (_) {
      return loc.settingsBackupPathUnavailable;
    }
  }

  /// Lists `.json` files from the backups directory, newest first.
  Future<List<BackupFileInfo>> listLocalBackups() async {
    try {
      final dir = await getBackupsDirectory();
      final files = <BackupFileInfo>[];
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.json')) {
          final stat = await entity.stat();
          files.add(
            BackupFileInfo(
              path: entity.path,
              name: entity.uri.pathSegments.last,
              createdAt: stat.modified,
              sizeBytes: stat.size,
            ),
          );
        }
      }
      files.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return files;
    } catch (_) {
      return [];
    }
  }

  // ===================================================================
  // JSON Backup – Export
  // ===================================================================

  /// Serializes the current backup format as compact UTF-8 JSON, handing the
  /// output to [write] in chunks.
  ///
  /// The database and preferences are encoded in one background pass; each
  /// photo is then read, encoded and written on its own, so only one encoded
  /// image exists at a time. The result is a single JSON object with the same
  /// structure as older backups (`media_files` simply comes last).
  Future<void> _writeBackup(
    Future<void> Function(List<int> chunk) write,
  ) async {
    final data = await _exportRepo.exportAllData();
    final preferences = await _exportPortablePreferences();
    data['preferences'] = preferences;
    data['preference_count'] = preferences.length;
    final media = await _backupMedia.collectPortableMedia(data);
    // Everything except the photos, without the closing brace.
    await write(await compute(_encodeBackupHead, data));
    await write(utf8.encode(',"media_files":['));
    for (var i = 0; i < media.length; i++) {
      if (i > 0) await write(const [0x2C]); // ,
      await write(await _backupMedia.encodeMediaEntry(media[i]));
    }
    await write(utf8.encode(']}'));
  }

  /// Streams the backup into [file] (chunk by chunk, waiting for the disk), so
  /// the whole backup, photos included, never sits in memory. A failure
  /// removes the partial file.
  Future<void> _streamBackupToFile(File file) async {
    final sink = file.openWrite();
    try {
      await _writeBackup((chunk) {
        sink.add(chunk);
        // Wait for the disk so queued chunks never pile up in memory.
        return sink.flush();
      });
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {
        // The original error is rethrown below.
      }
      await _deleteQuietly(file);
      rethrow;
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('Could not delete ${file.path}: $error');
    }
  }

  Future<Directory> _temporaryDirectory() async {
    final provider = temporaryDirectoryProvider;
    if (provider != null) return provider();
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      // No path_provider / platform binding (unit tests on the desktop VM).
      return Directory.systemTemp;
    }
  }

  /// Generates the current backup format as UTF-8 JSON bytes.
  ///
  /// The backup is streamed to a temporary file first and read back once, so
  /// the peak is the final byte array instead of the chunks plus a
  /// concatenated copy.
  Future<Uint8List> exportBackupBytes() async {
    final dir = await _temporaryDirectory();
    final temp = File(
      '${dir.path}/workout_notes_backup_${DateTime.now().microsecondsSinceEpoch}.json.tmp',
    );
    await _streamBackupToFile(temp);
    try {
      return await temp.readAsBytes();
    } finally {
      await _deleteQuietly(temp);
    }
  }

  /// Exports all data to JSON and returns the file path.
  ///
  /// The backup is streamed to a temporary file that is renamed on success, so
  /// a failed export never leaves a truncated `.json` behind.
  Future<String> exportToJson() async {
    final dir = await getBackupsDirectory();
    final dateStr = DateFormat('yyyy-MM-dd_HHmmss').format(DateTime.now());
    final path = '${dir.path}/workout_notes_backup_$dateStr.json';
    final partial = File('$path.part');
    await _streamBackupToFile(partial);
    try {
      await partial.rename(path);
    } catch (_) {
      await _deleteQuietly(partial);
      rethrow;
    }
    return path;
  }

  /// Saves backup and opens share sheet. The file is also kept
  /// locally in the backups directory.
  Future<String> shareJsonBackup() async {
    final path = await exportToJson();
    final xfile = XFile(path, mimeType: 'application/json');
    await _shareFile(xfile, 'Workout Notes - Backup');
    return path;
  }

  /// Opens the native save dialog with the backup bytes.
  ///
  /// The backup is built in a temporary file; only the final read hands the
  /// bytes to the picker, whose API takes a byte array.
  ///
  /// Returns the selected path, or `null` when the user cancels.
  Future<String?> saveJsonBackup({required String dialogTitle}) async {
    final bytes = await exportBackupBytes();
    final dateStr = DateFormat('yyyy-MM-dd_HHmmss').format(DateTime.now());
    return _saveFile(
      dialogTitle: dialogTitle,
      fileName: 'backup_$dateStr.json',
      bytes: bytes,
    );
  }

  static Future<String?> _saveFileWithPicker({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final uri = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      mimeType: 'application/json',
      bytes: bytes,
    );
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
  }

  static Future<void> _shareFileWithSheet(XFile file, String text) async {
    await SharePlus.instance.share(ShareParams(files: [file], text: text));
  }

  // ===================================================================
  // JSON Backup – Import (restore)
  // ===================================================================

  /// Restores all data from a JSON backup file.
  Future<int> restoreFromFile(String filePath) async =>
      restorePrepared(await prepareFromFile(filePath));

  Future<PreparedBackup> prepareFromFile(String filePath) async {
    if (!await File(filePath).exists()) {
      throw BackupFormatException(
        BackupErrorCode.fileNotFound,
        'Backup file not found: $filePath',
        args: [filePath],
      );
    }
    // The file is streamed and parsed in the background isolate, so neither
    // its bytes nor its text ever exist on the UI isolate.
    return _prepareDecoded(await compute(_decodeBackupFile, filePath));
  }

  /// Restores all data from a raw JSON string (pasted by the user).
  Future<int> restoreFromJsonString(String jsonString) async =>
      restorePrepared(await prepareFromJsonString(jsonString));

  Future<PreparedBackup> prepareFromJsonString(String jsonString) async =>
      _prepareDecoded(await compute(_decodeBackupString, jsonString));

  /// Restores all data from the bytes returned by a file picker.
  Future<int> restoreFromBytes(Uint8List bytes) async =>
      restorePrepared(await prepareFromBytes(bytes));

  Future<PreparedBackup> prepareFromBytes(Uint8List bytes) async =>
      _prepareDecoded(await compute(_decodeBackupBytes, bytes));

  PreparedBackup _prepareDecoded(Object? data) {
    if (data is! Map<String, dynamic>) {
      throw const BackupFormatException(
        BackupErrorCode.invalidFormat,
        'Invalid format: expected a JSON object with the backup data.',
      );
    }
    if (!data.containsKey('version')) {
      throw const BackupFormatException(
        BackupErrorCode.missingVersion,
        'Invalid backup file: version field is missing.',
      );
    }
    final version = data['version'];
    if (version is! int ||
        version < ExportImportRepository.minimumSupportedBackupVersion ||
        version > ExportImportRepository.currentBackupVersion) {
      throw BackupFormatException(
        BackupErrorCode.incompatibleVersion,
        'Incompatible backup version: $version. '
        'Expected version: ${ExportImportRepository.currentBackupVersion}.',
        args: [version ?? 'null', ExportImportRepository.currentBackupVersion],
      );
    }
    ExportImportRepository.validateBackup(data);
    _validatePortableEnvelope(data);
    return PreparedBackup._(data, _backupMedia.prepareRestore(data));
  }

  Future<int> restorePrepared(PreparedBackup backup) async {
    final data = backup._data;

    final previousPreferences = await _readPortablePreferences(
      stripAiModelCache: false,
    );
    final untrustedTokenIds = _untrustedAiTokenIds(
      previous: previousPreferences['ai_providers_v1'],
      restored: data['preferences'] is Map
          ? (data['preferences'] as Map)['ai_providers_v1']
          : null,
    );
    final restoreDirectory = await backup._materialize();
    var preferencesChanged = false;
    try {
      if (data['preferences'] is Map) {
        preferencesChanged = true;
        await _restorePortablePreferences(data);
      }
      final count = await _exportRepo.restoreFromBackup(data);
      await _backupMedia.commitRestore(restoreDirectory);
      // Only once the restore is committed, so a failed one keeps the user's
      // tokens (the preferences are rolled back below).
      await _forgetAiTokens(untrustedTokenIds);
      return count;
    } catch (_) {
      if (preferencesChanged) {
        try {
          await _replacePortablePreferences(previousPreferences);
        } catch (_) {
          // Best-effort rollback; the original restore error is rethrown.
        }
      }
      await _backupMedia.discardRestore(restoreDirectory);
      rethrow;
    }
  }

  Future<Map<String, Object>> _exportPortablePreferences() async {
    return _readPortablePreferences(stripAiModelCache: true);
  }

  Future<Map<String, Object>> _readPortablePreferences({
    required bool stripAiModelCache,
  }) async {
    final preferences = await _preferencesProvider();
    final result = <String, Object>{};
    for (final key in _portablePreferenceKeys) {
      final value = preferences.get(key);
      if (value == null) continue;
      if (stripAiModelCache && key == 'ai_providers_v1' && value is String) {
        result[key] = _withoutAiModelCache(value);
      } else if (value is String || value is bool || value is int) {
        result[key] = value;
      }
    }
    return result;
  }

  Future<void> _restorePortablePreferences(Map<String, dynamic> data) async {
    final raw = data['preferences'];
    if (raw is! Map) return;
    await _replacePortablePreferences(raw);
  }

  Future<void> _replacePortablePreferences(Map raw) async {
    final preferences = await _preferencesProvider();
    for (final key in _portablePreferenceKeys) {
      if (!raw.containsKey(key)) {
        await preferences.remove(key);
        continue;
      }
      final value = raw[key];
      if (value is String) {
        await preferences.setString(key, value);
      } else if (value is bool) {
        await preferences.setBool(key, value);
      } else if (value is int) {
        await preferences.setInt(key, value);
      }
    }
  }

  static void _validatePortableEnvelope(Map<String, dynamic> data) {
    if (data['version'] != ExportImportRepository.currentBackupVersion) return;
    final preferences = data['preferences'];
    if (preferences is! Map ||
        data['preference_count'] is! int ||
        data['preference_count'] != preferences.length) {
      throw const FormatException('Backup preferences are incomplete.');
    }
    for (final entry in preferences.entries) {
      if (!_portablePreferenceKeys.contains(entry.key) ||
          (entry.value is! String &&
              entry.value is! bool &&
              entry.value is! int)) {
        throw const FormatException('Invalid backup preference.');
      }
    }
    if (data['media_files'] is! List || data['media_count'] is! int) {
      throw const FormatException('Backup media manifest is missing.');
    }
  }

  /// Ids of restored AI providers whose locally stored token must not be
  /// kept. Tokens live in secure storage under `ai_token:<id>` and are not in
  /// backups, so a backup that reuses a local provider id with another base
  /// URL (or an id that never existed here) would otherwise make the app send
  /// the local secret to that URL. A provider that keeps its id *and* its URL
  /// keeps its token.
  static List<String> _untrustedAiTokenIds({
    required Object? previous,
    required Object? restored,
  }) {
    final restoredProviders = _providerBaseUrls(restored);
    final previousProviders = _providerBaseUrls(previous);
    return [
      for (final entry in restoredProviders.entries)
        if (!_sameBaseUrl(previousProviders[entry.key], entry.value)) entry.key,
    ];
  }

  /// Provider id -> base URL from the `ai_providers_v1` JSON string.
  static Map<String, String?> _providerBaseUrls(Object? raw) {
    if (raw is! String || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const {};
      return {
        for (final provider in decoded)
          if (provider is Map && provider['id'] is String)
            provider['id'] as String: provider['baseUrl'] as String?,
      };
    } catch (_) {
      return const {};
    }
  }

  static bool _sameBaseUrl(String? local, String? restored) {
    if (local == null || restored == null) return false;
    return AiService.normalizeBaseUri(local) ==
        AiService.normalizeBaseUri(restored);
  }

  Future<void> _forgetAiTokens(List<String> providerIds) async {
    for (final id in providerIds) {
      try {
        await _deleteSecret('ai_token:$id');
      } catch (error) {
        debugPrint(
          'Removing the token of a restored AI provider failed: '
          '${error.runtimeType}',
        );
      }
    }
  }

  static String _withoutAiModelCache(String raw) {
    try {
      final providers = jsonDecode(raw);
      if (providers is! List) return raw;
      return jsonEncode(
        providers
            .map((provider) {
              if (provider is! Map) return provider;
              return {
                ...Map<String, dynamic>.from(provider),
                'availableModels': [],
              };
            })
            .toList(growable: false),
      );
    } catch (_) {
      return raw;
    }
  }

  // ===================================================================
  // Nutrition CSV export
  // ===================================================================

  final NutritionRepository _nutritionRepo =
      DatabaseHelper.instance.nutritionRepo;

  /// Writes the meal log history to a CSV file in the temp directory
  /// and returns the path.
  Future<String> exportNutritionCsv({
    DateTime? startDate,
    DateTime? endDate,
    required AppLocalizations loc,
  }) async {
    final rows = await _nutritionRepo.exportRows(
      startDate: startDate,
      endDate: endDate,
    );
    final mealHeader = _mealHeader(loc);
    final csvRows = <List<String>>[
      <String>[
        loc.exportNutritionHeaderDate,
        loc.exportNutritionHeaderMeal,
        loc.exportNutritionHeaderFood,
        loc.exportNutritionHeaderBrand,
        loc.exportNutritionHeaderQuantity,
        loc.exportNutritionHeaderUnit,
        loc.exportNutritionHeaderCalories,
        loc.exportNutritionHeaderProtein,
        loc.exportNutritionHeaderCarbs,
        loc.exportNutritionHeaderFat,
        loc.exportNutritionHeaderSaturatedFat,
        loc.exportNutritionHeaderMonounsaturatedFat,
        loc.exportNutritionHeaderPolyunsaturatedFat,
        loc.exportNutritionHeaderTransFat,
        loc.exportNutritionHeaderFiber,
        loc.exportNutritionHeaderSugars,
        loc.exportNutritionHeaderSodium,
        loc.exportNutritionHeaderPotassium,
        loc.exportNutritionHeaderCalcium,
        loc.exportNutritionHeaderIron,
        loc.exportNutritionHeaderMagnesium,
        loc.exportNutritionHeaderZinc,
        loc.exportNutritionHeaderVitaminA,
        loc.exportNutritionHeaderVitaminC,
        loc.exportNutritionHeaderVitaminD,
        loc.exportNutritionHeaderVitaminB12,
        loc.exportNutritionHeaderSource,
        loc.exportNutritionHeaderEstimated,
      ],
    ];
    for (final row in rows) {
      final values = row.values;
      csvRows.add(<String>[
        row.date,
        _mealLabel(row.mealName, row.mealType, mealHeader),
        row.food,
        row.brand ?? '',
        _formatQuantity(row.quantity),
        row.unit,
        _formatNumber(values.calories, 1),
        _formatNumber(values.proteinG, 2),
        _formatNumber(values.carbsG, 2),
        _formatNumber(values.fatG, 2),
        _formatNumber(values.saturatedFatG, 2),
        _formatNumber(values.monounsaturatedFatG, 2),
        _formatNumber(values.polyunsaturatedFatG, 2),
        _formatNumber(values.transFatG, 2),
        _formatNumber(values.fiberG, 2),
        _formatNumber(values.sugarsG, 2),
        _formatNumber(values.sodiumMg, 1),
        _formatNumber(values.potassiumMg, 1),
        _formatNumber(values.calciumMg, 1),
        _formatNumber(values.ironMg, 2),
        _formatNumber(values.magnesiumMg, 1),
        _formatNumber(values.zincMg, 2),
        _formatNumber(values.vitaminAUg, 1),
        _formatNumber(values.vitaminCMg, 2),
        _formatNumber(values.vitaminDUg, 2),
        _formatNumber(values.vitaminB12Ug, 2),
        row.source ?? '',
        row.isEstimated || row.hasMissingValues
            ? loc.exportNutritionFlagIncomplete
            : loc.exportNutritionFlagComplete,
      ]);
    }
    final csvData = encodeCsv(csvRows);
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/workout_notes_nutrition_${DateTime.now().millisecondsSinceEpoch}.csv';
    await File(path).writeAsString(csvData);
    return path;
  }

  Future<void> shareNutritionCsv({
    required AppLocalizations loc,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final path = await exportNutritionCsv(
      startDate: startDate,
      endDate: endDate,
      loc: loc,
    );
    final file = XFile(path, mimeType: 'text/csv');
    await SharePlus.instance.share(
      ShareParams(files: [file], text: loc.exportNutritionShareText),
    );
  }

  static Map<String, String> _mealHeader(AppLocalizations loc) => {
    'breakfast': loc.nutritionMealBreakfast,
    'lunch': loc.nutritionMealLunch,
    'dinner': loc.nutritionMealDinner,
    'snacks': loc.nutritionMealSnacks,
  };

  /// The custom per-day meal section name when present; otherwise the
  /// localized legacy label; otherwise the raw key.
  static String _mealLabel(
    String? mealName,
    String mealType,
    Map<String, String> labels,
  ) {
    if (mealName != null && mealName.trim().isNotEmpty) return mealName;
    return labels[mealType] ?? mealType;
  }

  static String _formatNumber(double? value, int decimals) {
    if (value == null) return '';
    return value.toStringAsFixed(decimals);
  }

  static String _formatQuantity(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    return value.toStringAsFixed(2);
  }

  // ===================================================================
  // Share workout summary
  // ===================================================================

  Future<void> shareWorkoutSummary(
    String workoutId,
    AppLocalizations loc,
  ) async {
    final workout = await _workoutRepo.getWorkout(workoutId);
    if (workout == null) return;
    final exercises = await _workoutRepo.getWorkoutExercises(workoutId);
    final date = (workout['date'] as String?) ?? '';
    final comment = (workout['comment'] as String?) ?? '';
    var text = loc.exportServiceWorkoutSummary(date);
    if (comment.isNotEmpty) text += loc.exportServiceWorkoutNote(comment);
    text += '\n';
    for (final ex in exercises) {
      final sets = await _workoutRepo.getExerciseSets(ex['id'] as String);
      final exName = _localizedExerciseName(loc, ex);
      text += '\n$exName\n';
      for (int i = 0; i < sets.length; i++) {
        final s = sets[i];
        final weight = (s['weight'] as num?)?.toStringAsFixed(1) ?? '-';
        final reps = (s['reps'] as int?)?.toString() ?? '-';
        final complete = (s['is_complete'] as int?) == 1 ? '✅' : '⬜';
        text += '   $complete $i: $weight ${loc.workoutDetailKg} × $reps\n';
      }
    }
    await SharePlus.instance.share(ShareParams(text: text));
  }

  /// Returns the localized exercise name using the locale key, falling back
  /// to the database-stored name if no translation exists.
  String _localizedExerciseName(AppLocalizations loc, Map<String, dynamic> ex) {
    final localeKey = ex['exercise_locale_key'] as String?;
    if (localeKey != null) {
      final translated = ExerciseLocalization.exerciseName(
        localeKey,
        loc.localeName,
      );
      if (translated != null && translated.isNotEmpty) return translated;
    }
    return (ex['exercise_name'] as String?) ?? '';
  }
}

/// Runs in a background isolate: compact JSON for everything but the photos,
/// minus the closing brace so the caller can append `media_files`.
Uint8List _encodeBackupHead(Map<String, dynamic> data) {
  final bytes = utf8.encode(jsonEncode(data));
  // `data` always carries `version`, so the object is never empty.
  return Uint8List.sublistView(bytes, 0, bytes.length - 1);
}

/// Streams the file through the UTF-8 and JSON decoders so the raw bytes and
/// the full text are never materialized next to the decoded tree.
Future<Object?> _decodeBackupFile(String path) async {
  final decoded = await json.decoder
      .bind(utf8.decoder.bind(File(path).openRead()))
      .toList();
  if (decoded.isEmpty) {
    throw const FormatException('Unexpected end of input');
  }
  return decoded.first;
}

Object? _decodeBackupString(String content) => jsonDecode(content);

/// Decodes straight from the bytes, without an intermediate copy of the text.
Object? _decodeBackupBytes(Uint8List bytes) => json.fuse(utf8).decode(bytes);
