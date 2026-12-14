import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/data/portrait_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:flutter_test/flutter_test.dart';

/// The dev portrait is the picture of the body the account chose, as the
/// server dresses the portrait for that body: a man never gets the woman's.
void main() {
  for (final choice in BodyChoice.values) {
    test('the portrait of a ${choice.name} account is that body', () async {
      final repo = PortraitRepositoryFake(bodyChoice: () async => choice);
      final render = await repo.render();
      expect(render.imageUrl, kSampleBodyRendersByChoice[choice]!.front);
    });
  }

  test('a man is never shown the woman’s picture', () async {
    final repo = PortraitRepositoryFake(bodyChoice: () async => BodyChoice.men);
    expect(
      (await repo.render()).imageUrl,
      isNot(kSampleBodyRendersByChoice[BodyChoice.women]!.front),
    );
  });
}
