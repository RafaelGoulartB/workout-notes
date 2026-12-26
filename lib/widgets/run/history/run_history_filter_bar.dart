import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/run_activity_filter.dart';
import 'package:workout_notes/utils/app_locale.dart';
import 'package:workout_notes/utils/date_utils.dart';

String runHistoryTypeLabel(AppLocalizations loc, RunHistoryType type) =>
    switch (type) {
      RunHistoryType.all => loc.runHistoryFilterAll,
      RunHistoryType.run => loc.runHistoryFilterRun,
      RunHistoryType.treadmill => loc.runHistoryFilterTreadmill,
      RunHistoryType.bike => loc.runHistoryFilterBike,
    };

String runHistoryPeriodLabel(AppLocalizations loc, RunHistoryPeriod period) =>
    switch (period) {
      RunHistoryPeriod.all => loc.runHistoryPeriodAll,
      RunHistoryPeriod.last7Days => loc.runHistoryPeriod7,
      RunHistoryPeriod.last30Days => loc.runHistoryPeriod30,
      RunHistoryPeriod.last90Days => loc.runHistoryPeriod90,
      RunHistoryPeriod.custom => loc.runHistoryPeriodCustom,
      RunHistoryPeriod.thisMonth => loc.runHistoryPeriodMonth,
      RunHistoryPeriod.thisYear => loc.runHistoryPeriodYear,
    };

String runHistoryDistanceLabel(
  AppLocalizations loc,
  RunHistoryDistance distance,
) => switch (distance) {
  RunHistoryDistance.any => loc.runHistoryDistanceAny,
  RunHistoryDistance.under5 => loc.runHistoryDistanceUnder5,
  RunHistoryDistance.from5to10 => loc.runHistoryDistance5to10,
  RunHistoryDistance.over10 => loc.runHistoryDistanceOver10,
};

/// Keep the period selector visible even when the type chips fill the screen.
class RunHistoryFilterBar extends StatelessWidget {
  final RunHistoryFilter filter;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<RunHistoryFilter> onChanged;

  const RunHistoryFilterBar({
    super.key,
    required this.filter,
    required this.searchController,
    required this.onQueryChanged,
    required this.onChanged,
  });

  String _periodLabel(AppLocalizations loc) {
    final range = filter.customRange;
    if (range == null) {
      return filter.period == RunHistoryPeriod.all
          ? loc.runHistoryFilterPeriod
          : runHistoryPeriodLabel(loc, filter.period);
    }
    final format = DateFormat.yMd(AppLocale.intlName(loc.localeName));
    final start = format.format(range.start);
    if (isSameDay(range.start, range.end)) return start;
    return '$start – ${format.format(range.end)}';
  }

  Future<void> _selectPeriod(
    BuildContext context,
    RunHistoryPeriod period,
  ) async {
    if (period != RunHistoryPeriod.custom) {
      onChanged(filter.copyWith(period: period));
      return;
    }
    final range = filter.customRange;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDateRange: range == null
          ? null
          : DateTimeRange(start: range.start, end: range.end),
    );
    if (!context.mounted || picked == null) return;
    onChanged(
      filter.copyWith(customRange: (start: picked.start, end: picked.end)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: searchController,
            onChanged: onQueryChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: loc.runHistorySearchHint,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: searchController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: loc.commonClearSearch,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        searchController.clear();
                        onQueryChanged('');
                      },
                    ),
              isDense: true,
              filled: true,
              fillColor: colors.surfaceContainerHighest.withAlpha(90),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        _ChipRow(
          children: [
            for (final type in RunHistoryType.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: ValueKey('runHistoryType_${type.name}'),
                  label: Text(runHistoryTypeLabel(loc, type)),
                  selected: filter.type == type,
                  showCheckmark: false,
                  onSelected: (_) => onChanged(filter.copyWith(type: type)),
                ),
              ),
          ],
        ),
        _ChipRow(
          children: [
            _MenuChip<RunHistoryPeriod>(
              key: const ValueKey('runHistoryPeriod'),
              icon: Icons.calendar_month_outlined,
              label: _periodLabel(loc),
              active: filter.period != RunHistoryPeriod.all,
              values: RunHistoryPeriod.values,
              selected: filter.period,
              labelOf: (v) => runHistoryPeriodLabel(loc, v),
              onSelected: (v) => _selectPeriod(context, v),
            ),
            const SizedBox(width: 8),
            _MenuChip<RunHistoryDistance>(
              key: const ValueKey('runHistoryDistance'),
              icon: Icons.straighten_rounded,
              label: filter.distance == RunHistoryDistance.any
                  ? loc.runHistoryFilterDistance
                  : runHistoryDistanceLabel(loc, filter.distance),
              active: filter.distance != RunHistoryDistance.any,
              values: RunHistoryDistance.values,
              selected: filter.distance,
              labelOf: (v) => runHistoryDistanceLabel(loc, v),
              onSelected: (v) => onChanged(filter.copyWith(distance: v)),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                key: const ValueKey('runHistoryPlanOnly'),
                label: Text(loc.runHistoryFilterPlanOnly),
                selected: filter.onlyPlan,
                showCheckmark: false,
                avatar: const Icon(Icons.event_note_rounded, size: 16),
                onSelected: (value) =>
                    onChanged(filter.copyWith(onlyPlan: value)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ChipRow extends StatelessWidget {
  final List<Widget> children;

  const _ChipRow({required this.children});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(children: children),
  );
}

/// Chip that opens a single-choice popup menu.
class _MenuChip<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  const _MenuChip({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = active ? colors.onSecondaryContainer : null;
    return Semantics(
      selected: active,
      button: true,
      child: PopupMenuButton<T>(
        tooltip: label,
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final value in values)
            CheckedPopupMenuItem<T>(
              value: value,
              checked: value == selected,
              child: Text(labelOf(value)),
            ),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: active ? colors.secondaryContainer : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: active ? Colors.transparent : colors.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: foreground),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: foreground,
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: foreground,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
