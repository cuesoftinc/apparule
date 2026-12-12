import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/profile/data/measurement_unit_provider.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ProviderContainer containerWith(ProfileRepositoryFake profile) {
    final container = ProviderContainer(
      overrides: [profileRepositoryProvider.overrideWithValue(profile)],
    );
    addTearDown(container.dispose);
    container.listen(measurementUnitProvider, (_, _) {});
    return container;
  }

  test('a saved cm preference is the unit measurements show in', () async {
    final profile = ProfileRepositoryFake()..measurementUnit_ = 'cm';
    final container = containerWith(profile);

    expect(container.read(measurementUnitProvider), MeasureUnit.inch);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(measurementUnitProvider), MeasureUnit.cm);
  });

  test('inches stand when none is saved', () async {
    final container = containerWith(ProfileRepositoryFake());

    await Future<void>.delayed(Duration.zero);
    expect(container.read(measurementUnitProvider), MeasureUnit.inch);
  });

  test('a pick shows at once and is saved to the account', () async {
    final profile = ProfileRepositoryFake()..measurementUnit_ = 'in';
    final container = containerWith(profile);

    await container.read(measurementUnitProvider.notifier).pick(MeasureUnit.cm);

    expect(container.read(measurementUnitProvider), MeasureUnit.cm);
    expect(await profile.measurementUnit(), 'cm');
  });
}
