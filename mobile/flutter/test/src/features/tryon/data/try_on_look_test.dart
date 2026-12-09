import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('fitFor', () {
    test('a body at or under the garment fits', () {
      expect(fitFor(92.7, 94), FitVerdict.fits);
      expect(fitFor(94, 94), FitVerdict.fits);
    });

    test('a body over the garment is tight', () {
      expect(fitFor(104.1, 102), FitVerdict.tight);
    });
  });

  group('TryOnRepositoryFake', () {
    test('serves the Figma look for any post', () async {
      final look = await TryOnRepositoryFake().look('p9');
      expect(look.id, 'p9');
      expect(look.title, 'Ankara Mermaid Dress');
      expect(look.fabrics.map((f) => f.name), <String>[
        'Ankara',
        'Aso Oke',
        'Lace',
      ]);
      expect(look.colours.first.name, 'Indigo Mist');
      expect(look.leadDays, 14);
      expect(look.priceCents, 14800000);
    });

    test('the Figma look has a ready 3D garment', () async {
      final look = await TryOnRepositoryFake().look('p9');
      expect(look.isTryable, isTrue);
      expect(look.garment3d!.baseColour, '#8e9ab5');
    });

    test('fits a ready glb, then none without measurements', () async {
      final repo = TryOnRepositoryFake();
      expect((await repo.fit('p9')).processing, isFalse);
      repo.noMeasurements = true;
      await expectLater(repo.fit('p9'), throwsA(isA<NoMeasurementsError>()));
      expect(repo.fitted, <String>['p9', 'p9']);
    });

    test('keeps what was saved', () async {
      final repo = TryOnRepositoryFake();
      await repo.saveLook(postId: 'p1', fabricId: 'lace', colourId: 'rose');
      expect(repo.saved.single, (
        postId: 'p1',
        fabricId: 'lace',
        colourId: 'rose',
      ));
    });
  });
}
