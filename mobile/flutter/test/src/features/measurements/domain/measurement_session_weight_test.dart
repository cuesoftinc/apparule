import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:flutter_test/flutter_test.dart';

MeasurementSession _session({
  String method = 'anny_fit_v1',
  double? kg,
  bool? flag,
}) => MeasurementSession(
  id: 's',
  method: method,
  status: SessionStatus.complete,
  measurements: const <Measurement>[],
  createdAt: DateTime(2026, 12, 9),
  inputWeightKg: kg,
  weightMissingFlag: flag,
);

void main() {
  test('a scan without weight is less accurate', () {
    expect(_session().weightMissing, isTrue);
  });

  test('a scan with weight is not', () {
    expect(_session(kg: 70).weightMissing, isFalse);
  });

  test('the result flag wins over the echoed weight', () {
    expect(_session(kg: 70, flag: true).weightMissing, isTrue);
    expect(_session(flag: false).weightMissing, isFalse);
  });

  test('a manual entry never asks for weight', () {
    expect(_session(method: 'manual').weightMissing, isFalse);
  });
}
