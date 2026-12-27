import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/models/nutrition/daily_nutrition_summary.dart';
import 'package:workout_notes/models/nutrition/meal_log_with_items.dart';
import 'package:workout_notes/models/nutrition/nutrition_goal.dart';
import 'package:workout_notes/models/nutrition/saved_meal_item_draft.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/screens/nutrition/diary_actions.dart';
import 'package:workout_notes/screens/nutrition/diary_day.dart';
import 'package:workout_notes/screens/nutrition/nutrition_replicate_day_dialog.dart';
import 'package:workout_notes/screens/nutrition/saved_meal_editor_screen.dart';
import 'package:workout_notes/services/effective_nutrition_goal_service.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/widgets/nutrition/nutrition_day_ui.dart';
import 'package:workout_notes/widgets/ui/guarded_load.dart';
import 'package:workout_notes/widgets/ui/load_error_view.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

part 'nutrition_day_detail_widgets.dart';

enum _NutritionMenuAction {
  progress,
  savedMeals,
  copyPreviousDay,
  replicateDay,
  manageMeals,
}

/// Daily food diary. This is opened from the nutrition dashboard so meal
/// management stays focused and does not overwhelm the primary tab.
class NutritionDayDetailScreen extends StatefulWidget {
  final DateTime? initialDate;
  final String? initialMealType;

  const NutritionDayDetailScreen({
    super.key,
    this.initialDate,
    this.initialMealType,
  });

  @override
  State<NutritionDayDetailScreen> createState() =>
      _NutritionDayDetailScreenState();
}

