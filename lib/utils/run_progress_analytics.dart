import 'package:workout_notes/models/run_activity.dart';
import 'package:workout_notes/utils/date_utils.dart';

enum RunStatsPeriod { weeks4, weeks12, year, all }

extension RunStatsPeriodDays on RunStatsPeriod {
  /// Calendar weeks (Monday to Sunday, current week included) the period
  /// spans. Null means no lower bound (all time).
  int? get weekCount => switch (this) {
    RunStatsPeriod.weeks4 => 4,
    RunStatsPeriod.weeks12 => 12,
    RunStatsPeriod.year => 52,
    RunStatsPeriod.all => null,
  };
}

/// One bar of the trend charts: a calendar week, or a calendar month when the
/// selected range is too long to draw week by week ([spanDays] > 7).
class RunWeekBucket {
  final DateTime weekStart;
  final int runCount;
  final double distanceMeters;
  final int movingTimeSeconds;
  final int spanDays;

  const RunWeekBucket({
    required this.weekStart,
    required this.runCount,
    required this.distanceMeters,
    required this.movingTimeSeconds,
    this.spanDays = 7,
  });

  bool get isMonthly => spanDays > 7;
}

/// One day of the current week, used by the weekday strip.
class RunDayBucket {
  final DateTime date;
  final int runCount;
  final double distanceMeters;

  const RunDayBucket({
    required this.date,
    required this.runCount,
    required this.distanceMeters,
  });

  bool get hasRun => runCount > 0;
}

class RunPacePoint {
  final DateTime date;
  final double paceSecPerKm;
  final double distanceMeters;

  const RunPacePoint({
    required this.date,
    required this.paceSecPerKm,
    required this.distanceMeters,
  });
}

/// Least-squares line through (x, y) pairs. Used for the pace trend line.
class RunLinearFit {
  final double slope;
  final double intercept;

  const RunLinearFit({required this.slope, required this.intercept});

  double at(double x) => intercept + slope * x;

  /// Null with fewer than two points or a degenerate x spread.
  static RunLinearFit? fit(List<double> xs, List<double> ys) {
    if (xs.length != ys.length || xs.length < 2) return null;
    final n = xs.length;
    final meanX = xs.reduce((a, b) => a + b) / n;
    final meanY = ys.reduce((a, b) => a + b) / n;
    var num = 0.0;
    var den = 0.0;
    for (var i = 0; i < n; i++) {
      num += (xs[i] - meanX) * (ys[i] - meanY);
      den += (xs[i] - meanX) * (xs[i] - meanX);
    }
    if (den <= 0) return null;
    final slope = num / den;
    return RunLinearFit(slope: slope, intercept: meanY - slope * meanX);
  }
}

/// Totals for an arbitrary date window, used to compare periods.
class RunWindowTotals {
  final int runCount;
  final double distanceMeters;
  final double? avgPaceSecPerKm;

  const RunWindowTotals({
    required this.runCount,
    required this.distanceMeters,
    required this.avgPaceSecPerKm,
  });

  bool get isEmpty => runCount == 0;
}

/// Running dashboard numbers for one selected period.
///
/// Volume, time and frequency count every running session (outdoor and
/// treadmill). Metrics that need a GPS track - best pace, best kilometre and
/// the pace trend - only look at outdoor runs ([RunActivity.isRun]).
///
/// Weekly averages have a single definition everywhere: the total over the
/// period divided by [periodWeekCount], the calendar weeks the period covers
/// (the week in progress included).
class RunProgressAnalytics {
  /// Above this many weeks the trend charts group by month.
  static const int maxWeeklyChartBuckets = 60;

  final DateTime now;

  final int runCount;
  final double totalDistanceMeters;
  final int totalMovingTimeSeconds;
  final int totalCalories;
  final double totalElevationGainMeters;
  final double? avgPaceSecPerKm;
  final double? bestPaceSecPerKm;
  final double? bestKmSplitSecPerKm;
  final RunActivity? longestRun;
  final RunActivity? fastestRun;

  /// Outdoor run holding [bestKmSplitSecPerKm].
  final RunActivity? bestKmSplitRun;
  final double thisWeekDistanceMeters;
  final double lastWeekDistanceMeters;
  final int thisWeekRunCount;
  final int lastWeekRunCount;

