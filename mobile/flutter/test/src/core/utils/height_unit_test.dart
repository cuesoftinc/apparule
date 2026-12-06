import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('feetInchesOf', () {
    test('lands on whole or half inches, never 12', () {
      expect(feetInchesOf(172.7), (feet: 5, inches: 8.0));
      expect(feetInchesOf(174), (feet: 5, inches: 8.5));
      expect(feetInchesOf(182.88), (feet: 6, inches: 0.0));
      expect(feetInchesOf(182.6), (feet: 6, inches: 0.0));
      expect(feetInchesOf(100), (feet: 3, inches: 3.5));
      expect(feetInchesOf(230), (feet: 7, inches: 6.5));
    });

    test('every cm in the gate stays under 12 inches', () {
      for (var tenths = 1000; tenths <= 2300; tenths++) {
        final (:feet, :inches) = feetInchesOf(tenths / 10);
        expect(inches, inInclusiveRange(0, 11.5), reason: '${tenths / 10}');
        expect(feet, inInclusiveRange(3, 7));
      }
    });
  });

  group('cmOfFeetInches', () {
    test('rounds to 0.1 cm', () {
      expect(cmOfFeetInches(5, 8), 172.7);
      expect(cmOfFeetInches(5, 8.5), 174.0);
      expect(cmOfFeetInches(6, 0), 182.9);
      expect(cmOfFeetInches(3, 3), 99.1);
    });
  });

  group('round trips', () {
    test('feet and inches to cm and back is stable', () {
      for (var feet = 3; feet <= 7; feet++) {
        for (var half = 0; half < 24; half++) {
          final inches = half / 2;
          final cm = cmOfFeetInches(feet, inches);
          expect(
            feetInchesOf(cm),
            (feet: feet, inches: inches),
            reason: '$feet ft $inches in',
          );
        }
      }
    });

    test('cm to feet and inches and back settles after one step', () {
      for (var tenths = 1000; tenths <= 2300; tenths++) {
        final cm = tenths / 10;
        final first = feetInchesOf(cm);
        final once = cmOfFeetInches(first.feet, first.inches);
        final second = feetInchesOf(once);
        expect(second, first, reason: '$cm cm');
        expect(cmOfFeetInches(second.feet, second.inches), once);
        expect((once - cm).abs(), lessThanOrEqualTo(1.3));
      }
    });

    test('toggling back and forth many times never drifts', () {
      var cm = 168.0;
      final seen = <double>{};
      for (var i = 0; i < 20; i++) {
        final (:feet, :inches) = feetInchesOf(cm);
        cm = cmOfFeetInches(feet, inches);
        seen.add(cm);
      }
      expect(seen, hasLength(1));
    });
  });

  group('formatHeight', () {
    test('feet and inches', () {
      expect(formatHeight(172.7), '5 ft 8 in');
      expect(formatHeight(172.7, HeightUnit.ftIn), '5 ft 8 in');
      expect(formatHeight(174), '5 ft 8.5 in');
    });

    test('centimetres, one decimal only when needed', () {
      expect(formatHeight(173, HeightUnit.cm), '173 cm');
      expect(formatHeight(172.7, HeightUnit.cm), '172.7 cm');
      expect(formatHeight(172.66, HeightUnit.cm), '172.7 cm');
    });
  });

  group('heightRangeText', () {
    test('names the 100 to 230 cm gate in each unit', () {
      expect(heightRangeText(HeightUnit.ftIn), '3 ft 3 in to 7 ft 7 in');
      expect(heightRangeText(HeightUnit.cm), '100 to 230 cm');
    });
  });

  group('heightInRange', () {
    test('the gate is 100 to 230 cm inclusive', () {
      expect(heightInRange(null), isFalse);
      expect(heightInRange(99.9), isFalse);
      expect(heightInRange(100), isTrue);
      expect(heightInRange(230), isTrue);
      expect(heightInRange(230.1), isFalse);
    });
  });

  group('parsing', () {
    test('feet and inches boxes', () {
      expect(parseFeetInches('5', '8'), 172.7);
      expect(parseFeetInches('5', ''), 152.4);
      expect(parseFeetInches('5', '11.99'), 182.9);
      expect(parseFeetInches('', '8'), isNull);
      expect(parseFeetInches('5', '12'), isNull);
      expect(parseFeetInches('5', '.'), isNull);
      expect(parseFeetInches('x', '8'), isNull);
    });

    test('centimetre box', () {
      expect(parseCentimetres('173'), 173);
      expect(parseCentimetres('172.66'), 172.7);
      expect(parseCentimetres(''), isNull);
      expect(parseCentimetres('.'), isNull);
    });
  });

  group('heightUnitForRegion', () {
    test('imperial-quoting regions start on feet and inches', () {
      for (final region in <String>['US', 'GB', 'NG', 'LR', 'MM', 'CA', 'IE']) {
        expect(heightUnitForRegion(region), HeightUnit.ftIn, reason: region);
      }
    });

    test('metric regions start on centimetres', () {
      for (final region in <String>['FR', 'DE', 'ZA', 'BR', 'JP', 'AU', 'KE']) {
        expect(heightUnitForRegion(region), HeightUnit.cm, reason: region);
      }
    });

    test('case-insensitive, and an unknown region is centimetres', () {
      expect(heightUnitForRegion('ng'), HeightUnit.ftIn);
      expect(heightUnitForRegion(null), HeightUnit.cm);
      expect(heightUnitForRegion(''), HeightUnit.cm);
    });
  });
}
