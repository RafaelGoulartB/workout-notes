import 'package:intl/intl.dart';
import 'package:workout_notes/utils/app_number_format.dart';

/// Shared helper functions used across progress chart widgets.

double niceInterval(double range, {int lines = 5, double minStep = 0.5}) {
  final rough = range / lines;
  // Reject non-finite values and underflow before normalizing by powers of ten.
  if (!rough.isFinite || rough <= 0) return 1;
  var magnitude = 1.0;
  var value = rough;
  while (value >= 10) {
    value /= 10;
    magnitude *= 10;
  }
  while (value < 1) {
    value *= 10;
    magnitude /= 10;
  }
  final factor = switch (value) {
    <= 1 => 1,
    <= 2 => 2,
    <= 5 => 5,
    _ => 10,
  };
  final step = factor * magnitude;
  return step < minStep ? minStep : step;
}

String formatVolume(double v) {
  if (v >= 1000000) return '${AppNumberFormat.decimal(v / 1000000, 1)}M';
  if (v >= 1000) return '${AppNumberFormat.decimal(v / 1000, 1)}k';
  return AppNumberFormat.decimal(v, 0);
}

String weekLabel(DateTime date, String prefix) {
  final week = DateFormat('w', Intl.defaultLocale).format(date);
  return '$prefix$week';
}