class _NutritionDayDetailScreenState extends State<NutritionDayDetailScreen>
    with SingleTickerProviderStateMixin, GuardedLoad, DiaryActions {
  late DateTime _selectedDate;
  DiaryDay _diary = DiaryDay.empty;
  EffectiveNutritionGoal _effective = const EffectiveNutritionGoal();
  late final TabController _tabController;
  final Map<String, GlobalKey> _mealSectionKeys = {};
  bool _didScrollToInitialMeal = false;
  int _initialMealScrollAttempts = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _selectedDate = dayOf(widget.initialDate ?? DateTime.now());
    reloadDiary();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Future<void> reloadDiary() => guardedLoad(() async {
    final token = loadToken;
    final (diary, effective) = await (
      DiaryDay.load(repository, dateKey(_selectedDate)),
      EffectiveNutritionGoalService.resolve(
        nutritionRepository: repository,
        date: _selectedDate,
      ),
    ).wait;
    if (!mounted || !isLoadCurrent(token)) return;
    setState(() {
      _diary = diary;
      _effective = effective;
    });
    _scheduleInitialMealScroll();
  }, showSpinner: true);

  void _scheduleInitialMealScroll() {
    final mealType = widget.initialMealType;
    if (_didScrollToInitialMeal || mealType == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didScrollToInitialMeal) return;
      final targetContext = _mealSectionKeys[mealType]?.currentContext;
      if (targetContext == null) {
        if (_initialMealScrollAttempts++ < 2) {
          _scheduleInitialMealScroll();
        }
        return;
      }
      _didScrollToInitialMeal = true;
      Scrollable.ensureVisible(
        targetContext,
        alignment: 0.08,
        duration: Duration.zero,
      );
    });
  }

  GlobalKey _mealSectionKey(String mealType) => _mealSectionKeys.putIfAbsent(
    mealType,
    () => GlobalKey(debugLabel: 'nutrition-diary-meal-$mealType'),
  );

  Future<void> _changeDay(int delta) async {
    setState(() {
      _selectedDate = dayOf(addDays(_selectedDate, delta));
    });
    await reloadDiary();
  }

  Future<void> _jumpToToday() async {
    setState(() => _selectedDate = dayOf(DateTime.now()));
    await reloadDiary();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2018),
      lastDate: addDays(DateTime.now(), 365),
    );
    if (picked == null || !mounted) return;
    setState(() => _selectedDate = dayOf(picked));
    await reloadDiary();
  }

  /// Copies the meals of the previous day into the selected day. The
  /// user picks which meal types to carry over via a checkbox dialog.
  Future<void> _copyPreviousDay() async {
    final loc = AppLocalizations.of(context)!;
    final yesterday = dateKey(dayOf(addDays(_selectedDate, -1)));
    final source = (await repository.getDayMeals(
      yesterday,
    )).where((m) => m.items.isNotEmpty).toList();
    if (source.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.nutritionCopyNothingToCopy)));
      return;
    }
    final selected = <String>{for (final m in source) m.log.mealType};
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text(loc.nutritionCopyTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in source)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.log.displayName(loc)),
                  subtitle: Text(loc.nutritionItemCount(m.items.length)),
                  value: selected.contains(m.log.mealType),
                  onChanged: (checked) => setDialogState(() {
                    if (checked ?? false) {
                      selected.add(m.log.mealType);
                    } else {
                      selected.remove(m.log.mealType);
                    }
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(loc.nutritionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(loc.nutritionCopyConfirm),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    var count = 0;
    for (final m in source) {
      if (!selected.contains(m.log.mealType)) continue;
      count += await repository.copyItemsToMeal(
        date: dateKey(_selectedDate),
        mealType: m.log.mealType,
        name: m.log.name,
        items: m.items,
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(loc.nutritionCopiedItems(count))));
    await reloadDiary();
  }

  /// Replicates every meal with items from the selected day into multiple
  /// dates chosen in the calendar. Existing target items are preserved.
  Future<void> _replicateDay() async {
    final loc = AppLocalizations.of(context)!;
    final sourceDate = dateKey(_selectedDate);
    if (_diary.itemCount == 0) {
      showAppSnack(context, loc.nutritionReplicateDayNoMeals);
      return;
    }
    final selectedDates = await showDialog<Set<DateTime>>(
      context: context,
      builder: (_) => NutritionReplicateDayDialog(sourceDate: _selectedDate),
    );
    if (selectedDates == null || selectedDates.isEmpty || !mounted) return;

    await changeDiary(() async {
      final count = await repository.replicateDayToDates(
        sourceDate: sourceDate,
        targetDates: selectedDates.map(dateKey),
      );
      return loc.nutritionReplicatedDays(count);
    });
  }

  /// Saves [meal]'s items as a meal template.
  Future<void> _saveMealFromDay(MealLogWithItems meal) async {
    final loc = AppLocalizations.of(context)!;
    if (meal.items.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.nutritionSaveMealEmpty)));
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SavedMealEditorScreen(
          repository: repository,
          initialName: meal.log.displayName(loc),
          initialItems: meal.items
              .map(SavedMealItemDraft.fromMealLogItem)
              .toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isToday = _selectedDate == dayOf(DateTime.now());
    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        centerTitle: false,
        title: Tooltip(
          message: loc.nutritionChooseDate,
          child: InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      isToday
                          ? loc.nutritionJumpToday
                          : DateFormat(
                              'EEE, d MMM',
                              Intl.defaultLocale,
                            ).format(_selectedDate),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 22,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (!isToday)
            IconButton(
              tooltip: loc.nutritionJumpToday,
              onPressed: _jumpToToday,
              icon: const Icon(Icons.today_rounded),
            ),
          IconButton(
            tooltip: loc.nutritionPreviousDay,
            onPressed: () => _changeDay(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          IconButton(
            tooltip: loc.nutritionNextDay,
            onPressed: () => _changeDay(1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
          if (!isLoading && !loadFailed) _buildMenu(loc),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: AnimatedBuilder(
              animation: _tabController,
              builder: (context, _) => AppSegmentedTabs<int>(
                values: const [0, 1],
                selected: _tabController.index,
                labelOf: (tab) => tab == 0
                    ? loc.nutritionDiaryTab
                    : loc.nutritionDailyStatsTab,
                onChanged: _tabController.animateTo,
              ),
            ),
          ),
        ),
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : loadFailed
          ? LoadErrorView(onRetry: reloadDiary)
          : IgnorePointer(
              ignoring: savingDiary,
              child: TabBarView(
                controller: _tabController,
                children: [
                  RefreshIndicator(
                    onRefresh: reloadDiary,
                    child: CustomScrollView(
                      key: const PageStorageKey('nutrition-diary'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(
                          child: FadeSlideIn(
                            duration: const Duration(milliseconds: 220),
                            child: NutritionSummaryCard(
                              summary: _diary.summary,
                              goal: _effective.goal,
                              planInfo: _effective,
                              onConfigureGoal: openNutritionSettings,
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: NutritionSectionLabel(
                            title: loc.nutritionDiaryMealsSection,
                            value: (_diary.summary.consumed.calories ?? 0) > 0
                                ? loc.nutritionConsumedKcal(
                                    nutritionNumber(
                                      _diary.summary.consumed.calories!
                                          .roundToDouble(),
                                    ),
                                  )
                                : null,
                            count: _diary.itemCount,
                            padding: const EdgeInsets.fromLTRB(20, 26, 20, 4),
                          ),
                        ),
                        ..._buildMealSlivers(loc),
                        const SliverToBoxAdapter(child: SizedBox(height: 32)),
                      ],
                    ),
                  ),
                  RefreshIndicator(
                    onRefresh: reloadDiary,
                    child: _DailyStatisticsView(
                      key: const PageStorageKey('nutrition-statistics'),
                      summary: _diary.summary,
                      goal: _effective.goal,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildMenu(AppLocalizations loc) {
    PopupMenuItem<_NutritionMenuAction> item(
      _NutritionMenuAction value,
      IconData icon,
      String label,
    ) => PopupMenuItem(
      value: value,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(label),
      ),
    );
    return PopupMenuButton<_NutritionMenuAction>(
      tooltip: loc.nutritionMoreOptions,
      onSelected: (action) => switch (action) {
        _NutritionMenuAction.progress => openNutritionProgress(),
        _NutritionMenuAction.savedMeals => openSavedMeals(),
        _NutritionMenuAction.copyPreviousDay => _copyPreviousDay(),
        _NutritionMenuAction.replicateDay => _replicateDay(),
        _NutritionMenuAction.manageMeals => openNutritionSettings(),
      },
      itemBuilder: (context) => [
        item(
          _NutritionMenuAction.manageMeals,
          Icons.restaurant_outlined,
          loc.nutritionDiaryManageMeals,
        ),
        item(
          _NutritionMenuAction.progress,
          Icons.insights_outlined,
          loc.nutritionProgressTitle,
        ),
        item(
          _NutritionMenuAction.savedMeals,
          Icons.restaurant_menu_outlined,
          loc.nutritionSavedMeals,
        ),
        const PopupMenuDivider(),
        item(
          _NutritionMenuAction.copyPreviousDay,
          Icons.content_copy_outlined,
          loc.nutritionCopyPreviousDay,
        ),
        item(
          _NutritionMenuAction.replicateDay,
          Icons.calendar_month_outlined,
          loc.nutritionReplicateDay,
        ),
      ],
    );
  }

  List<Widget> _buildMealSlivers(AppLocalizations loc) {
    if (_diary.sections.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: AppEmptyCard(
            icon: Icons.restaurant_outlined,
            title: loc.nutritionNoMealsTitle,
            subtitle: loc.nutritionNoMealsSubtitle,
            action: FilledButton.tonalIcon(
              onPressed: openNutritionSettings,
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: Text(loc.nutritionDiaryManageMeals),
            ),
          ),
        ),
      ];
    }
    Widget card(DiarySection section) {
      final meal = section.meal;
      final title = section.title(loc);
      void add() => addDiaryItem(meal, title);
      return FadeSlideIn(
        duration: const Duration(milliseconds: 250),
        delay: const Duration(milliseconds: 40),
        slideY: 0.02,
        child: NutritionMealCard(
          key: _mealSectionKey(meal.log.mealType),
          keyPrefix: 'nutrition-diary',
          title: title,
          meal: meal,
          detailed: true,
          emptyLabel: loc.nutritionMealEmptyHint,
          onOpen: meal.items.isEmpty ? add : null,
          onAdd: add,
          onEditItem: editDiaryItem,
          onFrequent: frequentAction(section, title),
          menu: _MealMenu(
            onRepeat: () => repeatSection(section, title),
            onSaveAsMeal: () => _saveMealFromDay(meal),
          ),
        ),
      );
    }

    return [
      for (final section in _diary.sections)
        SliverToBoxAdapter(child: card(section)),
    ];
  }
}
