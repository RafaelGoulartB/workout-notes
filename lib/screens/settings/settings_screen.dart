import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/screens/settings/settings_catalog.dart';
import 'package:workout_notes/widgets/settings/settings.dart';
import 'package:workout_notes/widgets/ui/ui.dart';

/// Application-wide settings entry point shared by the tracking tabs.
class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key});

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  final _search = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    setState(_search.clear);
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final query = _search.text.trim();
    final results = query.isEmpty
        ? const <SettingsMatch>[]
        : searchSettings(query);

    return PopScope(
      canPop: _search.text.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _clear();
      },
      child: Scaffold(
        appBar: SettingsAppBar(title: loc.settingsTitle),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: TextField(
                controller: _search,
                focusNode: _focus,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: loc.settingsSearchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: loc.commonClearSearch,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: _clear,
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withAlpha(90),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                key: query.isEmpty
                    ? const PageStorageKey('settingsHub')
                    : ValueKey(query),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                children: [
                  if (query.isEmpty)
                    for (final group in settingsCatalog) ...[
                      AppSectionHeader(
                        group.title(loc),
                        padding: AppSectionHeader.compactPadding,
                      ),
                      _card(loc, [
                        for (final entry in group.entries)
                          (entry: entry, parent: null),
                      ]),
                    ]
                  else if (results.isEmpty)
                    Semantics(
                      liveRegion: true,
                      child: AppEmptyState(
                        compact: true,
                        icon: Icons.search_off_rounded,
                        title: loc.settingsSearchEmpty,
                        subtitle: loc.settingsSearchEmptyBody,
                      ),
                    )
                  else ...[
                    Semantics(
                      liveRegion: true,
                      child: AppSectionHeader(
                        loc.settingsSearchResults(results.length),
                        padding: AppSectionHeader.compactPadding,
                      ),
                    ),
                    _card(loc, results),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(AppLocalizations loc, List<SettingsMatch> matches) {
    return SettingsCard(
      children: [
        for (final match in matches) ...[
          if (match != matches.first) const SettingsCardDivider(),
          SettingsLinkTile(
            icon: match.entry.icon,
            title: match.entry.title(loc),
            subtitle:
                match.parent?.title(loc) ?? match.entry.subtitle?.call(loc),
            onTap: () {
              _focus.unfocus();
              match.entry.open(context, parent: match.parent);
            },
          ),
        ],
      ],
    );
  }
}
