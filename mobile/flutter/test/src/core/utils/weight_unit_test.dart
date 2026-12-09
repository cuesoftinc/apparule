import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/core/utils/weight_unit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pounds go with feet and inches, kilograms with centimetres', () {
    expect(weightInPounds(HeightUnit.ftIn), isTrue);
    expect(weightInPounds(HeightUnit.cm), isFalse);
  });

  test('the gate is 25 to 300 kg', () {
    expect(weightInRange(24.9), isFalse);
    expect(weightInRange(25), isTrue);
    expect(weightInRange(300), isTrue);
    expect(weightInRange(300.1), isFalse);
    expect(weightInRange(null), isFalse);
  });

  test('typed pounds become kg to 0.1, typed kg stay kg', () {
    expect(parseWeightKg('150', pounds: true), 68.0);
    expect(parseWeightKg('68.5', pounds: false), 68.5);
    expect(parseWeightKg('', pounds: false), isNull);
    expect(parseWeightKg('abc', pounds: true), isNull);
  });

  test('a box shows whole pounds or kg to 0.1', () {
    expect(weightBoxText(68, pounds: true), '150');
    expect(weightBoxText(68.5, pounds: false), '68.5');
    expect(weightBoxText(70, pounds: false), '70');
  });

  test('the range reads in the unit', () {
    expect(weightRangeText(pounds: false), '25 to 300 kg');
    expect(weightRangeText(pounds: true), '55 to 661 lb');
  });
}
