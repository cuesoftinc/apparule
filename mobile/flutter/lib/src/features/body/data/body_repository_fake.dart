import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';

/// The dev bundle's stand-in views, drawn over the sample vault (C35).
const BodyRenders kSampleBodyRenders = BodyRenders(
  front: '/demo/body-render-front.jpg',
  side: '/demo/body-render-side.jpg',
  back: '/demo/body-render-back.jpg',
);

/// Reads the vault through [MeasurementRepository], the same source the
/// vault screen uses, on the dev set (no `API_URL`): the sample vault drawn
/// with the dev bundle's stand-in views.
class BodyRepositoryVault implements BodyRepository {
  const BodyRepositoryVault(this._measurements);

  final MeasurementRepository _measurements;

  @override
  Future<BodyProfile?> currentBody() async {
    final sessions = await _measurements.vaultSessions();
    return bodyFromSessions(
      sessions.map(
        (session) => (
          method: session.method,
          heightCm: session.inputHeightCm,
          measurementsCm: <String, double>{
            for (final measurement in session.measurements)
              measurement.name: measurement.valueCm,
          },
        ),
      ),
      renders: kSampleBodyRenders,
    );
  }
}

/// Fixed body for tests and previews: Figma file A's Your Body numbers.
class BodyRepositoryFake implements BodyRepository {
  const BodyRepositoryFake({this.body = figmaBody});

  /// The Your Body frame: bust 36.5, waist 29.0, hips 41.0, height 5 ft 8 in,
  /// shoulder 15.0 and trouser length 40.0 inches, within 0.6 in.
  static const BodyProfile figmaBody = BodyProfile(
    heightCm: 172.7,
    torsoCm: 92.71,
    waistCm: 73.66,
    hipCm: 104.14,
    shoulderCm: 38.1,
    trouserLengthCm: 101.6,
    accuracyCm: 1.52,
    renders: kSampleBodyRenders,
  );

  final BodyProfile? body;

  @override
  Future<BodyProfile?> currentBody() async => body;
}
