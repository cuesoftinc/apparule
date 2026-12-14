import 'package:apparule/src/core/utils/place.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('joinPlace drops empty and repeated parts, ignoring case', () {
    expect(joinPlace(<String>['Benin City', 'Benin City']), 'Benin City');
    expect(
      joinPlace(<String>['Lagos', 'lagos', '', 'Nigeria']),
      'Lagos, Nigeria',
    );
    expect(
      joinPlace(<String>['Landmark Centre', 'Lagos']),
      'Landmark Centre, Lagos',
    );
  });
}
