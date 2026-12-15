import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';

/// A saved choice, as the fake keeps it.
typedef SavedLook = ({String postId, String? fabricId, String? colourId});

/// One asked-for picture, as the fake records it.
typedef RenderRequest = ({String postId, String? fabricId, String? colourId});

/// In-memory fake with Figma file A's Try On frame as its look.
class TryOnRepositoryFake implements TryOnRepository {
  final List<SavedLook> saved = <SavedLook>[];

  /// What the next [fit] calls answer, in order: a [TryOnFit] to return or an
  /// error to throw. Once spent, a ready fit.
  final List<Object> fits = <Object>[];

  /// Posts whose fitting was asked for.
  final List<String> fitted = <String>[];

  /// A shopper with no measurements: [fit] throws [NoMeasurementsError].
  bool noMeasurements = false;

  /// What the next [render] calls answer, in order: a [TryOnRender] to
  /// return or an error to throw. Once spent, a ready picture.
  final List<Object> renders = <Object>[];

  /// Every [render] call.
  final List<RenderRequest> rendered = <RenderRequest>[];

  /// The server has the picture switched off: [render] throws
  /// [RenderUnavailableError].
  bool renderUnavailable = false;

  /// The shopper has neither a photo nor measurements: [render] throws
  /// [NoPersonError].
  bool noPerson = false;

  /// What [NoPersonError] says is missing.
  String noPersonNext = NoPersonError.capturePhoto;

  /// The shopper's photo consent; [render] throws [ConsentRequiredError]
  /// while [photoConsentRequired] holds and nothing has been allowed.
  bool? consent;
  bool photoConsentRequired = false;

  /// Every answer given to [setPhotoConsent].
  final List<bool> consentAnswers = <bool>[];

  /// Posts whose pictures were deleted.
  final List<String> deleted = <String>[];

  /// A previous picture the look carries, as `GET /try-on` would.
  TryOnRender? previousRender;

  /// Ankara Mermaid Dress by Ade Couture: fits at the bust and waist, tight
  /// at the hips of the Your Body figure.
  static TryOnLook figmaLook(String postId) => TryOnLook(
    id: postId,
    designer: 'Ade Couture',
    city: 'Lagos',
    title: 'Ankara Mermaid Dress',
    fabrics: const <TryOnFabric>[
      TryOnFabric(id: 'ankara', name: 'Ankara'),
      TryOnFabric(id: 'aso-oke', name: 'Aso Oke'),
      TryOnFabric(id: 'lace', name: 'Lace'),
    ],
    colours: const <TryOnColour>[
      TryOnColour(id: 'indigo', name: 'Indigo Mist', tone: GarmentTone.indigo),
      TryOnColour(id: 'rose', name: 'Rose Dust', tone: GarmentTone.rose),
      TryOnColour(id: 'sage', name: 'Sage Mist', tone: GarmentTone.sage),
      TryOnColour(id: 'ivory', name: 'Ivory Cream', tone: GarmentTone.ivory),
    ],
    fitPoints: const <TryOnFitPoint>[
      TryOnFitPoint(region: BodyRegion.bust, garmentMaxCm: 94),
      TryOnFitPoint(region: BodyRegion.waist, garmentMaxCm: 75),
      TryOnFitPoint(region: BodyRegion.hips, garmentMaxCm: 102),
    ],
    sizeLabel: 'Size 12 · Custom Hips',
    sizeNote: 'Made to measure adds 1.0 in at the hips.',
    leadDays: 14,
    priceCents: 14800000,
    currency: 'NGN',
    renderUrl: '/demo/try-on-render.jpg',
    garment3d: const Garment3d(
      status: Garment3dStatus.ready,
      kind: Garment3dKind.post,
      glbUrl: 'https://example.test/garment.glb',
      previewUrl: '/demo/try-on-render.jpg',
      wearer: 'female',
      baseColour: '#8e9ab5',
    ),
  );

  @override
  Future<TryOnLook> look(String postId) async {
    final base = figmaLook(postId);
    if (previousRender == null) return base;
    return TryOnLook(
      id: base.id,
      designer: base.designer,
      city: base.city,
      title: base.title,
      fabrics: base.fabrics,
      colours: base.colours,
      fitPoints: base.fitPoints,
      sizeLabel: base.sizeLabel,
      sizeNote: base.sizeNote,
      leadDays: base.leadDays,
      priceCents: base.priceCents,
      currency: base.currency,
      renderUrl: base.renderUrl,
      garment3d: base.garment3d,
      render: previousRender,
    );
  }

  @override
  Future<TryOnRender> render(
    String postId, {
    String? fabricId,
    String? colourId,
  }) async {
    rendered.add((postId: postId, fabricId: fabricId, colourId: colourId));
    if (renderUnavailable) throw const RenderUnavailableError();
    if (noPerson) throw NoPersonError(next: noPersonNext);
    if (photoConsentRequired && consent == null) {
      throw const ConsentRequiredError();
    }
    if (renders.isNotEmpty) {
      final next = renders.removeAt(0);
      if (next is TryOnRender) return next;
      if (next is Exception) throw next;
      throw next as Error;
    }
    return const TryOnRender.ready(
      imageUrl: '/demo/try-on-render.jpg',
      personKind: TryOnPersonKind.photo,
    );
  }

  @override
  Future<PhotoConsent> photoConsent() async => switch (consent) {
    null => PhotoConsent.unasked,
    true => PhotoConsent.allowed,
    false => PhotoConsent.declined,
  };

  @override
  Future<void> setPhotoConsent({required bool allowed}) async {
    consent = allowed;
    consentAnswers.add(allowed);
  }

  @override
  Future<void> deleteRender(String postId) async {
    deleted.add(postId);
  }

  @override
  Future<TryOnFit> fit(String postId) async {
    fitted.add(postId);
    if (noMeasurements) throw const NoMeasurementsError();
    if (fits.isNotEmpty) {
      final next = fits.removeAt(0);
      if (next is TryOnFit) return next;
      Error.throwWithStackTrace(next, StackTrace.current);
    }
    return const TryOnFit.ready('https://example.test/fitted.glb');
  }

  @override
  Future<void> saveLook({
    required String postId,
    String? fabricId,
    String? colourId,
  }) async {
    saved.add((postId: postId, fabricId: fabricId, colourId: colourId));
  }
}
