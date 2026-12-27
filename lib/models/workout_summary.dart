/// Snapshot of the workout shown before saving it.
class WorkoutSummary {
  final int durationSeconds;
  final double totalVolume;
  final int totalSets;
  final int completedSets;
  final List<PersonalRecord> prs;
  final double totalDistance;
  final int totalCardioTime;
  final double? estimatedCalories;

  const WorkoutSummary({
    required this.durationSeconds,
    required this.totalVolume,
    required this.totalSets,
    required this.completedSets,
    this.prs = const [],
    this.totalDistance = 0,
    this.totalCardioTime = 0,
    this.estimatedCalories,
  });
}

enum PersonalRecordKind { e1rm, weight, volume, distance }

/// [value] is the formatted new best. [previous] is empty if unknown.
class PersonalRecord {
  final String exerciseName;
  final PersonalRecordKind type;
  final String value;
  final String previous;

  const PersonalRecord({
    required this.exerciseName,
    required this.type,
    required this.value,
    required this.previous,
  });
}