  /// Calendar weeks the period covers; the divisor of every weekly average.
  final int periodWeekCount;

  /// Chart buckets are weekly for short periods, monthly beyond
  /// [maxWeeklyChartBuckets]. Weekly averages always use [periodWeekCount].
  final List<RunWeekBucket> trendBuckets;
  final List<RunDayBucket> thisWeekDays;
  final List<RunPacePoint> paceTrend;

  /// First day covered by the selected period (period start, or the first
  /// recorded run for [RunStatsPeriod.all]).
  final DateTime? periodStart;

  /// Same-length window immediately before the selected period. Empty (and
  /// [hasPreviousPeriod] false) for all-time.
  final RunWindowTotals previousPeriod;
  bool get hasPreviousPeriod => !previousPeriod.isEmpty;

  /// Consecutive weeks with at least one run, counting back from the current
  /// week (or the previous one when the current week has no run yet).
  final int weekStreak;

  const RunProgressAnalytics({
    required this.now,
    required this.runCount,
    required this.totalDistanceMeters,
    required this.totalMovingTimeSeconds,
    required this.totalCalories,
    this.totalElevationGainMeters = 0,
    required this.avgPaceSecPerKm,
    required this.bestPaceSecPerKm,
    required this.bestKmSplitSecPerKm,
    this.bestKmSplitRun,
    required this.longestRun,
    required this.fastestRun,
    required this.thisWeekDistanceMeters,
    required this.lastWeekDistanceMeters,
    required this.thisWeekRunCount,
    required this.lastWeekRunCount,
    required this.periodWeekCount,
    required this.trendBuckets,
    required this.thisWeekDays,
    required this.paceTrend,
    required this.periodStart,
    required this.previousPeriod,
    required this.weekStreak,
  });

  double get distanceDeltaVsLastWeek =>
      thisWeekDistanceMeters - lastWeekDistanceMeters;

  /// False when neither this week nor last week has a run: there is nothing
  /// to compare, so no comparison line should be shown.
  bool get hasWeekComparison =>
      thisWeekDistanceMeters > 0 || lastWeekDistanceMeters > 0;

  /// Average distance per calendar week across the period.
  double get avgWeeklyDistanceMeters =>
      periodWeekCount <= 0 ? 0 : totalDistanceMeters / periodWeekCount;

  /// Average number of runs per calendar week across the period.
  double get avgRunsPerWeek =>
      periodWeekCount <= 0 ? 0 : runCount / periodWeekCount;

  /// True when [trendBuckets] are months instead of weeks.
  bool get trendIsMonthly => trendBuckets.firstOrNull?.isMonthly ?? false;

  /// Average distance per trend bucket (week or month), for the chart's
  /// dashed reference line.
  double get trendAvgDistanceMeters =>
      trendBuckets.isEmpty ? 0 : totalDistanceMeters / trendBuckets.length;

  /// Average runs per trend bucket (week or month).
  double get trendAvgRuns =>
      trendBuckets.isEmpty ? 0 : runCount / trendBuckets.length;

  /// Distance change against the previous window of the same length, as a
  /// fraction (0.12 means +12%). Null when there is nothing to compare with.
  double? get distanceRatioVsPreviousPeriod {
    if (!hasPreviousPeriod || previousPeriod.distanceMeters <= 0) return null;
    return totalDistanceMeters / previousPeriod.distanceMeters - 1;
  }

  /// Pace change against the previous window, in seconds per km. Negative
  /// means faster than before.
  double? get paceDeltaVsPreviousPeriod {
    final current = avgPaceSecPerKm;
    final previous = previousPeriod.avgPaceSecPerKm;
    if (!hasPreviousPeriod || current == null || previous == null) return null;
    return current - previous;
  }

  /// Line through the pace trend, x in days since the first point. Slope is
  /// seconds per km per day (negative means getting faster).
  RunLinearFit? get paceTrendFit {
    if (paceTrend.length < 3) return null;
    final origin = paceTrend.first.date;
    return RunLinearFit.fit(
      [for (final p in paceTrend) _daysSince(origin, p.date)],
      [for (final p in paceTrend) p.paceSecPerKm],
    );
  }

