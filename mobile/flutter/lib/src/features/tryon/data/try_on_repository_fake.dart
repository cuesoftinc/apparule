import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';

/// A saved choice, as the fake keeps it.
typedef SavedLook = ({String postId, String? fabricId, String? colourId});

/// In-memory fake with Figma file A's Try On frame as its look.
class TryOnRepositoryFake implements TryOnRepository {
  final List<SavedLook> saved = <SavedLook>[];

  /// The fittings the next calls answer, in order; once spent, a ready one.
  final List<TryOnFit> fits = <TryOnFit>[];

  /// Posts whose fitting was asked for.
  final List<String> fitted = <String>[];

  /// A shopper with no measurements: [fit] throws [NoMeasurementsError].
  bool noMeasurements = false;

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
  Future<TryOnLook> look(String postId) async => figmaLook(postId);

  @override
  Future<TryOnFit> fit(String postId) async {
    fitted.add(postId);
    if (noMeasurements) throw const NoMeasurementsError();
    if (fits.isNotEmpty) return fits.removeAt(0);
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
