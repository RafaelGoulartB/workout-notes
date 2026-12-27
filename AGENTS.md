# Workout Notes

Android-only Flutter app. Use `setState` locally and `ChangeNotifier` for shared state.

- Keep UI strings in both `lib/l10n/app_en.arb` and `lib/l10n/app_pt.arb`. Run `flutter gen-l10n` after edits.
- Use `lib/utils/date_utils.dart` for calendar arithmetic and stored date keys.
- Access SQLite through repositories on `DatabaseHelper.instance`. Use `test/support/test_db.dart` in tests.
- For schema changes, bump `_dbVersion`, update `DatabaseSchema.onCreate`, add a step to `DatabaseMigrations.upgrade` and extend `test/database_migrations_test.dart`.
- AI Coach changes to user data require an approved proposal. Only coach memory allows direct writes.
- For Dart changes, format changed files, run `flutter analyze` and run relevant `flutter test` cases.
- For Android changes, run `./gradlew :app:testDebugUnitTest :app:lintDebug` from `android/`.
