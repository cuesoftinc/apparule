import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every interface string exists in all five languages, with the same
/// placeholders, and no language carries a string the English file lacks.
void main() {
  const languages = <String>['fr', 'pt', 'sw', 'ar'];
  const plural = <String>{'one', 'few', 'many', 'other', 'zero', 'two'};

  Map<String, dynamic> read(String code) =>
      jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync())
          as Map<String, dynamic>;

  Set<String> keysOf(Map<String, dynamic> arb) =>
      arb.keys.where((k) => !k.startsWith('@')).toSet();

  /// The `{name}` arguments of a message, outside the plural keywords and the
  /// words inside plural branches.
  Set<String> argsOf(String message) {
    final args = <String>{};
    final branch = RegExp(r'(=\d+|\b(one|few|many|other|zero|two))\s*$');
    for (final m in RegExp(r'\{(\w+)\s*(,|\})').allMatches(message)) {
      final name = m.group(1)!;
      // `=0{Today}` is a one-word branch body, not an argument.
      if (branch.hasMatch(message.substring(0, m.start))) continue;
      if (!plural.contains(name) && !name.startsWith('=')) args.add(name);
    }
    return args;
  }

  final english = read('en');
  final keys = keysOf(english);

  test('English holds the strings it should', () {
    expect(keys.length, greaterThan(1900));
  });

  for (final code in languages) {
    test('$code has every English key and nothing else', () {
      final arb = read(code);
      expect(arb['@@locale'], code);
      final have = keysOf(arb);
      expect(keys.difference(have), isEmpty, reason: '$code is missing keys');
      expect(have.difference(keys), isEmpty, reason: '$code has extra keys');
    });

    test('$code has no empty string and keeps every placeholder', () {
      final arb = read(code);
      for (final key in keys) {
        final text = arb[key] as String;
        expect(text.trim(), isNotEmpty, reason: '$code.$key is empty');
        expect(
          argsOf(text),
          argsOf(english[key] as String),
          reason: '$code.$key changed the placeholders',
        );
      }
    });
  }

  test('French and Portuguese plurals use one, which reads 0 as singular', () {
    for (final code in <String>['fr', 'pt']) {
      final arb = read(code);
      for (final key in keys) {
        final text = arb[key] as String;
        if (!text.contains(', plural,')) continue;
        expect(
          text,
          isNot(contains('=1{')),
          reason: '$code.$key counts only 1 as singular: use one{}',
        );
        expect(text, contains('one{'), reason: '$code.$key has no one form');
      }
    }
  });

  test('Swahili counts have a singular form wherever English does', () {
    final arb = read('sw');
    for (final key in keys) {
      if (!(english[key] as String).contains(', plural,')) continue;
      final text = arb[key] as String;
      expect(text, contains(', plural,'), reason: 'sw.$key has no plural');
      expect(
        text.contains('one{') || text.contains('=1{'),
        isTrue,
        reason: 'sw.$key has no singular form',
      );
    }
  });

  test('Arabic plurals carry the forms Arabic counts with', () {
    final arb = read('ar');
    for (final key in keys) {
      final english0 = english[key] as String;
      if (!english0.contains(', plural,')) continue;
      final text = arb[key] as String;
      expect(text, contains('other{'), reason: 'ar.$key has no other form');
      expect(text, contains('few{'), reason: 'ar.$key has no few form');
    }
  });
}
