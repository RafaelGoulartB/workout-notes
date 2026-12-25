import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';
import 'package:workout_notes/utils/text_fold.dart';
import 'package:workout_notes/widgets/settings/settings.dart';

typedef SettingsLabel = String Function(AppLocalizations);
typedef SettingsGroup = ({SettingsLabel title, List<SettingsEntry> entries});

final _languages = AppLocalizations.supportedLocales
    .map(lookupAppLocalizations)
    .toList();

String _normalize(String text) => foldForSearch(text)
    .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
    .replaceAll(RegExp(r'[-/.,()\s]+'), ' ')
    .trim();

/// Static metadata only. Never index a rendered subtitle, saved value,
/// provider, conversation or any other user content.
class SettingsEntry {
  SettingsEntry(
    this.icon,
    this.title, {
    this.subtitle,
    this.screenTitle,
    this.aliases = '',
    this.page,
    this.action,
    this.children = const [],
  });

  final IconData icon;
  final SettingsLabel title;
  final SettingsLabel? subtitle;
  final SettingsLabel? screenTitle;
  final String aliases;
  final WidgetBuilder? page;
  final void Function(BuildContext)? action;
  final List<SettingsEntry> children;

  late final String _terms = _normalize(
    '${_languages.map(title).join(' ')} $aliases',
  );
  late final String _summary = _normalize(
    [
      for (final l in _languages) ...[
        ?subtitle?.call(l),
        ?screenTitle?.call(l),
      ],
    ].join(' '),
  );

  void open(BuildContext context, {SettingsEntry? parent}) {
    if (action != null) {
      action!(context);
      return;
    }
    final target = page == null
        ? SettingsTarget(title(AppLocalizations.of(context)!))
        : null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(arguments: target),
        builder: page ?? parent!.page!,
      ),
    );
  }
}

typedef SettingsMatch = ({SettingsEntry entry, SettingsEntry? parent});

/// Match whole queries across words in any order. A section name alone
/// shouldn't flood the results with all its children.
List<SettingsMatch> findSettings(List<SettingsGroup> groups, String query) {
  final words = _normalize(query).split(' ');
  if (words.first.isEmpty) return [];
  final matches = <SettingsMatch>[];

  // Short terms like IA, AI and kg should not match the middle of a word.
  bool contains(String text, String word) => word.length > 2
      ? text.contains(word)
      : text.startsWith(word) || text.contains(' $word');

  void visit(SettingsEntry entry, [SettingsEntry? parent]) {
    final context = parent?._terms ?? '';
    final direct =
        words.every((w) => contains(entry._terms, w) || contains(context, w)) &&
        words.any((w) => contains(entry._terms, w));
    final start = matches.length;
    for (final child in entry.children) {
      visit(child, entry);
    }
    if (direct ||
        (start == matches.length &&
            words.every(
              (w) => contains(entry._summary, w) || contains(entry._terms, w),
            ))) {
      matches.insert(start, (entry: entry, parent: parent));
    }
  }

  for (final group in groups) {
    for (final entry in group.entries) {
      visit(entry);
    }
  }
  return matches;
}
