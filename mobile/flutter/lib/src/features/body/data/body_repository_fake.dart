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
          torso: Offset(0.6506, 0.2771),
          waist: Offset(0.6283, 0.373),
          hips: Offset(0.6555, 0.4895),
        ),
        sideAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.5702, 0.2758),
          waist: Offset(0.5539, 0.3728),
          hips: Offset(0.5792, 0.4907),
        ),
        backAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.6503, 0.2772),
          waist: Offset(0.625, 0.3725),
          hips: Offset(0.6528, 0.4871),
        ),
      ),
      BodyChoice.neutral: BodyRenders(
        front: '/demo/body-render-front-neutral.jpg',
        side: '/demo/body-render-side-neutral.jpg',
        back: '/demo/body-render-back-neutral.jpg',
        frontAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.6504, 0.2681),
          waist: Offset(0.6232, 0.3662),
          hips: Offset(0.6587, 0.4938),
        ),
        sideAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.5657, 0.2674),
          waist: Offset(0.542, 0.3659),
          hips: Offset(0.5788, 0.4956),
        ),
        backAnchors: BodyRingAnchors(
          aspect: 0.6119,
          torso: Offset(0.6498, 0.2714),
          waist: Offset(0.6203, 0.3657),
          hips: Offset(0.6569, 0.4921),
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
