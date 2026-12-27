// Long-term storage study.
//
// Simulates several years of realistic daily app usage and measures what
// actually matters for the user:
//   - database file size on disk (MB)
//   - per-table row counts and space (via dbstat when available)
//   - compact JSON size and export time for the portable database rows
//     (preferences and photos excluded), plus indented JSON for comparison
//   - JSON backup restore/import time (real restoreFromBackup path)
//   - timing of the queries the app's screens actually run (calendar,
//     progress charts, workout detail, sleep dashboard, nutrition, AI chat)
//
// Run outside the regular suite. Use --plain-name S1 for the light scenario.
//
//   flutter test tool/benchmark/long_term_storage_study.dart
//
// Scenarios are synthetic but the volumes are grounded in real usage
// patterns (frequency per week, sets per workout, monitored nights, etc).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/models/nutrition/food.dart';
import 'package:workout_notes/models/nutrition/food_variant.dart';
import 'package:workout_notes/models/nutrition/meal_log_item.dart';
import 'package:workout_notes/models/nutrition/nutrition_values.dart';
import 'package:workout_notes/repositories/nutrition_repository.dart';
import 'package:workout_notes/utils/date_utils.dart';
import 'package:workout_notes/utils/nutrition_conversion.dart';

class Scenario {
  final String name;
  final int years;
  final double workoutsPerWeek;
  final int exercisesPerWorkout;
  final double setsPerExercise;
  final double sleepManualShare;
  final double monitorShare;
  final int monitorAvgMinutes;
  final double nutritionDaysPerWeek;
  final double mealsPerDay;
  final double itemsPerMeal;
  final double newFoodsPerDay;
  final double measurementsPerMonth;
  final double aiChatsPerWeek;
  final int chatMessagesPerConv;
  final int periodizationPlansPerYear;

  const Scenario({
    required this.name,
    required this.years,
    required this.workoutsPerWeek,
    required this.exercisesPerWorkout,
    required this.setsPerExercise,
    required this.sleepManualShare,
    required this.monitorShare,
    required this.monitorAvgMinutes,
    required this.nutritionDaysPerWeek,
    required this.mealsPerDay,
    required this.itemsPerMeal,
    required this.newFoodsPerDay,
    required this.measurementsPerMonth,
    required this.aiChatsPerWeek,
    required this.chatMessagesPerConv,
    required this.periodizationPlansPerYear,
  });
}

const _uuid = Uuid();
const _mealTypes = ['breakfast', 'lunch', 'dinner', 'snacks'];

String _iso(DateTime d) => d.toIso8601String();

double _round2(double v) => (v * 100).roundToDouble() / 100;

