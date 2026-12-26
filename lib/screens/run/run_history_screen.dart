import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/run_achievement.dart';
import 'package:workout_notes/models/run_activity.dart';
import 'package:workout_notes/models/run_activity_filter.dart';
import 'package:workout_notes/screens/run/run_detail_screen.dart';
import 'package:workout_notes/screens/run/run_record_screen.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/run_achievement_engine.dart';
import 'package:workout_notes/utils/run_formatters.dart';
import 'package:workout_notes/widgets/run/history/run_history_filter_bar.dart';
import 'package:workout_notes/widgets/run/history/run_history_row.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

class RunHistoryScreen extends StatefulWidget {
  const RunHistoryScreen({super.key});

  @override
  State<RunHistoryScreen> createState() => _RunHistoryScreenState();
}

/// One line of the history list: a month header or an activity.
sealed class _Entry {
  const _Entry();
}

class _MonthEntry extends _Entry {
  final DateTime month;
  const _MonthEntry(this.month);
}

class _ActivityEntry extends _Entry {
  final RunActivity activity;
  const _ActivityEntry(this.activity);
}

class _RunHistoryScreenState extends State<RunHistoryScreen> with GuardedLoad {
  static const _pageSize = 30;

  final _repo = DatabaseHelper.instance.runRepo;
  final _scroll = ScrollController(keepScrollOffset: false);
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  RunHistoryFilter _filter = const RunHistoryFilter();
  final List<RunActivity> _activities = [];
  List<_Entry> _entries = const [];
  RunActivityTotals _totals = RunActivityTotals.empty;
  Map<String, RunActivityTotals> _monthTotals = const {};
  RunAchievementBoard _board = RunAchievementBoard.empty;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _backfilled = false;
  bool _pageFailed = false;
  bool _filtering = false;
  RunActivityFilter _query = RunActivityFilter.all;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scroll.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool filterChanged = false}) => guardedLoad(() async {
    final token = loadToken;
    // Freeze relative dates across pages. A refresh (including a return from
    // details) reloads the visible prefix so the scroll position stays valid.
    final query = _filter.toQuery(DateTime.now());
    final limit = filterChanged
        ? _pageSize
        : max(_pageSize, _activities.length);
    _hasMore = false;
    _loadingMore = false;
    _pageFailed = false;
    if (!_backfilled) {
      await _repo.backfillMissingEfforts(limit: 40);
      if (!mounted || !isLoadCurrent(token)) return;
      _backfilled = true;
    }
    final (page, totals, months, ranking) = await (
      _repo.searchActivities(query, limit: limit),
      _repo.summarizeActivities(query),
      _repo.monthlyTotals(query),
      // All-time medals are independent of the search and period.
      filterChanged
          ? Future<List<RunActivity>?>.value()
          : _repo.listActivitiesForRanking(),
    ).wait;
    if (!mounted || !isLoadCurrent(token)) return;
    setState(() {
      _filtering = false;
      _query = query;
      _activities
        ..clear()
        ..addAll(page);
      _totals = totals;
      _monthTotals = months;
      if (ranking != null) _board = RunAchievementEngine.build(ranking);
      _hasMore = page.length < totals.count;
      _entries = _buildEntries();
    });
  });

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || isLoading) return;
    final token = loadToken;
    setState(() {
      _loadingMore = true;
      _pageFailed = false;
    });
    try {
      final page = await _repo.searchActivities(
        _query,
        limit: _pageSize,
        offset: _activities.length,
      );
      if (!mounted || !isLoadCurrent(token)) return;
      setState(() {
        _activities.addAll(page);
        _hasMore = page.isNotEmpty && _activities.length < _totals.count;
        _loadingMore = false;
        _entries = _buildEntries();
      });
    } catch (error, stack) {
      debugPrint('Run history page failed: $error\n$stack');
      if (!mounted || !isLoadCurrent(token)) return;
      setState(() {
        _loadingMore = false;
        _pageFailed = true;
      });
    }
  }

  void _onScroll() {
    if (!_pageFailed &&
        _scroll.hasClients &&
        _scroll.position.extentAfter < 500) {
      _loadMore();
    }
  }

  List<_Entry> _buildEntries() {
    final entries = <_Entry>[];
    String? lastKey;
    for (final activity in _activities) {
      final local = activity.startedAt.toLocal();
      final key = monthKey(local);
      if (key != lastKey) {
        entries.add(_MonthEntry(DateTime(local.year, local.month)));
        lastKey = key;
      }
      entries.add(_ActivityEntry(activity));
    }
    return entries;
  }

  void _setFilter(RunHistoryFilter filter) {
    _searchDebounce?.cancel();
    setState(() {
      _filter = filter.copyWith(query: _searchController.text);
      _filtering = true;
    });
    _load(filterChanged: true);
    if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
  }

  void _onQueryChanged(String text) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _setFilter(_filter);
    });
  }

  void _clearFilters() {
    _searchController.clear();
    _setFilter(const RunHistoryFilter());
  }

  Future<void> _openRecord() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RunRecordScreen()),
    );
    if (mounted) await _load();
  }

  Future<void> _openDetail(RunActivity activity) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RunDetailScreen(activityId: activity.id),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final isEmptyHistory =
        !isLoading && !_filtering && !_filter.isActive && _totals.count == 0;

    return Scaffold(
      appBar: AppBar(title: Text(loc.runHistoryTitle)),
      floatingActionButton: isEmptyHistory || loadFailed || isLoading
          ? null
          : FloatingActionButton.extended(
              onPressed: _openRecord,
              icon: const Icon(Icons.directions_run),
              label: Text(loc.runRecordStart),
            ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? LoadErrorView(onRetry: _load)
          : isEmptyHistory
          ? Center(
              child: SingleChildScrollView(
                child: AppEmptyState(
                  icon: Icons.directions_run,
                  title: loc.runHistoryEmptyTitle,
                  subtitle: loc.runHistoryEmptySubtitle,
                  actionLabel: loc.runHistoryEmptyCta,
                  onAction: _openRecord,
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight * 0.7,
                    ),
                    child: SingleChildScrollView(
                      child: RunHistoryFilterBar(
                        filter: _filter,
                        searchController: _searchController,
                        onQueryChanged: _onQueryChanged,
                        onChanged: _setFilter,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _filtering
                        ? const Align(
                            alignment: Alignment.topCenter,
                            child: LinearProgressIndicator(),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: _buildList(loc),
                          ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildList(AppLocalizations loc) {
    if (_activities.isEmpty) {
      // Scrollable so pull-to-refresh keeps working.
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 16, bottom: 104),
        children: [
          Semantics(
            liveRegion: true,
            child: AppEmptyState(
              compact: true,
              icon: Icons.search_off_rounded,
              title: loc.runHistoryNoResultsTitle,
              subtitle: loc.runHistoryNoResultsSubtitle,
              actionLabel: loc.runHistoryClearFilters,
              onAction: _clearFilters,
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 104),
      // Summary line + entries + optional loading spinner.
      itemCount: _entries.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _SummaryLine(
            totals: _totals,
            filter: _filter,
            onClear: _clearFilters,
          );
        }
        final entryIndex = index - 1;
        if (entryIndex == _entries.length) {
          if (_pageFailed) return LoadErrorView(onRetry: _loadMore);
          return _loadingMore
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                )
              : const SizedBox.shrink();
        }
        return switch (_entries[entryIndex]) {
          _MonthEntry(:final month) => RunHistoryMonthHeader(
            month: month,
            totals: _monthTotals[monthKey(month)],
          ),
          _ActivityEntry(:final activity) => RunHistoryRow(
            activity: activity,
            medals: _board.forActivity(activity.id),
            onTap: () => _openDetail(activity),
          ),
        };
      },
    );
  }
}

/// Totals for the whole result, including pages not loaded yet.
class _SummaryLine extends StatelessWidget {
  final RunActivityTotals totals;
  final RunHistoryFilter filter;
  final VoidCallback onClear;

  const _SummaryLine({
    required this.totals,
    required this.filter,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              loc.runHistorySummary(
                totals.count,
                RunFormatters.distanceWithUnit(totals.distanceMeters),
                RunFormatters.durationHoursMinutes(totals.movingTimeSeconds),
              ),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (filter.isActive)
            TextButton(
              onPressed: onClear,
              child: Text(loc.runHistoryClearFilters),
            ),
        ],
      ),
    );
  }
}
