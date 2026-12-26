import 'package:workout_notes/models/exercise_with_sets.dart';
import 'package:workout_notes/utils/workout_card_helpers.dart';

/// One finished workout. Keep repeated exercise entries separate and retain
/// skipped slots so the third working set never becomes the second.
class ExercisePerformance {
  final DateTime date;
  final DateTime? startedAt;
  final List<List<Map<String, dynamic>>> entries;

  const ExercisePerformance({
    required this.date,
    required this.startedAt,
    required this.entries,
  });

  double get volume => entries.expand((entry) => entry).fold(0.0, (sum, s) {
    if (s['is_complete'] != 1 || s['is_warmup'] == 1) return sum;
    return sum + (s['weight'] as num? ?? 0) * (s['reps'] as num? ?? 0);
  });

  /// Match by position within each kind, including completed target sets.
  List<SetReference> references(ExerciseWithSets exercise, int occurrence) {
    final past = entries.elementAtOrNull(occurrence) ?? const [];
    final warmups = past.where((s) => s['is_warmup'] == 1).iterator;
    final working = past.where((s) => s['is_warmup'] != 1).iterator;
    final fields = getFieldsForType(exercise.exerciseType);
    return exercise.sets.map((target) {
      final source = target['is_warmup'] == 1 ? warmups : working;
      if (!source.moveNext() || source.current['is_complete'] != 1) {
        return const SetReference(null, null);
      }
      final row = source.current;
      // A zero load can mean bodyweight, but a completely empty log
      // should never clear a planned load.
      if (!fields.any((key) => (row[key] as num? ?? 0) > 0)) {
        return const SetReference(null, null);
      }
      final changes = <String, num>{};
      final before = <String, num?>{};
      if (target['is_complete'] != 1) {
        for (final field in fields) {
          final value = row[field] as num?;
          if (value == null || !value.isFinite || value < 0) continue;
          if (value == 0 && field != 'weight') continue;
          if (value != target[field]) {
            before[field] = target[field] as num?;
            changes[field] = value;
          }
        }
      }
      return SetReference(
        row,
        changes.isEmpty
            ? null
            : SetValueChange._(
                setId: target['id'] as String,
                entryId: exercise.entryId,
                warmup: target['is_warmup'] == 1,
                before: before,
                after: changes,
              ),
      );
    }).toList();
  }
}

class SetReference {
  final Map<String, dynamic>? row;
  final SetValueChange? change;

  const SetReference(this.row, this.change);
}

/// A reversible patch containing only changed, exercise-specific fields.
class SetValueChange {
  final String setId;
  final String entryId;
  final bool warmup;
  final Map<String, num?> before;
  final Map<String, num?> after;

  SetValueChange._({
    required this.setId,
    required this.entryId,
    required this.warmup,
    required Map<String, num?> before,
    required Map<String, num?> after,
  }) : before = Map.unmodifiable(before),
       after = Map.unmodifiable(after);

  SetValueChange get reversed => SetValueChange._(
    setId: setId,
    entryId: entryId,
    warmup: warmup,
    before: after,
    after: before,
  );
}