int _clampInt(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

/// Use a fresh batch per chunk so the benchmark never retains committed rows.
class _Writer {
  final Database db;
  late Batch _batch = db.batch();

  _Writer(this.db);

  Future<void> insert(String table, Map<String, Object?> row) async {
    _batch.insert(table, row);
    if (_batch.length >= 800) await flush();
  }

  Future<void> flush() async {
    if (_batch.length == 0) return;
    await _batch.commit(noResult: true);
    _batch = db.batch();
  }
}

class _Generator {
  final Database db;
  final Scenario s;
  final math.Random random;
  final DateTime endDate = DateTime.now();
  late final startDate = DateTime(
    endDate.year - s.years,
    endDate.month,
    endDate.day,
  );
  late final days = daysBetween(startDate, endDate);
  late final List<String> exerciseIds;
  final List<String> routineIds = [];

  _Generator(this.db, this.s, this.random);

  String _exerciseId() => exerciseIds[random.nextInt(exerciseIds.length)];

  DateTime _spreadDate(int index, int count) =>
      addDays(startDate, (days * index / count).floor());

  Future<void> run() async {
    final exercises = await db.query(
      'exercises',
      columns: ['id'],
      orderBy: 'id',
    );
    exerciseIds = [for (final row in exercises) row['id'] as String];
    await _seedRoutines();
    await _generateWorkouts();
    await _generateSleep();
    await _generateNutrition();
    await _generateMeasurements();
    await _generateGoals();
    await _generateAiChats();
    await _generatePeriodization();
    await _generateExtraSettings();
  }

  // -- routines -------------------------------------------------------------

  Future<void> _seedRoutines() async {
    final w = _Writer(db);
    const routines = [
      'Treino A - Empurrar',
      'Treino B - Puxar',
      'Treino C - Pernas',
    ];
    for (final rName in routines) {
      final rId = _uuid.v4();
      await w.insert('routines', {
        'id': rId,
        'name': rName,
        'notes': null,
        'created_at': _iso(startDate),
      });
      routineIds.add(rId);
      final dayId = _uuid.v4();
      await w.insert('routine_days', {
        'id': dayId,
        'routine_id': rId,
        'name': 'Dia principal',
        'notes': null,
        'order_index': 0,
      });
      for (var order = 0; order < 5; order++) {
        final reId = _uuid.v4();
        await w.insert('routine_exercises', {
          'id': reId,
          'routine_day_id': dayId,
          'exercise_id': _exerciseId(),
          'order_index': order,
          'superset_group_id': null,
          'rest_time_seconds': 90,
        });
        final nSets = 3 + random.nextInt(2);
        for (var i = 0; i < nSets; i++) {
          await w.insert('predefined_sets', {
            'id': _uuid.v4(),
            'routine_exercise_id': reId,
            'weight': i == 0 ? 40.0 : 60.0,
            'reps': 10,
            'distance': null,
            'time_seconds': null,
            'is_warmup': i == 0 ? 1 : 0,
            'order_index': i,
          });
        }
      }
    }
    await w.flush();
  }

  // -- workouts -------------------------------------------------------------

  Future<void> _generateWorkouts() async {
    final targetPerYear = s.workoutsPerWeek * 52;
    final totalTarget = (targetPerYear * s.years).round();
    final w = _Writer(db);

    var day = startDate;
    final end = endDate;
    var generated = 0;
    while (day.isBefore(end) && generated < totalTarget + 60) {
      var weekSessions = (s.workoutsPerWeek + (random.nextDouble() * 2 - 1))
          .round();
      weekSessions = _clampInt(
        weekSessions,
        1,
        (s.workoutsPerWeek + 2).round(),
      );
      if (random.nextDouble() < 0.03) weekSessions = 0; // vacation week
      final used = <int>{};
      for (var i = 0; i < weekSessions; i++) {
        int wd;
        do {
          wd = random.nextInt(7);
        } while (used.contains(wd));
        used.add(wd);
        final date = addDays(day, wd);
        if (date.isAfter(end)) break;
        await _insertWorkout(w, date, generated);
        generated++;
      }
      day = addDays(day, 7);
    }
    await w.flush();
  }

  Future<void> _insertWorkout(_Writer w, DateTime date, int idx) async {
    final workoutId = _uuid.v4();
    final startTime = DateTime(date.year, date.month, date.day, 18, 0);
    final duration = 45 + random.nextInt(40);
    final endTime = startTime.add(Duration(minutes: duration));
    final ageYears = daysBetween(startDate, date) / 365.25;
    final progressFactor = 1 + 0.12 * ageYears;

    await w.insert('workouts', {
      'id': workoutId,
      'date': dateKey(date),
      'start_time': _iso(startTime),
      'end_time': _iso(endTime),
      'duration_seconds': duration * 60,
      'estimated_calories': _round2(250 + random.nextDouble() * 250),
      'comment': random.nextDouble() < 0.25 ? 'Treino bom, foco total' : null,
      'feeling_rating': 3 + random.nextInt(3),
      'is_from_routine': random.nextDouble() < 0.6 ? 1 : 0,
      'routine_id': random.nextDouble() < 0.6
          ? routineIds[random.nextInt(routineIds.length)]
          : null,
      'pause_start_time': null,
      'created_at': _iso(startTime),
    });

    final nExercises = _clampInt(
      (s.exercisesPerWorkout + (random.nextDouble() * 2 - 1) * 2).round(),
      3,
      12,
    );
    final usedExercises = <String>{};
    for (var e = 0; e < nExercises; e++) {
      String exId;
      do {
        exId = _exerciseId();
      } while (usedExercises.contains(exId) && usedExercises.length < 10);
      usedExercises.add(exId);

      final entryId = _uuid.v4();
      await w.insert('exercise_entries', {
        'id': entryId,
        'workout_id': workoutId,
        'exercise_id': exId,
        'order_index': e,
        'superset_group_id': null,
        'notes': null,
        'rest_time_seconds': 90,
      });

      final nSets = _clampInt(
        (s.setsPerExercise + (random.nextDouble() * 2 - 1) * 1.2).round(),
        1,
        8,
      );
      final baseWeight = (20 + (idx % 7) * 12.5) * progressFactor;
      final isDeload = random.nextDouble() < 0.08;
      for (var setIdx = 0; setIdx < nSets; setIdx++) {
        final isWarmup = setIdx == 0 && random.nextDouble() < 0.35;
        final weight = isDeload
            ? baseWeight * 0.7
            : baseWeight * (1 + setIdx * 0.05);
        await w.insert('sets', {
          'id': _uuid.v4(),
          'exercise_entry_id': entryId,
          'weight': isWarmup ? _round2(weight * 0.5) : _round2(weight),
          'reps': isWarmup ? 8 + random.nextInt(4) : 8 + random.nextInt(7),
          'distance': null,
          'time_seconds': null,
          'is_complete': 1,
          'is_warmup': isWarmup ? 1 : 0,
          'rpe': random.nextDouble() < 0.5
              ? (6 + random.nextDouble() * 3).toStringAsFixed(1)
              : null,
          'comment': null,
          'order_index': setIdx,
        });
      }
    }
  }

  // -- sleep ----------------------------------------------------------------
  //
  // Since v39 the app only persists the nightly summary: segments and stage
  // epochs are transient calculation material consumed during import, so the
  // generator writes only sleep_entries + sleep_monitor_sessions (with the
  // aggregates the analysis used to produce).

  Future<void> _generateSleep() async {
    final w = _Writer(db);

    for (var i = 0; i < days; i++) {
      final date = addDays(startDate, i);
      if (random.nextDouble() >= s.sleepManualShare) continue;

      final sleepMinutes = 360 + random.nextInt(150);
      final bedtime = (22 * 60) + random.nextInt(120);
      final wakeTime = bedtime + sleepMinutes;
      final entryId = _uuid.v4();
      await w.insert('sleep_entries', {
        'id': entryId,
        'date': dateKey(date),
        'sleep_minutes': sleepMinutes,
        'actual_sleep_minutes': (sleepMinutes * 0.9).round(),
        'bedtime_minutes': bedtime % 1440,
        'wake_time_minutes': wakeTime % 1440,
        'comment': random.nextDouble() < 0.1 ? 'Dormi um pouco tarde' : null,
        'source': 'manual',
        'time_in_bed_minutes': (sleepMinutes * 1.05).round(),
        'estimated_sleep_minutes': null,
        'created_at': _iso(date.add(const Duration(hours: 8))),
      });

      if (random.nextDouble() >= s.monitorShare) continue;

      final sessionId = _uuid.v4();
      final startedAt = DateTime.utc(
        date.year,
        date.month,
        date.day,
        23,
        random.nextInt(60),
      );
      final totalMinutes =
          s.monitorAvgMinutes + (random.nextDouble() * 60 - 30).round();
      await w.insert('sleep_monitor_sessions', {
        'id': sessionId,
        'sleep_entry_id': entryId,
        'status': 'completed',
        'started_at': _iso(startedAt),
        'ended_at': _iso(startedAt.add(Duration(minutes: totalMinutes))),
        'alarm_at': _iso(startedAt.add(const Duration(minutes: 450))),
        'monitor_mode': 'alarm_without_mission',
        'mission_type': null,
        'alarm_dismiss_method': random.nextDouble() < 0.7
            ? 'snoozed'
            : 'dismissed',
        'alarm_dismissed_at': _iso(startedAt.add(const Duration(minutes: 455))),
        'utc_offset_start_minutes': -180,
        'utc_offset_end_minutes': -180,
        'sensor_mode': 'audio',
        'algorithm_version': '3.1.0',
        'time_in_bed_minutes': totalMinutes,
        'quiet_minutes': (totalMinutes * 0.85).round(),
        'noisy_minutes': (totalMinutes * 0.15).round(),
        'estimated_sleep_minutes': (totalMinutes * 0.92).round(),
        'noise_event_count': random.nextInt(30),
        'signal_quality_score': _round2(0.6 + random.nextDouble() * 0.35),
        'analysis_status': 'complete',
        'sleep_onset_at': _iso(startedAt.add(const Duration(minutes: 12))),
        'final_wake_at': _iso(startedAt.add(const Duration(minutes: 450))),
        'sleep_latency_minutes': 8 + random.nextInt(20),
        'awake_minutes': (totalMinutes * 0.08).round(),
        'sleeping_minutes': (totalMinutes * 0.92).round(),
        'deep_sleep_minutes': (totalMinutes * 0.2).round(),
        'unknown_minutes': random.nextInt(5),
        'awakening_count': random.nextInt(6),
        'sleep_efficiency': _round2(0.8 + random.nextDouble() * 0.15),
        'stage_confidence': _round2(0.75 + random.nextDouble() * 0.2),
        'stage_algorithm_version': '3.1.0',
        'end_reason': 'alarm',
        'created_at': _iso(startedAt),
      });
    }
    await w.flush();
  }

  // -- nutrition ------------------------------------------------------------

  Future<void> _generateNutrition() async {
    final w = _Writer(db);
    final catalog = <(Food, FoodVariant)>[];
    const catalogCount = 120;
    const foodNames = <String>[
      'Arroz branco',
      'Feijão preto',
      'Frango grelhado',
      'Ovo cozido',
      'Banana',
      'Maçã',
      'Aveia',
      'Whey protein',
      'Batata doce',
      'Brócolis',
      'Iogurte natural',
      'Pão integral',
      'Café',
      'Azeite',
      'Amendoim',
      'Queijo minas',
      'Carne moída',
      'Salmão',
      'Atum',
      'Abacate',
      'Mamão',
      'Manga',
      'Cenoura',
      'Alface',
      'Tomate',
      'Peito de peru',
      'Leite desnatado',
      'Tapioca',
      'Granola',
      'Castanhas',
      'Suco de laranja',
      'Cuscuz',
      'Farinha de mandioca',
      'Café com leite',
      'Pão francês',
    ];

    Future<void> addFood() async {
      final name = foodNames[catalog.length % foodNames.length];
      final number = catalog.length + 1;
      final food = Food(
        id: _uuid.v4(),
        source: FoodSource.openFoodFacts,
        externalId: 'off_$number',
        name: name,
        searchName: name.toLowerCase(),
        brand: random.nextDouble() < 0.3 ? 'Marca genérica' : null,
        barcode: random.nextDouble() < 0.5 ? '789${1000000000 + number}' : null,
        fetchedAt: startDate,
        isFavorite: random.nextDouble() < 0.1,
      );
      final variant = FoodVariant(
        id: _uuid.v4(),
        foodId: food.id,
        label: 'Padrão',
        referenceAmount: 100,
        referenceUnit: 'g',
        values: NutritionValues(
          calories: (50 + random.nextInt(300)).toDouble(),
          proteinG: _round2(random.nextDouble() * 25),
          carbsG: _round2(random.nextDouble() * 60),
          fatG: _round2(random.nextDouble() * 25),
          saturatedFatG: _round2(random.nextDouble() * 8),
          monounsaturatedFatG: _round2(random.nextDouble() * 6),
          polyunsaturatedFatG: _round2(random.nextDouble() * 6),
          transFatG: _round2(random.nextDouble()),
          fiberG: _round2(random.nextDouble() * 8),
          sugarsG: _round2(random.nextDouble() * 12),
          sodiumMg: (100 + random.nextInt(800)).toDouble(),
          potassiumMg: (50 + random.nextInt(600)).toDouble(),
          calciumMg: (10 + random.nextInt(200)).toDouble(),
          ironMg: _round2(random.nextDouble() * 5),
          magnesiumMg: (5 + random.nextInt(80)).toDouble(),
          zincMg: _round2(random.nextDouble() * 4),
          vitaminAUg: (0 + random.nextInt(300)).toDouble(),
          vitaminCMg: _round2(random.nextDouble() * 40),
          vitaminDUg: _round2(random.nextDouble()),
          vitaminB12Ug: _round2(random.nextDouble() * 2),
        ),
        isEstimated: random.nextDouble() < 0.2,
      );
      catalog.add((food, variant));
      await w.insert('foods', food.toMap());
      await w.insert('food_variants', variant.toMap());
      await w.insert('food_servings', {
        'id': _uuid.v4(),
        'food_variant_id': variant.id,
        'label': '100 g',
        'quantity': 1,
        'unit': 'g',
        'grams_equivalent': 100,
        'ml_equivalent': null,
      });
      await w.insert('food_servings', {
        'id': _uuid.v4(),
        'food_variant_id': variant.id,
        'label': '1 porção',
        'quantity': 1,
        'unit': 'porção',
        'grams_equivalent': 120,
        'ml_equivalent': null,
      });
    }

    while (catalog.length < catalogCount) {
      await addFood();
    }

    var loggedDays = 0;
    for (var i = 0; i < days; i++) {
      final date = addDays(startDate, i);
      if (random.nextDouble() > s.nutritionDaysPerWeek / 7) continue;
      loggedDays++;
      final neededFoods =
          catalogCount + (loggedDays * s.newFoodsPerDay).round();
      while (catalog.length < neededFoods) {
        await addFood();
      }

      final nMeals = _clampInt(s.mealsPerDay.round(), 1, 4);
      for (var m = 0; m < nMeals; m++) {
        final mealLogId = _uuid.v4();
        await w.insert('meal_logs', {
          'id': mealLogId,
          'date': dateKey(date),
          'meal_type': _mealTypes[m],
          'name': null,
          'notes': null,
          'created_at': _iso(date),
        });
        final nItems = _clampInt(s.itemsPerMeal.round(), 1, 5);
        for (var it = 0; it < nItems; it++) {
          final (food, variant) = catalog[random.nextInt(catalog.length)];
          final item = MealLogItem.fromFood(
            id: _uuid.v4(),
            mealLogId: mealLogId,
            createdAt: date,
            food: food,
            variant: variant,
            conversion: NutritionConversion(
              quantity: _round2(50 + random.nextDouble() * 300),
              unit: 'g',
              referenceAmount: variant.referenceAmount,
              referenceUnit: variant.referenceUnit,
            ),
          );
          await w.insert('meal_log_items', item.toMap());
        }
      }
    }
    await w.flush();
  }

  // -- body measurements -----------------------------------------------------

  Future<void> _generateMeasurements() async {
    final w = _Writer(db);
    final total = (s.measurementsPerMonth * 12 * s.years).round();
    final types = ['weight', 'waist', 'chest', 'arm_left', 'arm_right'];
    var weight = 92.0;
    for (var i = 0; i < total; i++) {
      final date = _spreadDate(i, total);
      final type = types[i % types.length];
      if (type == 'weight') {
        weight = math.max(78.0, weight - 0.45 + (random.nextDouble() - 0.5));
      }
      final value = type == 'weight'
          ? _round2(weight)
          : _round2(30 + random.nextDouble() * 60);
      await w.insert('body_measurements', {
        'id': _uuid.v4(),
        'type': type,
        'value': value,
        'unit': type == 'weight' ? 'kg' : 'cm',
        'date': dateKey(date),
        'comment': null,
        'time_of_day': 'morning',
        'is_fasted': random.nextDouble() < 0.7 ? 1 : 0,
        'photos_paths': null,
        'side': type.startsWith('arm_') ? type.substring(4) : null,
        'created_at': _iso(date),
      });
    }
    await w.flush();
  }

  // -- goals ----------------------------------------------------------------

  Future<void> _generateGoals() async {
    final w = _Writer(db);
    final nowIso = _iso(endDate);
    await w.insert('user_goals', {
      'id': _uuid.v4(),
      'title': 'Perder gordura corporal',
      'scope': 'body',
      'metric': 'body_fat',
      'period': 'weekly',
      'target_value': 15,
      'created_at': nowIso,
      'is_active': 1,
      'color': 4280391411,
    });
    await w.insert('user_goals', {
      'id': _uuid.v4(),
      'title': 'Aumentar volume semanal',
      'scope': 'workout',
      'metric': 'volume',
      'period': 'weekly',
      'target_value': 30000,
      'created_at': nowIso,
      'is_active': 1,
      'color': 4283215696,
    });
    await w.insert('user_goals', {
      'id': _uuid.v4(),
      'title': 'Dormir 8h por noite',
      'scope': 'sleep',
      'metric': 'sleep_minutes',
      'period': 'daily',
      'target_value': 480,
      'created_at': nowIso,
      'is_active': 1,
      'color': 4288319086,
    });
    await w.flush();
  }

  // -- AI chat ---------------------------------------------------------------

  Future<void> _generateAiChats() async {
    final w = _Writer(db);
    final weeks = s.years * 52;
    final totalChats = (s.aiChatsPerWeek * weeks).round();
    for (var c = 0; c < totalChats; c++) {
      final threadId = _uuid.v4();
      final threadDate = _spreadDate(c, totalChats);
      final nMessages = s.chatMessagesPerConv;
      await w.insert('ai_chat_threads', {
        'id': threadId,
        'title': c % 5 == 0 ? 'Ajuste de treino' : 'Dúvida sobre progresso',
        'created_at': _iso(threadDate),
        'updated_at': _iso(threadDate.add(const Duration(hours: 1))),
        'last_message_preview': 'Entendi! Vamos ajustar o volume...',
        'archived': c % 20 == 0 ? 1 : 0,
        'is_pinned': c % 50 == 0 ? 1 : 0,
      });
      for (var m = 0; m < nMessages; m++) {
        final isUser = m % 2 == 0;
        final hasToolCall = !isUser && m % 3 == 0;
        await w.insert('ai_chat_messages', {
          'id': _uuid.v4(),
          'thread_id': threadId,
          'role': isUser ? 'user' : 'assistant',
          'content': isUser
              ? 'Quanto evoluiu meu supino nos últimos 3 meses?'
              : hasToolCall
              ? null
              : 'Seu supino evoluiu X% nas últimas 12 semanas. Os dados mostram progressão consistente de carga.',
          'tool_call_id': hasToolCall ? _uuid.v4() : null,
          'tool_name': hasToolCall ? 'get_exercise_history' : null,
          'tool_calls_json': hasToolCall
              ? jsonEncode([
                  {
                    'id': _uuid.v4(),
                    'type': 'function',
                    'function': {
                      'name': 'get_exercise_history',
                      'arguments': '{"exercise_id":"ex1"}',
                    },
                  },
                ])
              : null,
          'attachments_json': null,
          'created_at': _iso(threadDate.add(Duration(minutes: m * 4))),
        });
        if (hasToolCall && m + 1 < nMessages) {
          await w.insert('ai_chat_messages', {
            'id': _uuid.v4(),
            'thread_id': threadId,
            'role': 'tool',
            'content': '{"ok":true,"data":{"max_weight":120,"sessions":42}}',
            'tool_call_id': null,
            'tool_name': null,
            'tool_calls_json': null,
            'attachments_json': null,
            'created_at': _iso(threadDate.add(Duration(minutes: m * 4 + 1))),
          });
        }
      }
    }
    await w.flush();
  }

  // -- periodization ---------------------------------------------------------

  Future<void> _generatePeriodization() async {
    final w = _Writer(db);
    final totalPlans = s.periodizationPlansPerYear * s.years;
    for (var p = 0; p < totalPlans; p++) {
      final planId = _uuid.v4();
      final planStart = _spreadDate(p, totalPlans);
      final planEnd = addDays(planStart, 120);
      final nowIso = _iso(planStart);
      await w.insert('periodization_plans', {
        'id': planId,
        'name': 'Plano ${p + 1} - Hipertrofia',
        'start_date': dateKey(planStart),
        'end_date': dateKey(planEnd),
        'status': p == totalPlans - 1 ? 'active' : 'completed',
        'notes': 'Foco em volume',
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      for (var ph = 0; ph < 4; ph++) {
        final phaseId = _uuid.v4();
        final phaseStart = addDays(planStart, ph * 30);
        final phaseEnd = addDays(phaseStart, 30);
        await w.insert('periodization_phases', {
          'id': phaseId,
          'plan_id': planId,
          'name': 'Fase ${ph + 1}',
          'template_key': 'hypertrophy',
          'color': 4280391411 + ph,
          'start_date': dateKey(phaseStart),
          'end_date': dateKey(phaseEnd),
          'intent': 'volume',
          'order_index': ph,
          'created_at': _iso(phaseStart),
          'updated_at': _iso(phaseStart),
        });
        await w.insert('phase_targets', {
          'id': _uuid.v4(),
          'phase_id': phaseId,
          'nutrition_json': jsonEncode({'calories': 2500, 'protein_g': 180}),
          'training_json': jsonEncode({
            'weekly_volume': 30000,
            'days_per_week': 4,
          }),
          'body_json': jsonEncode({'weight': 84}),
          'sleep_json': jsonEncode({'sleep_minutes': 480}),
          'version': 1,
          'valid_from': dateKey(phaseStart),
          'created_at': _iso(phaseStart),
        });
        for (var wk = 0; wk < 4; wk++) {
          final weekStart = addDays(phaseStart, wk * 7);
          if (weekStart.isAfter(endDate)) break;
          await w.insert('periodization_checkins', {
            'id': _uuid.v4(),
            'phase_id': phaseId,
            'week_start': dateKey(weekStart),
            'energy': 3 + random.nextInt(3),
            'hunger': 3 + random.nextInt(3),
            'recovery': 3 + random.nextInt(3),
            'performance': 'estável',
            'decision': 'manter',
            'notes': random.nextDouble() < 0.2
                ? 'Semana puxada no trabalho'
                : null,
            'metrics_json': jsonEncode({
              'weight': _round2(80 + random.nextDouble() * 5),
              'waist': _round2(85 + random.nextDouble() * 5),
            }),
            'targets_snapshot_json': jsonEncode({
              'calories': 2500,
              'protein_g': 180,
            }),
            'created_at': _iso(weekStart),
          });
        }
      }
    }
    await w.flush();
  }

  Future<void> _generateExtraSettings() async {
    await db.insert('app_settings', {
      'key': 'last_backup_at',
      'value': _iso(endDate),
    });
  }
}

// ---------------------------------------------------------------------------
// Measurements
// ---------------------------------------------------------------------------

Future<Map<String, int>> _rowCounts(Database db) async {
  final tables = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  final counts = <String, int>{};
  for (final row in tables) {
    final name = row['name'] as String;
    final c = await db.rawQuery('SELECT COUNT(*) c FROM "$name"');
    counts[name] = Sqflite.firstIntValue(c) ?? 0;
  }
  return counts;
}

Future<Map<String, int>> _tableBytes(Database db) async {
  try {
    final rows = await db.rawQuery(
      'SELECT name, SUM(pgsize) AS bytes FROM dbstat WHERE aggregate=TRUE GROUP BY name',
    );
    return {
      for (final r in rows) r['name'] as String: (r['bytes'] as int?) ?? 0,
    };
  } catch (_) {
    return {};
  }
}

String _fmtBytes(int bytes) {
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _fmtMs(Duration d) {
  final ms = d.inMicroseconds / 1000;
  if (ms >= 10000) return '${(ms / 1000).toStringAsFixed(1)} s';
  return '${ms.toStringAsFixed(ms < 10 ? 2 : 0)} ms';
}

Future<Duration> _timed(Future<void> Function() fn) async {
  final sw = Stopwatch()..start();
  await fn();
  sw.stop();
  return sw.elapsed;
}

Future<String?> _mostUsedExercise(Database db) async {
  final rows = await db.rawQuery('''
    SELECT ee.exercise_id, COUNT(*) c
    FROM sets s JOIN exercise_entries ee ON s.exercise_entry_id = ee.id
    GROUP BY ee.exercise_id ORDER BY c DESC LIMIT 1
  ''');
  return rows.isEmpty ? null : rows.first['exercise_id'] as String?;
}

Future<String?> _recentWorkout(Database db) async {
  final rows = await db.query(
    'workouts',
    columns: ['id'],
    orderBy: 'date DESC',
    limit: 1,
  );
  return rows.isEmpty ? null : rows.first['id'] as String?;
}

Future<String?> _biggestThread(Database db) async {
  final rows = await db.rawQuery('''
    SELECT thread_id, COUNT(*) c FROM ai_chat_messages
    GROUP BY thread_id ORDER BY c DESC LIMIT 1
  ''');
  return rows.isEmpty ? null : rows.first['thread_id'] as String?;
}

void main() {
  sqfliteFfiInit();

  const scenarios = <Scenario>[
    Scenario(
      name: 'S1 Leve (1 ano)',
      years: 1,
      workoutsPerWeek: 2,
      exercisesPerWorkout: 5,
      setsPerExercise: 3,
      sleepManualShare: 0.82,
      monitorShare: 0.0,
      monitorAvgMinutes: 0,
      nutritionDaysPerWeek: 2,
      mealsPerDay: 3,
      itemsPerMeal: 2,
      newFoodsPerDay: 0.5,
      measurementsPerMonth: 1,
      aiChatsPerWeek: 1,
      chatMessagesPerConv: 5,
      periodizationPlansPerYear: 1,
    ),
    Scenario(
      name: 'S2 Moderado (3 anos)',
      years: 3,
      workoutsPerWeek: 3,
      exercisesPerWorkout: 6,
      setsPerExercise: 3.5,
      sleepManualShare: 0.98,
      monitorShare: 0.25,
      monitorAvgMinutes: 390,
      nutritionDaysPerWeek: 5,
      mealsPerDay: 3,
      itemsPerMeal: 2.5,
      newFoodsPerDay: 1,
      measurementsPerMonth: 2,
      aiChatsPerWeek: 3,
      chatMessagesPerConv: 6,
      periodizationPlansPerYear: 2,
    ),
    Scenario(
      name: 'S3 Pesado (5 anos)',
      years: 5,
      workoutsPerWeek: 4.5,
      exercisesPerWorkout: 7,
      setsPerExercise: 3.5,
      sleepManualShare: 1.0,
      monitorShare: 0.55,
      monitorAvgMinutes: 420,
      nutritionDaysPerWeek: 6,
      mealsPerDay: 3.5,
      itemsPerMeal: 3,
      newFoodsPerDay: 2,
      measurementsPerMonth: 4.3,
      aiChatsPerWeek: 5,
      chatMessagesPerConv: 8,
      periodizationPlansPerYear: 2,
    ),
    Scenario(
      name: 'S4 Extremo (10 anos)',
      years: 10,
      workoutsPerWeek: 6,
      exercisesPerWorkout: 7,
      setsPerExercise: 4,
      sleepManualShare: 1.0,
      monitorShare: 0.75,
      monitorAvgMinutes: 450,
      nutritionDaysPerWeek: 7,
      mealsPerDay: 4,
      itemsPerMeal: 3.5,
      newFoodsPerDay: 3,
      measurementsPerMonth: 6.5,
      aiChatsPerWeek: 7,
      chatMessagesPerConv: 10,
      periodizationPlansPerYear: 3,
    ),
  ];

  for (final scenario in scenarios) {
    test(
      scenario.name,
      () => _runScenario(scenario),
      timeout: const Timeout(Duration(minutes: 45)),
    );
  }
}

Future<void> _runScenario(Scenario scenario) async {
  final dir = await Directory.systemTemp.createTemp('wn_storage_study');
  addTearDown(() async {
    DatabaseHelper.overrideDatabase = null;
    await dir.delete(recursive: true);
  });

  Future<Database> open(String name) async {
    final db = await databaseFactoryFfi.openDatabase(
      p.join(dir.path, name),
      options: DatabaseHelper.openOptions,
    );
    addTearDown(db.close);
    DatabaseHelper.overrideDatabase = db;
    return db;
  }

  final db = await open('study.db');
  final generator = _Generator(
    db,
    scenario,
    math.Random(42 + scenario.years * 7),
  );
  final generation = await _timed(generator.run);
  final counts = await _rowCounts(db);
  final bytes = await _tableBytes(db);
  final dbSize = await File(db.path).length();
  final app = DatabaseHelper.instance;
  final queries = await _measureQueries(db, generator.endDate);

  final export = Stopwatch()..start();
  final data = await app.exportImportRepo.exportAllData();
  final compact = utf8.encode(jsonEncode(data)).length;
  export.stop();
  final indented = utf8
      .encode(const JsonEncoder.withIndent('  ').convert(data))
      .length;

  final restored = await open('restore.db');
  final restore = Stopwatch()..start();
  final rows = await app.exportImportRepo.restoreFromBackup(data);
  restore.stop();
  final expected = (data['record_counts'] as Map).values.cast<int>().reduce(
    (a, b) => a + b,
  );
  expect(rows, expected);
  expect(await restored.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  final restoredSize = await File(restored.path).length();

  final report = StringBuffer()
    ..writeln('RESULT: ${scenario.name}')
    ..writeln(
      'Banco: ${_fmtBytes(dbSize)}, ${counts.values.reduce((a, b) => a + b)} linhas, gerado em ${_fmtMs(generation)}',
    )
    ..writeln(
      'Backup JSON compacto: ${_fmtBytes(compact)} (${_fmtMs(export.elapsed)})',
    )
    ..writeln(
      'JSON indentado: ${_fmtBytes(indented)} (${(indented / compact).toStringAsFixed(2)}x)',
    )
    ..writeln(
      'Restore: ${_fmtMs(restore.elapsed)} para $rows linhas, banco de ${_fmtBytes(restoredSize)}',
    )
    ..writeln('Maiores tabelas e índices (top 12):');
  final entries = (bytes.isEmpty ? counts : bytes).entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final entry in entries.take(12)) {
    final size = bytes.isEmpty
        ? ''
        : '${_fmtBytes(entry.value)}  ${(entry.value * 100 / dbSize).toStringAsFixed(1)}%  ';
    final count = counts[entry.key];
    report.writeln(
      '  ${entry.key.padRight(32)} $size${count == null ? '' : '$count linhas'}',
    );
  }
  report.writeln('Consultas (segunda execução, cache quente):');
  for (final entry in queries.entries) {
    report.writeln('  ${entry.key.padRight(36)} ${_fmtMs(entry.value)}');
  }
  // ignore: avoid_print
  print(report);
}

Future<Map<String, Duration>> _measureQueries(Database db, DateTime now) async {
  final app = DatabaseHelper.instance;
  final workout = app.workoutRepo;
  final analytics = app.analyticsRepo;
  final nutrition = app.nutritionRepo;
  final exerciseId = await _mostUsedExercise(db);
  final workoutId = await _recentWorkout(db);
  final threadId = await _biggestThread(db);
  // The generator ends before today. Measure an actual diary day.
  final lastMeal = (await db.query(
    'meal_logs',
    columns: ['date'],
    orderBy: 'date DESC',
    limit: 1,
  )).single;
  final day = lastMeal['date'] as String;
  final end = DateTime.parse(day);

  final queries = <String, Future<void> Function()>{
    'calendário (mês)': () => workout.getWorkoutsByMonth(now.year, now.month),
    'categorias (mês)': () =>
        workout.getWorkoutCategoriesByDate(now.year, now.month),
    if (exerciseId != null)
      'histórico do exercício': () => analytics.getExerciseHistory(exerciseId),
    'peso e volume': analytics.getBodyWeightWithVolume,
    'treinos recentes (3)': () =>
        app.strengthRepo.loadFinishedWorkouts(limit: 3),
    'treinos de força (todos)': () => app.strengthRepo.loadFinishedWorkouts(),
    'frequência de treinos': () => app.strengthRepo.loadWorkoutStamps(),
    if (workoutId != null)
      'treino e séries': () async {
        await workout.getWorkout(workoutId);
        await workout.getExercisesWithSets(workoutId);
      },
    'painel do sono': () => app.sleepRepo.getDashboardStats(),
    'noites recentes (20)': () =>
        app.sleepMonitorRepo.getNightSummaries(limit: 20),
    'diário de refeições': () => nutrition.getDayMeals(day),
    'resumo nutricional do dia': () => nutrition.getDailySummary(day),
    'nutrição (30 dias)': () => nutrition.getDailyNutritionHistoryForRange(
      startDate: addDays(end, -29),
      endDate: end,
    ),
    if (threadId != null)
      'mensagens de IA': () =>
          app.aiChatRepo.getAiChatMessagesPage(threadId, limit: 50),
  };
  for (final query in queries.values) {
    await query();
  }
  return {
    for (final entry in queries.entries) entry.key: await _timed(entry.value),
  };
}
