import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/main.dart';
import 'package:workout_notes/screens/ai/ai_chat_screen.dart';
import 'package:workout_notes/screens/settings/ai_settings_screen.dart';
import 'package:workout_notes/screens/settings/settings_entry.dart';
import 'package:workout_notes/widgets/settings/settings.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// AI section of the settings hub: opens the coach chat (or its provider
/// setup when nothing is configured yet) and the provider settings.
class AiCoachSettingsScreen extends StatelessWidget {
  const AiCoachSettingsScreen({super.key});

  static final links = <SettingsEntry>[
    SettingsEntry(
      Icons.smart_toy_rounded,
      (l) => l.aiCoachEntry,
      subtitle: (l) => l.aiCoachEntrySubtitle,
      aliases: 'chat conversa coach treinador',
      action: _openChat,
    ),
    _configure,
  ];

  static final _configure = SettingsEntry(
    Icons.tune_rounded,
    (l) => l.aiCoachConfigureEntry,
    subtitle: (l) => l.aiCoachConfigureEntrySubtitle,
    screenTitle: (l) => l.aiSettingsTitle,
    page: (_) => const AiSettingsScreen(),
    children: [
      SettingsEntry(
        Icons.cloud_outlined,
        (l) => l.aiSettingsProvidersCard,
        aliases:
            'api chave key token endpoint modelo model conexão connection openai anthropic ollama',
      ),
      SettingsEntry(
        Icons.shield_outlined,
        (l) => l.aiSettingsDataSharing,
        aliases: 'acesso permissões access permissions privacy privacidade',
      ),
      SettingsEntry(
        Icons.edit_note_rounded,
        (l) => l.aiSettingsCustomInstructions,
        aliases: 'prompt personalização personalization',
      ),
      SettingsEntry(
        Icons.psychology_alt_outlined,
        (l) => l.aiSettingsMemory,
        aliases: 'memória memórias memory memories notas notes',
        action: AiSettingsScreen.openMemory,
      ),
      SettingsEntry(
        Icons.notes_rounded,
        (l) => l.aiSettingsResponseStyle,
        aliases:
            'comportamento behavior behaviour conciso concise detalhado detailed',
      ),
      SettingsEntry(
        Icons.schedule_rounded,
        (l) => l.aiSettingsShowTimestamps,
        aliases: 'chat hora time',
      ),
      SettingsEntry(
        Icons.bug_report_outlined,
        (l) => l.aiSettingsDeveloperMode,
        aliases: 'debug',
      ),
    ],
  );

  static void _openChat(BuildContext context) {
    final settings = WorkoutNotesApp.aiSettings;
    final loc = AppLocalizations.of(context)!;
    if (!settings.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.aiCoachConfigureBeforeChat),
          duration: const Duration(seconds: 2),
        ),
      );
      _configure.open(context);
      return;
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AiChatScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: SettingsAppBar(title: loc.settingsAiTitle),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ===== INTELIGÊNCIA ARTIFICIAL =====
          AppSectionHeader(
            loc.aiCoachSection,
            padding: AppSectionHeader.compactPadding,
          ),
          SettingsCard(
            children: [
              for (final link in links) ...[
                if (link != links.first) const SettingsCardDivider(),
                SettingsLinkTile(
                  icon: link.icon,
                  iconColor: link == _configure
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.primary,
                  title: link.title(loc),
                  subtitle: link.subtitle?.call(loc),
                  onTap: () => link.open(context),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
