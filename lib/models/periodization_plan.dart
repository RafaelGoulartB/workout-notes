import 'package:workout_notes/utils/date_utils.dart';

enum PeriodizationPlanStatus {
  draft('draft'),
  active('active'),
  completed('completed'),
  archived('archived');

  final String value;
  const PeriodizationPlanStatus(this.value);

  static PeriodizationPlanStatus fromString(String? value) => values.firstWhere(
    (status) => status.value == value,
    orElse: () => PeriodizationPlanStatus.draft,
  );
}

class PeriodizationPlan {
  final String id;
  final String name;
  final DateTime startDate;
  final DateTime endDate;
  final PeriodizationPlanStatus status;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PeriodizationPlan({
    required this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.status,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'start_date': dateKey(startDate),
    'end_date': dateKey(endDate),
    'status': status.value,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory PeriodizationPlan.fromMap(Map<String, dynamic> map) =>
      PeriodizationPlan(
        id: map['id'] as String,
        name: map['name'] as String,
        startDate: DateTime.parse(map['start_date'] as String),
        endDate: DateTime.parse(map['end_date'] as String),
        status: PeriodizationPlanStatus.fromString(map['status'] as String?),
        notes: map['notes'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}
