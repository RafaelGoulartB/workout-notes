import 'package:workout_notes/l10n/app_localizations.dart';

/// Backup problems the user can act on. The UI maps each code to a localized
/// message through [describeBackupError]; [FormatException.message] keeps an
/// English text for logs and tests.
enum BackupErrorCode {
  fileNotFound,
  invalidFormat,
  missingVersion,
  incompatibleVersion,
  mediaTooLarge,
  mediaReferenceMissing,
}

class BackupFormatException extends FormatException {
  const BackupFormatException(this.code, super.message, {this.args = const []});

  final BackupErrorCode code;

  /// Values interpolated into the localized message (path, versions, ...).
  final List<Object> args;
}

/// Parser and database errors may include excerpts from private records.
/// Even a path or non-numeric version field can contain arbitrary user text.
String describeBackupError(AppLocalizations loc, Object error) {
  if (error is! BackupFormatException) {
    return error is FormatException
        ? loc.settingsImportInvalid
        : loc.commonSomethingWentWrong;
  }
  return switch (error.code) {
    BackupErrorCode.fileNotFound => loc.backupErrorFileNotFound,
    BackupErrorCode.invalidFormat => loc.backupErrorInvalidFormat,
    BackupErrorCode.missingVersion => loc.backupErrorMissingVersion,
    BackupErrorCode.incompatibleVersion when error.args.first is int =>
      loc.backupErrorIncompatibleVersion(
        '${error.args[0]}',
        '${error.args[1]}',
      ),
    BackupErrorCode.incompatibleVersion => loc.settingsImportInvalid,
    BackupErrorCode.mediaTooLarge => loc.backupErrorMediaTooLarge,
    BackupErrorCode.mediaReferenceMissing =>
      loc.backupErrorMediaReferenceMissing,
  };
}
