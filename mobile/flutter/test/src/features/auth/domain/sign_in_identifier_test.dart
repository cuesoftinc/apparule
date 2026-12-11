import 'package:apparule/src/features/auth/domain/dial_codes.dart';
import 'package:apparule/src/features/auth/domain/sign_in_identifier.dart';
import 'package:flutter_test/flutter_test.dart';

ResolvedIdentifier _on(String typed, {String? region, bool phone = true}) =>
    resolveIdentifier(typed, region: region, phoneEnabled: phone);

void main() {
  group('identifierKind', () {
    const cases = <String, IdentifierKind>{
      'grace@example.com': IdentifierKind.email,
      '  grace@example.com ': IdentifierKind.email,
      'grace@': IdentifierKind.email,
      '+234 801 234 5678': IdentifierKind.phone,
      '08012345678': IdentifierKind.phone,
      '(202) 555-0143': IdentifierKind.phone,
      '202-555-0143': IdentifierKind.phone,
      '0801 234': IdentifierKind.phone,
      '0801 23': IdentifierKind.unknown,
      'hello': IdentifierKind.unknown,
      '0801 abc 4567': IdentifierKind.unknown,
      '': IdentifierKind.empty,
      '   ': IdentifierKind.empty,
    };
    for (final MapEntry(key: typed, value: kind) in cases.entries) {
      test('reads "$typed" as ${kind.name}', () {
        expect(identifierKind(typed), kind);
      });
    }
  });

  group('resolveIdentifier', () {
    test('keeps an email as typed, trimmed', () {
      final resolved = _on(' Grace@Example.com ', region: 'NG');
      expect(resolved.ok, isTrue);
      expect(resolved.isPhone, isFalse);
      expect(resolved.value, 'Grace@Example.com');
    });

    test('refuses a broken email and anything that is neither', () {
      expect(_on('grace@nowhere').problem, IdentifierProblem.email);
      for (final typed in <String>['', 'hello', '123']) {
        expect(_on(typed).problem, IdentifierProblem.enter);
      }
    });

    test('writes a number with its plus as E.164', () {
      final resolved = _on('+234 (801) 234-5678');
      expect(resolved.isPhone, isTrue);
      expect(resolved.value, '+2348012345678');
      expect(_on('00 44 7911 123456').value, '+447911123456');
    });

    const local = <(String, String, String)>[
      ('NG', '0801 234 5678', '+2348012345678'),
      ('GB', '07911 123456', '+447911123456'),
      ('US', '(202) 555-0143', '+12025550143'),
      ('US', '1 202 555 0143', '+12025550143'),
      ('CA', '416 555 0132', '+14165550132'),
      ('FR', '06 12 34 56 78', '+33612345678'),
      ('IT', '02 1234 5678', '+390212345678'),
      ('ng', '08012345678', '+2348012345678'),
    ];
    for (final (region, typed, e164) in local) {
      test('reads a local number in $region: $typed', () {
        final resolved = _on(typed, region: region);
        expect(resolved.isPhone, isTrue);
        expect(resolved.value, e164);
      });
    }

    test('asks for the country code when the region is unknown', () {
      expect(_on('0801 234 5678').problem, IdentifierProblem.phone);
      expect(
        _on('0801 234 5678', region: 'ZZ').problem,
        IdentifierProblem.phone,
      );
    });

    test('refuses a number longer than E.164 allows', () {
      expect(_on('+1234567890123456').problem, IdentifierProblem.phone);
    });

    test('takes an email only where texted codes are off', () {
      expect(
        _on('+2348012345678', region: 'NG', phone: false).problem,
        IdentifierProblem.email,
      );
    });
  });

  test('every NANP region shares calling code 1', () {
    for (final region in <String>['US', 'CA', 'JM', 'PR', 'TT']) {
      expect(kDialCodes[region], '1');
    }
    expect(kDialCodes.length, greaterThan(200));
  });
}
