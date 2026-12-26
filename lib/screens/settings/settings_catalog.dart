import 'package:flutter/material.dart';
import 'package:workout_notes/database/database_helper.dart';
import 'package:workout_notes/screens/nutrition/nutrition_settings_screen.dart';
import 'package:workout_notes/screens/settings/ai_coach_settings_screen.dart';
import 'package:workout_notes/screens/settings/data_privacy_screen.dart';
import 'package:workout_notes/screens/settings/general_settings_screen.dart';
import 'package:workout_notes/screens/settings/plan_settings_screen.dart';
import 'package:workout_notes/screens/settings/settings_entry.dart';
import 'package:workout_notes/screens/settings/workout_settings_screen.dart';
import 'package:workout_notes/screens/sleep/sleep_settings_screen.dart';

export 'package:workout_notes/screens/settings/settings_entry.dart';

List<SettingsMatch> searchSettings(String query) =>
    findSettings(settingsCatalog, query);

final settingsCatalog = <SettingsGroup>[
  (
    title: (l) => l.settingsAppPreferencesSection,
    entries: [
      SettingsEntry(
        Icons.tune_rounded,
        (l) => l.settingsGeneralTitle,
        subtitle: (l) => l.settingsGeneralSubtitle,
        aliases: 'geral general aparência appearance',
        page: (_) => const GeneralSettingsScreen(),
        children: [
          SettingsEntry(
            Icons.dark_mode_outlined,
            (l) => l.settingsThemeMode,
            aliases:
                'escuro claro sistema dark light system noturno night preto black',
          ),
          SettingsEntry(
            Icons.palette_outlined,
            (l) => l.settingsThemeColor,
            aliases: 'accent colour destaque paleta',
          ),
          SettingsEntry(
            Icons.language_outlined,
            (l) => l.settingsLanguage,
            aliases: 'português inglês portuguese english língua pt br en',
          ),
        ],
      ),
    ],
  ),
  (
    title: (l) => l.settingsBySectionTitle,
    entries: [
      SettingsEntry(
        Icons.fitness_center_outlined,
        (l) => l.tabWorkout,
        screenTitle: (l) => l.settingsWorkoutTitle,
        subtitle: (l) => l.settingsWorkoutSubtitle,
        aliases: 'musculação academia strength gym',
        page: (_) => const WorkoutSettingsScreen(),
        children: [
          SettingsEntry(
            Icons.straighten,
            (l) => l.settingsUnitSystem,
            aliases:
                'kg cm lbs peso weight métrico metric imperial libras pounds',
          ),
          SettingsEntry(
            Icons.timer_outlined,
            (l) => l.settingsDefaultRest,
            aliases: 'intervalo pausa temporizador timer break',
          ),
          SettingsEntry(
            Icons.play_circle_outline,
            (l) => l.settingsAutoStartRest,
            aliases: 'descanso automático série temporizador',
          ),
          SettingsEntry(
            Icons.av_timer,
            (l) => l.settingsAutoStartWorkoutTimer,
            aliases: 'cronômetro stopwatch temporizador',
          ),
          SettingsEntry(
            Icons.lightbulb_outline,
            (l) => l.settingsKeepScreenOn,
            aliases: 'display acesa desligar bloqueio lock awake',
          ),
          for (final title in <SettingsLabel>[
            (l) => l.settingsRestTimerNotif,
            (l) => l.settingsWorkoutTimerNotif,
          ])
            SettingsEntry(
              Icons.notifications_outlined,
              title,
              aliases:
                  'notificação notificações notification notifications som sound vibração vibrar vibration alertas',
            ),
        ],
      ),
      SettingsEntry(
        Icons.nightlight_outlined,
        (l) => l.tabSleep,
        screenTitle: (l) => l.sleepSettingsTitle,
        subtitle: (l) => l.settingsSleepSubtitle,
        page: (_) => const SleepSettingsScreen(),
        children: [
          SettingsEntry(
            Icons.track_changes_rounded,
            (l) => l.sleepGoalTitle,
            aliases: 'duração horas duration hours',
          ),
          SettingsEntry(
            Icons.analytics_outlined,
            (l) => l.sleepDiagnosticTitle,
            aliases: 'monitoramento monitoring',
          ),
          SettingsEntry(
            Icons.auto_awesome_rounded,
            (l) => l.sleepSmartWakeTitle,
            aliases: 'alarme alarm janela window sensibilidade sensitivity',
          ),
          SettingsEntry(
            Icons.volume_up_rounded,
            (l) => l.alarmRampTitle,
            aliases: 'alarme alarm gradual som sound',
          ),
          SettingsEntry(
            Icons.campaign_outlined,
            (l) => l.alarmRampBoost,
            aliases: 'alarme alarm boost',
          ),
          SettingsEntry(
            Icons.snooze_rounded,
            (l) => l.sleepSettingsSnoozeToggle,
            aliases: 'alarme alarm adiar',
          ),
          SettingsEntry(
            Icons.timer_outlined,
            (l) => l.alarmMaxSnoozes,
            aliases: 'alarme alarm limite limit',
          ),
          SettingsEntry(
            Icons.qr_code_scanner_rounded,
            (l) => l.sleepMissionToggle,
            aliases: 'alarme alarm despertador qr code escanear scan',
          ),
        ],
      ),
      SettingsEntry(
        Icons.restaurant_outlined,
        (l) => l.tabNutrition,
        screenTitle: (l) => l.nutritionSettingsTitle,
        subtitle: (l) => l.settingsNutritionSubtitle,
        aliases: 'nutrição dieta diet comida food',
        page: (_) => NutritionSettingsScreen(
          repository: DatabaseHelper.instance.nutritionRepo,
        ),
        children: [
          SettingsEntry(
            Icons.local_fire_department_outlined,
            (l) => l.nutritionGoalTdee,
            aliases: 'calorias calories kcal metabolismo',
          ),
          SettingsEntry(
            Icons.tune_rounded,
            (l) => l.nutritionGoalAdjustment,
            aliases: 'calorias calories kcal ajuste adjustment',
          ),
          for (final title in <SettingsLabel>[
            (l) => l.nutritionProgressProtein,
            (l) => l.nutritionProgressCarbs,
            (l) => l.nutritionProgressFat,
          ])
            SettingsEntry(
              Icons.restaurant_outlined,
              title,
              aliases: 'macros macronutrientes macronutrients meta goal',
            ),
          SettingsEntry(
            Icons.calculate_outlined,
            (l) => l.nutritionSettingsSuggestSection,
            aliases: 'calculadora calculator meta goal',
          ),
          SettingsEntry(
            Icons.add_circle_outline,
            (l) => l.nutritionAddMeal,
            aliases: 'refeições meals tipos types',
          ),
        ],
      ),
      // Always reachable, including when the tab needs to be re-enabled.
      SettingsEntry(
        Icons.view_timeline_outlined,
        (l) => l.tabPlan,
        screenTitle: (l) => l.settingsPlanTitle,
        subtitle: (l) => l.settingsPlanSubtitle,
        aliases: 'plano plan aba tab navegação navigation',
        page: (_) => const PlanSettingsScreen(),
        children: [
          SettingsEntry(
            Icons.visibility_outlined,
            (l) => l.settingsPlanSectionToggle,
            aliases:
                'mostrar ocultar hide show ativar desativar enable disable',
          ),
        ],
      ),
    ],
  ),
  (
    title: (l) => l.settingsResourcesSection,
    entries: [
      SettingsEntry(
        Icons.smart_toy_outlined,
        (l) => l.settingsAiTitle,
        subtitle: (l) => l.settingsAiSubtitle,
        aliases: 'ia ai',
        page: (_) => const AiCoachSettingsScreen(),
        children: AiCoachSettingsScreen.links,
      ),
      SettingsEntry(
        Icons.shield_outlined,
        (l) => l.settingsDataPrivacyTitle,
        subtitle: (l) => l.settingsDataPrivacySubtitle,
        page: (_) => const DataPrivacyScreen(),
        children: [
          SettingsEntry(
            Icons.table_view_outlined,
            (l) => l.exportNutritionCsv,
            aliases:
                'planilha spreadsheet alimentação nutrition exportar export',
          ),
          SettingsEntry(
            Icons.download_outlined,
            (l) => l.settingsExportBackup,
            aliases: 'json cópia de segurança salvar save download',
          ),
          SettingsEntry(
            Icons.upload_outlined,
            (l) => l.settingsImportBackup,
            aliases: 'json restaurar restauração restore recuperar recovery',
          ),
          SettingsEntry(
            Icons.info_outline,
            (l) => l.settingsAbout,
            aliases: 'versão version informações information',
          ),
          SettingsEntry(
            Icons.delete_outline,
            (l) => l.settingsDeleteAllHistory,
            aliases: 'apagar limpar remover dados clear erase data reset',
          ),
        ],
      ),
    ],
  ),
];