  /// Pace change per 30 days from [paceTrendFit] (negative is faster), or
  /// null when there is no usable trend.
  double? get paceTrendPerMonthSec {
    final fit = paceTrendFit;
    if (fit == null) return null;
    return fit.slope * 30;
  }

  static double _daysSince(DateTime origin, DateTime date) =>
      date.difference(origin).inMinutes / (60 * 24);

  factory RunProgressAnalytics.fromActivities(
    List<RunActivity> all, {
    required RunStatsPeriod period,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final localNow = dayOf(clock);
    final thisWeekStart = mondayOf(localNow);

    final fixedWeeks = period.weekCount;
    final windowStart = fixedWeeks == null
        ? null
        : addDays(thisWeekStart, -7 * (fixedWeeks - 1));
    final previousStart = fixedWeeks == null
        ? null
        : addDays(thisWeekStart, -7 * (2 * fixedWeeks - 1));
    final activities = <RunActivity>[];
    final previous = <RunActivity>[];
    final weeksWithRuns = <DateTime>{};

    final nextWeekStart = addDays(thisWeekStart, 7);
    final lastWeekStart = addDays(thisWeekStart, -7);
    var thisWeekDistance = 0.0;
    var lastWeekDistance = 0.0;
    var thisWeekRuns = 0;
    var lastWeekRuns = 0;
    final dayCounts = List<int>.filled(7, 0);
    final dayDistances = List<double>.filled(7, 0);

    // Scan the full history once. Streaks may start before either window.
    for (final a in all) {
      if (a.status != 'completed' || !a.isRunning) continue;
      final d = a.startedAt.toLocal();
      weeksWithRuns.add(mondayOf(d));
      if (windowStart == null || !d.isBefore(windowStart)) {
        activities.add(a);
      } else if (previousStart != null && !d.isBefore(previousStart)) {
        previous.add(a);
      }
      if (!d.isBefore(thisWeekStart) && d.isBefore(nextWeekStart)) {
        thisWeekDistance += a.distanceMeters;
        thisWeekRuns++;
        final index = daysBetween(thisWeekStart, d);
        if (index >= 0 && index < 7) {
          dayCounts[index]++;
          dayDistances[index] += a.distanceMeters;
        }
      } else if (!d.isBefore(lastWeekStart) && d.isBefore(thisWeekStart)) {
        lastWeekDistance += a.distanceMeters;
        lastWeekRuns++;
      }
    }

    activities.sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final periodStart =
        windowStart ??
        (activities.isEmpty
            ? null
            : dayOf(activities.first.startedAt.toLocal()));
    final weekCount =
        fixedWeeks ??
        (periodStart == null
            ? 1
            : daysBetween(mondayOf(periodStart), thisWeekStart) ~/ 7 + 1);

    final paceTrend = <RunPacePoint>[];
    var totalDistance = 0.0;
    var totalMoving = 0;
    var totalCalories = 0;
    var totalElevation = 0.0;
    var paceWeight = 0.0;
    var paceWeightedSum = 0.0;
    double? bestKmSplit;
    RunActivity? bestKmSplitRun;
    RunActivity? longest;
    RunActivity? fastest;

    for (final a in activities) {
      totalDistance += a.distanceMeters;
      totalMoving += a.movingTimeSeconds;
      totalCalories += a.calories ?? 0;
      totalElevation += a.elevationGainMeters ?? 0;

      if (longest == null || a.distanceMeters > longest.distanceMeters) {
        longest = a;
      }

      final pace = _validPace(a);
      if (pace != null) {
        paceWeightedSum += pace * a.distanceMeters;
        paceWeight += a.distanceMeters;
      }

      // GPS-only metrics.
      if (!a.isRun) continue;
      if (pace != null) {
        paceTrend.add(
          RunPacePoint(
            date: a.startedAt.toLocal(),
            paceSecPerKm: pace,
            distanceMeters: a.distanceMeters,
          ),
        );
        if (fastest == null || pace < fastest.avgPaceSecPerKm!) fastest = a;
      }
      final split = a.bestSplitPaceSecPerKm;
      if (split != null && split.isFinite && split > 0) {
        if (bestKmSplit == null || split < bestKmSplit) {
          bestKmSplit = split;
          bestKmSplitRun = a;
        }
      }
    }

    return RunProgressAnalytics(
      now: clock,
      runCount: activities.length,
      totalDistanceMeters: totalDistance,
      totalMovingTimeSeconds: totalMoving,
      totalCalories: totalCalories,
      totalElevationGainMeters: totalElevation,
      avgPaceSecPerKm: paceWeight > 0 ? paceWeightedSum / paceWeight : null,
      bestPaceSecPerKm: fastest?.avgPaceSecPerKm,
      bestKmSplitSecPerKm: bestKmSplit,
      bestKmSplitRun: bestKmSplitRun,
      longestRun: longest,
      fastestRun: fastest,
      thisWeekDistanceMeters: thisWeekDistance,
      lastWeekDistanceMeters: lastWeekDistance,
      thisWeekRunCount: thisWeekRuns,
      lastWeekRunCount: lastWeekRuns,
      periodWeekCount: weekCount,
      trendBuckets: _trendBuckets(
        activities,
        weekCount < 4 ? 4 : weekCount,
        localNow,
      ),
      thisWeekDays: [
        for (var i = 0; i < 7; i++)
          RunDayBucket(
            date: addDays(thisWeekStart, i),
            runCount: dayCounts[i],
            distanceMeters: dayDistances[i],
          ),
      ],
      paceTrend: paceTrend,
      periodStart: periodStart,
      previousPeriod: _windowTotals(previous),
      weekStreak: _weekStreak(weeksWithRuns, thisWeekStart),
    );
  }

  static double? _validPace(RunActivity activity) {
    final pace = activity.avgPaceSecPerKm;
    return pace != null &&
            pace.isFinite &&
            pace > 0 &&
            activity.distanceMeters >= 1000
        ? pace
        : null;
  }

  static RunWindowTotals _windowTotals(List<RunActivity> runs) {
    var distance = 0.0;
    var paceWeight = 0.0;
    var paceWeightedSum = 0.0;

    for (final a in runs) {
      distance += a.distanceMeters;
      final pace = _validPace(a);
      if (pace != null) {
        paceWeightedSum += pace * a.distanceMeters;
        paceWeight += a.distanceMeters;
      }
    }

    return RunWindowTotals(
      runCount: runs.length,
      distanceMeters: distance,
      avgPaceSecPerKm: paceWeight > 0 ? paceWeightedSum / paceWeight : null,
    );
  }

  /// Counts back week by week while every week has at least one run. A week
  /// still in progress with no run yet does not break the streak.
  static int _weekStreak(Set<DateTime> weeksWithRuns, DateTime thisWeekStart) {
    var cursor = weeksWithRuns.contains(thisWeekStart)
        ? thisWeekStart
        : addDays(thisWeekStart, -7);
    var streak = 0;
    while (weeksWithRuns.contains(cursor)) {
      streak++;
      cursor = addDays(cursor, -7);
    }
    return streak;
  }

  static List<RunWeekBucket> _trendBuckets(
    List<RunActivity> activities,
    int weeks,
    DateTime today,
  ) {
    final monthly = weeks > maxWeeklyChartBuckets;
    final start = monthly
        ? activities.first.startedAt.toLocal()
        : addDays(mondayOf(today), -7 * (weeks - 1));
    int indexOf(DateTime date) => monthly
        ? (date.year - start.year) * 12 + date.month - start.month
        : daysBetween(start, date) ~/ 7;
    DateTime startOf(int i) =>
        monthly ? DateTime(start.year, start.month + i) : addDays(start, 7 * i);

    final count = monthly ? indexOf(today) + 1 : weeks;
    final counts = List<int>.filled(count, 0);
    final distances = List<double>.filled(count, 0);
    final times = List<int>.filled(count, 0);
    for (final activity in activities) {
      final index = indexOf(activity.startedAt.toLocal());
      if (index < 0 || index >= count) continue;
      counts[index]++;
      distances[index] += activity.distanceMeters;
      times[index] += activity.movingTimeSeconds;
    }

    return List.generate(count, (i) {
      final date = startOf(i);
      return RunWeekBucket(
        weekStart: date,
        runCount: counts[i],
        distanceMeters: distances[i],
        movingTimeSeconds: times[i],
        spanDays: monthly ? daysBetween(date, startOf(i + 1)) : 7,
      );
    });
  }
}
