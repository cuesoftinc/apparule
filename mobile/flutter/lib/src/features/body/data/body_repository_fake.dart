import 'dart:ui' show Offset;

import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';

/// The dev bundle's stand-in views, drawn over the sample vault (C35): the
/// chosen woman. The anchors say where each ring meets the body in the
/// picture, so a leader line ends on its ring.
const BodyRenders kSampleBodyRenders = BodyRenders(
  front: '/demo/body-render-front.jpg',
  side: '/demo/body-render-side.jpg',
  back: '/demo/body-render-back.jpg',
  frontAnchors: BodyRingAnchors(
    aspect: 0.6119,
    torso: Offset(0.638, 0.2926),
    waist: Offset(0.6253, 0.3709),
    hips: Offset(0.6764, 0.5145),
  ),
  sideAnchors: BodyRingAnchors(
    aspect: 0.7015,
    torso: Offset(0.5484, 0.2924),
    waist: Offset(0.5267, 0.3703),
    hips: Offset(0.5724, 0.5153),
  ),
  backAnchors: BodyRingAnchors(
    aspect: 0.7015,
    torso: Offset(0.6185, 0.2928),
    waist: Offset(0.6069, 0.3697),
    hips: Offset(0.6514, 0.512),
  ),
);

/// The stand-in views of each choice (R118): the chosen woman, and the same
/// look on a man and on the unisex body.
const Map<BodyChoice, BodyRenders> kSampleBodyRendersByChoice =
    <BodyChoice, BodyRenders>{
      BodyChoice.women: kSampleBodyRenders,
      BodyChoice.men: BodyRenders(
        front: '/demo/body-render-front-men.jpg',
        side: '/demo/body-render-side-men.jpg',
        back: '/demo/body-render-back-men.jpg',
        frontAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.6693, 0.2806),
          waist: Offset(0.6325, 0.3826),
          hips: Offset(0.6666, 0.5083),
        ),
        sideAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.5863, 0.2777),
          waist: Offset(0.5554, 0.3825),
          hips: Offset(0.5727, 0.5084),
        ),
        backAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.6685, 0.2847),
          waist: Offset(0.6301, 0.3846),
          hips: Offset(0.6637, 0.5081),
        ),
      ),
      BodyChoice.neutral: BodyRenders(
        front: '/demo/body-render-front-neutral.jpg',
        side: '/demo/body-render-side-neutral.jpg',
        back: '/demo/body-render-back-neutral.jpg',
        frontAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.6616, 0.282),
          waist: Offset(0.6332, 0.3839),
          hips: Offset(0.6712, 0.5139),
        ),
        sideAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.5721, 0.2816),
          waist: Offset(0.5464, 0.3832),
          hips: Offset(0.5837, 0.5166),
        ),
        backAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.659, 0.2856),
          waist: Offset(0.6298, 0.3822),
          hips: Offset(0.669, 0.5114),
        ),
      ),
    };

/// The dev bundle's own sample body, in place of one fitted by the server.
const Body3DModel kSampleBody3D = Body3DModel(
  url: 'assets/seed/dev/demo/body-sample.glb',
  key: 'sample',
  sex: 'women',
);

/// The dev bundle's sample body of each choice (R118): the chosen woman, the
/// same look on a man, and on the unisex body.
const Map<BodyChoice, Body3DModel> kSampleBodies = <BodyChoice, Body3DModel>{
  BodyChoice.women: kSampleBody3D,
  BodyChoice.men: Body3DModel(
    url: 'assets/seed/dev/demo/body-sample-men.glb',
    key: 'sample-men',
    sex: 'men',
  ),
  BodyChoice.neutral: Body3DModel(
    url: 'assets/seed/dev/demo/body-sample-neutral.glb',
    key: 'sample-neutral',
  ),
};

/// Reads the vault through [MeasurementRepository], the same source the
/// vault screen uses, on the dev set (no `API_URL`): the sample vault drawn
/// with the dev bundle's stand-in views.
class BodyRepositoryVault implements BodyRepository {
  const BodyRepositoryVault(this._measurements, [this._choice]);

  final MeasurementRepository _measurements;

  /// The account's body choice; null draws the chosen woman.
  final Future<BodyChoice?> Function()? _choice;

  @override
  Future<Body3DModel?> body3d() async {
    final body = await currentBody();
    if (body == null) return null;
    final choice = await _choice?.call();
    return choice == null ? kSampleBody3D : kSampleBodies[choice];
  }

  @override
  Future<BodyProfile?> currentBody() async {
    final choice = await _choice?.call();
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
      renders: kSampleBodyRendersByChoice[choice] ?? kSampleBodyRenders,
    );
  }
}

/// Fixed body for tests and previews: Figma file A's Your Body numbers.
class BodyRepositoryFake implements BodyRepository {
  const BodyRepositoryFake({
    this.body = figmaBody,
    this.model = const Body3DModel(url: 'sample.glb', key: 'figma'),
  });

  final Body3DModel? model;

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

  @override
  Future<Body3DModel?> body3d() async => body == null ? null : model;
}
