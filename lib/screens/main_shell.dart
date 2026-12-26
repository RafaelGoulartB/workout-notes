import 'dart:async';

import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/main.dart';
import 'package:workout_notes/screens/nutrition/nutrition_home_screen.dart';
import 'package:workout_notes/screens/planning/periodization_home_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_tracker_screen.dart';
import 'package:workout_notes/screens/today/today_screen.dart';
import 'package:workout_notes/screens/workout/workout_home_screen.dart';
import 'package:workout_notes/utils/date_utils.dart';

/// Primary application navigation. Each tab keeps its own navigation state
/// while the user switches between home, workout, sleep, nutrition and progress
/// (plan + body measurements). Optional sections (e.g. Progress) can be
/// hidden from settings.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _selectedIndex = 0;
  int _revision = 0;
  DateTime _today = dayOf(DateTime.now());
  Timer? _midnight;
  late final AppLifecycleListener _lifecycle;

  void _checkDate() {
    final now = DateTime.now();
    final today = dayOf(now);
    if (_today != today) {
      _today = today;
      _selectTab(_selectedIndex);
    }
    _midnight?.cancel();
    _midnight = Timer(addDays(today, 1).difference(now), _checkDate);
  }

  late final Map<int, Widget> _builtTabs = <int, Widget>{
    0: const TodayScreen(),
  };

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final previous = _today;
        _checkDate();
        if (previous == _today && _selectedIndex == 0) _selectTab(0);
      },
    );
    _checkDate();
    WorkoutNotesApp.sections.addListener(_onSectionsChanged);
  }

  @override
  void dispose() {
    WorkoutNotesApp.sections.removeListener(_onSectionsChanged);
    _lifecycle.dispose();
    _midnight?.cancel();
    super.dispose();
  }

  void _onSectionsChanged() {
    if (!mounted) return;
    setState(() {
      if (!WorkoutNotesApp.sections.planEnabled && _selectedIndex == 4) {
        _selectedIndex = 0;
        _builtTabs[0] = _createTab(0, ++_revision);
      }
    });
  }

  Widget _createTab(int index, int revision) => switch (index) {
    0 => TodayScreen(refreshToken: revision),
    1 => WorkoutHomeScreen(refreshToken: revision),
    2 => SleepTrackerScreen(refreshToken: revision),
    3 => NutritionHomeScreen(refreshToken: revision),
    4 => PeriodizationHomeScreen(refreshToken: revision),
    _ => const SizedBox.shrink(),
  };

  void _selectTab(int index) {
    setState(() {
      _selectedIndex = index;
      // Same widget type and slot retain the tab's state. Refresh just the
      // visible dashboard to pick up edits made from another feature.
      _builtTabs[index] = _createTab(index, ++_revision);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final planEnabled = WorkoutNotesApp.sections.planEnabled;
    final compact =
        planEnabled ||
        MediaQuery.sizeOf(context).width / (planEnabled ? 5 : 4) <
            MediaQuery.textScalerOf(context).scale(12) * 6.5;
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        // A hidden tab keeps its state, but its tickers (pulsing dots, clocks)
        // are muted so it does not keep drawing frames in the background.
        // Services and timers that track a session are not affected.
        children: List<Widget>.generate(
          planEnabled ? 5 : 4,
          (index) => TickerMode(
            enabled: index == _selectedIndex,
            child: _builtTabs[index] ?? const SizedBox.shrink(),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectTab,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: loc.tabHome,
          ),
          NavigationDestination(
            icon: const Icon(Icons.fitness_center_outlined),
            selectedIcon: const Icon(Icons.fitness_center),
            label: loc.tabWorkout,
          ),
          NavigationDestination(
            icon: const Icon(Icons.nightlight_outlined),
            selectedIcon: const Icon(Icons.nightlight_round),
            label: loc.tabSleep,
          ),
          NavigationDestination(
            icon: const Icon(Icons.restaurant_outlined),
            selectedIcon: const Icon(Icons.restaurant),
            label: compact ? loc.tabNutritionShort : loc.tabNutrition,
          ),
          if (planEnabled)
            NavigationDestination(
              icon: const Icon(Icons.view_timeline_outlined),
              selectedIcon: const Icon(Icons.view_timeline),
              label: loc.tabPlan,
            ),
        ],
      ),
    );
  }
}
