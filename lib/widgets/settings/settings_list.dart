import 'package:flutter/material.dart';

/// Route argument for a search shortcut. Only public, unique card/row titles
/// are targets. No preference values or user-entered text are inspected.
class SettingsTarget {
  const SettingsTarget(this.title);

  final String title;

  static SettingsTarget? of(BuildContext context) {
    final argument = ModalRoute.settingsOf(context)?.arguments;
    return argument is SettingsTarget ? argument : null;
  }

  Widget reveal(String? label, Widget child) =>
      title == label ? _RevealOnce(child: child) : child;
}

/// A search shortcut may point below the lazy viewport. Mount the whole
/// settings form only for those routes, once the screen has loaded its data.
class SettingsList extends StatelessWidget {
  const SettingsList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.fromLTRB(16, 8, 16, 32);
    if (SettingsTarget.of(context) == null) {
      return ListView(padding: padding, children: children);
    }
    return SingleChildScrollView(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _RevealOnce extends StatefulWidget {
  const _RevealOnce({required this.child});

  final Widget child;

  @override
  State<_RevealOnce> createState() => _RevealOnceState();
}

class _RevealOnceState extends State<_RevealOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: 0.25);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
