/// SQL predicates that decide which strength data "really happened".
///
/// Analytics, goals and history all count only:
///  * completed sets (`is_complete = 1`), never planned or unchecked ones;
///  * working sets (not warm-ups);
///  * finished workouts (`end_time` set), so a planned or still-open session
///    never leaks into totals.
///
/// The fragments assume the usual aliases: `s` for `sets` and `w` for
/// `workouts`.
abstract final class WorkoutSql {
  /// A working set that was actually performed.
  static const workSet = 's.is_complete = 1 AND IFNULL(s.is_warmup, 0) = 0';

  /// A workout that was started and ended.
  static const finished = 'w.end_time IS NOT NULL';

  /// A performed working set of a finished workout.
  static const countedSet = '$workSet AND $finished';

  /// LEFT JOINs to exercise_categories use alias c. Unclassified exercises
  /// have always counted as strength work.
  static const anaerobic = "IFNULL(c.energy_system, 'anaerobic') = 'anaerobic'";

  /// Qualify a workout without loading or aggregating the rest of its sets.
  static const hasStrengthSet =
      '''
    EXISTS (
      SELECT 1 FROM exercise_entries ee
      JOIN sets s ON s.exercise_entry_id = ee.id
      JOIN exercises e ON e.id = ee.exercise_id
      LEFT JOIN exercise_categories c ON c.id = e.category_id
      WHERE ee.workout_id = w.id AND $workSet AND $anaerobic
    )
  ''';
}
