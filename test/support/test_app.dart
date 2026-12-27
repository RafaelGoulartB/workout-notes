import 'package:flutter/material.dart';
import 'package:workout_notes/l10n/app_localizations.dart';

/// Localized app for widget tests. Pass a Scaffold around [home] only for
/// components that do not provide their own screen.
class TestApp extends StatelessWidget {
  final Widget home;
  final Locale? locale;

  const TestApp(this.home, {super.key, this.locale});
  const TestApp.en(this.home, {super.key}) : locale = const Locale('en');
  const TestApp.pt(this.home, {super.key}) : locale = const Locale('pt');

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}
