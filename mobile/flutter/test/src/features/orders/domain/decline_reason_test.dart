import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a decline reason the app does not know reads as other', () {
    expect(
      DeclineReason.fromWireName('Fully booked this month.'),
      DeclineReason.other,
    );
    expect(DeclineReason.fromWireName('workload'), DeclineReason.workload);
  });
}
