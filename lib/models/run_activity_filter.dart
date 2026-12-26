import 'package:workout_notes/models/cardio_activity_type.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Row-level criteria for querying completed cardio activities in SQL.
class RunActivityFilter {
  final List<CardioActivityType>? types;
  final DateTime? startedFrom;
  final DateTime? startedBefore;
  final double? minDistanceMeters;
  final double? maxDistanceMeters;

  /// Only activities that completed a running-plan session.
  final bool onlyPlanWorkouts;

  /// Free text matched against the title and the notes.
  final String query;

  const RunActivityFilter({
    this.types,
    this.startedFrom,
    this.startedBefore,
    this.minDistanceMeters,
    this.maxDistanceMeters,
    this.onlyPlanWorkouts = false,
    this.query = '',
  });

  static const all = RunActivityFilter();
}

/// Count / distance / moving time of a set of activities.
class RunActivityTotals {
  final int count;
  final double distanceMeters;
  final int movingTimeSeconds;

  const RunActivityTotals({
    this.count = 0,
    this.distanceMeters = 0,
    this.movingTimeSeconds = 0,
  });

  static const empty = RunActivityTotals();
}

/// Presets shown by the history screen's type chips.
enum RunHistoryType {
  all,
  run,
  treadmill,
  bike;

  List<CardioActivityType>? get cardioTypes => switch (this) {
    RunHistoryType.all => null,
    RunHistoryType.run => const [CardioActivityType.running],
    RunHistoryType.treadmill => const [CardioActivityType.treadmill],
    RunHistoryType.bike => const [CardioActivityType.stationaryBike],
  };
}

typedef RunHistoryRange = ({DateTime start, DateTime end});

enum RunHistoryPeriod {
  all,
  last7Days,
  last30Days,
  last90Days,
  thisMonth,
  thisYear,
  custom;

  DateTime? startFor(DateTime now, [RunHistoryRange? range]) => switch (this) {
    RunHistoryPeriod.all => null,
    RunHistoryPeriod.last7Days => addDays(now, -6),
    RunHistoryPeriod.last30Days => addDays(now, -29),
    RunHistoryPeriod.last90Days => addDays(now, -89),
    RunHistoryPeriod.custom => dayOf(range!.start),
    RunHistoryPeriod.thisMonth => DateTime(now.year, now.month),
    RunHistoryPeriod.thisYear => DateTime(now.year, 1, 1),
  };
}

enum RunHistoryDistance {
  any,
  under5,
  from5to10,
  over10;

  double? get minMeters => switch (this) {
    RunHistoryDistance.any || RunHistoryDistance.under5 => null,
    RunHistoryDistance.from5to10 => 5000,
    RunHistoryDistance.over10 => 10000,
  };

  double? get maxMeters => switch (this) {
    RunHistoryDistance.any || RunHistoryDistance.over10 => null,
    RunHistoryDistance.under5 => 5000,
    RunHistoryDistance.from5to10 => 10000,
  };
}

/// User-facing filter state of the history screen.
class RunHistoryFilter {
  final RunHistoryType type;
  final RunHistoryPeriod period;

  /// Both endpoints are inclusive local calendar days.
  final RunHistoryRange? customRange;
  final RunHistoryDistance distance;
  final bool onlyPlan;
  final String query;

  const RunHistoryFilter({
    this.type = RunHistoryType.all,
    this.period = RunHistoryPeriod.all,
    this.customRange,
    this.distance = RunHistoryDistance.any,
    this.onlyPlan = false,
    this.query = '',
  }) : assert((period == RunHistoryPeriod.custom) == (customRange != null));

  /// True when anything narrows the list (the search text counts).
  bool get isActive =>
      type != RunHistoryType.all ||
      period != RunHistoryPeriod.all ||
      distance != RunHistoryDistance.any ||
      onlyPlan ||
      query.trim().isNotEmpty;

  RunHistoryFilter copyWith({
    RunHistoryType? type,
    RunHistoryPeriod? period,
    RunHistoryRange? customRange,
    RunHistoryDistance? distance,
    bool? onlyPlan,
    String? query,
  }) => RunHistoryFilter(
    type: type ?? this.type,
    period: customRange != null
        ? RunHistoryPeriod.custom
        : period ?? this.period,
    customRange: customRange ?? (period == null ? this.customRange : null),
    distance: distance ?? this.distance,
    onlyPlan: onlyPlan ?? this.onlyPlan,
    query: query ?? this.query,
  );

  RunActivityFilter toQuery(DateTime now) => RunActivityFilter(
    types: type.cardioTypes,
    startedFrom: period.startFor(now, customRange),
    startedBefore: period == RunHistoryPeriod.all
        ? null
        : addDays(customRange?.end ?? now, 1),
    minDistanceMeters: distance.minMeters,
    maxDistanceMeters: distance.maxMeters,
    onlyPlanWorkouts: onlyPlan,
    query: query.trim(),
  );
}
