import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/l10n/exercise_locale_helper.dart';

/// Model representing an exercise with its sets during an active workout.
class ExerciseWithSets {
  final String entryId;
  final String exerciseId;
  final String name;
  final String? localeKey;
  final String exerciseType;
  final String? categoryId;
  final String categoryName;
  final bool isAerobic;
  final Color categoryColor;
  final double weightIncrement;
  final List<Map<String, dynamic>> sets;
  final int restTimeSeconds;

  ExerciseWithSets({
    required this.entryId,
    required this.exerciseId,
    required this.name,
    this.localeKey,
    required this.exerciseType,
    this.categoryId,
    this.isAerobic = false,
    required this.categoryName,
    required this.categoryColor,
    this.weightIncrement = 1,
    List<Map<String, dynamic>>? sets,
    this.restTimeSeconds = 90,
  }) : sets = sets ?? [];

  String localizedName(AppLocalizations loc) =>
      ExerciseLocaleHelper.exerciseNameFromKey(loc, localeKey, name);

  String localizedCategory(AppLocalizations loc) =>
      ExerciseLocaleHelper.categoryNameFromId(loc, categoryId, categoryName);

  int get completedSets =>
      sets.where((s) => (s['is_complete'] as int?) == 1).length;
}

/// Volume comparison for a strength exercise in the active workout.
class ExerciseVolumeComparison {
  final double currentVolume;
  final double lastVolume;

  const ExerciseVolumeComparison({
    required this.currentVolume,
    required this.lastVolume,
  });

  double get delta => currentVolume - lastVolume;

  double? get deltaPercent =>
      lastVolume > 0 ? (delta / lastVolume) * 100 : null;
}

/// Volume comparison grouped by exercise category/muscle group.
class CategoryVolumeComparison {
  final String categoryId;
  final String categoryName;
  final Color categoryColor;
  final double currentVolume;
  final double lastVolume;

  const CategoryVolumeComparison({
    required this.categoryId,
    required this.categoryName,
    required this.categoryColor,
    required this.currentVolume,
    required this.lastVolume,
  });

  double get delta => currentVolume - lastVolume;

  double? get deltaPercent =>
      lastVolume > 0 ? (delta / lastVolume) * 100 : null;
}
