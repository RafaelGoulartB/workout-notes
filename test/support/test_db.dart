import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/database/database_schema.dart';
import 'package:workout_notes/database/database_seed.dart';

// Lazily initialize once per isolate. SQLite stays on Flutter's test clock
// so pumping a frame can drain queries without wall-clock sleeps.
final _factory = () {
  sqfliteFfiInit();
  return databaseFactoryFfiNoIsolate;
}();

/// Current and migration fixtures share the same isolated connection setup.
Future<Database> openTestSchema({
  int? version,
  required Future<void> Function(Database, int) onCreate,
}) {
  final options = DatabaseHelper.openOptions;
  return _factory.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: version ?? options.version,
      singleInstance: false,
      onConfigure: options.onConfigure,
      onCreate: onCreate,
    ),
  );
}

/// Opens an in-memory database with the REAL current schema
/// ([DatabaseSchema.createSchema], foreign keys on) and no seed rows.
///
/// Pass [seed] to also insert the catalog seed (exercise categories,
/// built-in exercises, meal types) exactly like a fresh install, or just
/// [seedMealTypes] for the four default diary meals. The caller owns the
/// handle and must close it (or use [installTestDb]).
Future<Database> openTestDb({bool seed = false, bool seedMealTypes = false}) =>
    openTestSchema(
      onCreate: seed
          ? DatabaseSchema.onCreate
          : (db, _) async {
              await DatabaseSchema.createSchema(db);
              if (seedMealTypes) await DatabaseSeed.seedMealTypes(db);
            },
    );

Database? _installed;

/// Opens a real-schema in-memory database (see [openTestDb]) and installs it
/// as [DatabaseHelper.overrideDatabase]. Pair with [uninstallTestDb] in
/// `tearDown`. Installing again closes the previously installed database.
Future<Database> installTestDb({
  bool seed = false,
  bool seedMealTypes = false,
}) async {
  await uninstallTestDb();
  final db = await openTestDb(seed: seed, seedMealTypes: seedMealTypes);
  _installed = db;
  DatabaseHelper.overrideDatabase = db;
  return db;
}

/// Clears [DatabaseHelper.overrideDatabase] and closes the installed database.
Future<void> uninstallTestDb() async {
  DatabaseHelper.overrideDatabase = null;
  final db = _installed;
  _installed = null;
  if (db != null && db.isOpen) await db.close();
}
