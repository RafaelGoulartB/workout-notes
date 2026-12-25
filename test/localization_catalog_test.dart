import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Set<String> _messageKeys(String language) {
  final file = File('lib/l10n/app_$language.arb');
  final occurrences = <String, int>{};
  final catalog =
      jsonDecode(
            file.readAsStringSync(),
            reviver: (key, value) {
              // The decoder visits every occurrence before returning each map
              // with duplicate keys collapsed. Subtract the surviving keys once
              // per object so repeated metadata in separate messages is valid.
              if (key is String) {
                occurrences.update(key, (n) => n + 1, ifAbsent: () => 1);
              }
              if (value is Map<String, dynamic>) {
                for (final field in value.keys) {
                  occurrences[field] = occurrences[field]! - 1;
                }
              }
              return value;
            },
          )
          as Map<String, dynamic>;
  occurrences.removeWhere((_, count) => count == 0);
  expect(occurrences, isEmpty, reason: 'Duplicate keys in ${file.path}');
  return catalog.keys.where((key) => !key.startsWith('@')).toSet();
}

void main() {
  test('Portuguese and English define each message exactly once', () {
    final english = _messageKeys('en');
    final portuguese = _messageKeys('pt');
    expect(english.difference(portuguese), isEmpty, reason: 'Missing in pt');
    expect(portuguese.difference(english), isEmpty, reason: 'Missing in en');
  });
}
