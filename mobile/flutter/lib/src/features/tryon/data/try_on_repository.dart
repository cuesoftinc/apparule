import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The looks a customer tries on and the choices they save. The API has no
/// try-on route yet (garments are draped by Blender tooling), so the fake
/// serves every look until one lands.
abstract class TryOnRepository {
  /// The look for [postId] with its options and made-to-measure terms.
  Future<TryOnLook> look(String postId);

  /// Saves the chosen fabric and colour of the look; null where the garment
  /// offers none.
  Future<void> saveLook({
    required String postId,
    String? fabricId,
    String? colourId,
  });
}

/// A saved choice, as the fake keeps it.
typedef SavedLook = ({String postId, String? fabricId, String? colourId});

/// In-memory fake with Figma file A's Try On frame as its look.
class TryOnRepositoryFake implements TryOnRepository {
  final List<SavedLook> saved = <SavedLook>[];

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
  );

  @override
  Future<TryOnLook> look(String postId) async => figmaLook(postId);

  @override
  Future<void> saveLook({
    required String postId,
    String? fabricId,
    String? colourId,
  }) async {
    saved.add((postId: postId, fabricId: fabricId, colourId: colourId));
  }
}

/// The try-on repository; the fake until the API has a route.
final Provider<TryOnRepository> tryOnRepositoryProvider =
    Provider<TryOnRepository>((ref) => TryOnRepositoryFake());
