import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/in_memory_persistence.dart';

ProviderContainer _container(String? region) {
  final container = ProviderContainer(
    overrides: [
      deviceRegionProvider.overrideWithValue(region),
      persistenceServiceProvider.overrideWithValue(
        InMemoryPersistenceService(),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('starts from the phone region', () async {
    expect(
      _container('NG').read(heightUnitControllerProvider),
      HeightUnit.ftIn,
    );
    expect(
      _container('US').read(heightUnitControllerProvider),
      HeightUnit.ftIn,
    );
    expect(_container('FR').read(heightUnitControllerProvider), HeightUnit.cm);
    expect(_container(null).read(heightUnitControllerProvider), HeightUnit.cm);
  });

  test('the last explicit pick beats the region once it hydrates', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'height_unit': 'cm',
    });
    final container = _container('US');
    expect(container.read(heightUnitControllerProvider), HeightUnit.ftIn);
    await _settle();
    await _settle();
    expect(container.read(heightUnitControllerProvider), HeightUnit.cm);
  });

  test('a pick is remembered across launches', () async {
    final first = _container('FR');
    await first
        .read(heightUnitControllerProvider.notifier)
        .set(HeightUnit.ftIn);
    expect(first.read(heightUnitControllerProvider), HeightUnit.ftIn);
    expect(
      (await SharedPreferences.getInstance()).getString('height_unit'),
      'ftIn',
    );

    final second = _container('FR');
    second.read(heightUnitControllerProvider);
    await _settle();
    await _settle();
    expect(second.read(heightUnitControllerProvider), HeightUnit.ftIn);
  });

  test('a pick made before hydration finishes is not overwritten', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'height_unit': 'cm',
    });
    final container = _container('US');
    container.read(heightUnitControllerProvider);
    await container
        .read(heightUnitControllerProvider.notifier)
        .set(HeightUnit.ftIn);
    await _settle();
    await _settle();
    expect(container.read(heightUnitControllerProvider), HeightUnit.ftIn);
  });

  test('an unknown stored value falls back to the region', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'height_unit': 'cubits',
    });
    final container = _container('FR');
    container.read(heightUnitControllerProvider);
    await _settle();
    await _settle();
    expect(container.read(heightUnitControllerProvider), HeightUnit.cm);
  });
}
