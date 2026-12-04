import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository_api.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// The prod entrypoint runs on [prodOverrides]: the real auth repository
// over the fake set, so the emailed-code request carries the device check.

void main() {
  test('prod auth is the API repository, not the fake', () {
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(Dio()),
        ...prodOverrides(),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(authRepositoryProvider), isA<AuthRepositoryApi>());
  });

  test('the fake set alone is still the fake auth repository', () {
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(authRepositoryProvider), isA<AuthRepositoryFake>());
  });

  test('prod keeps every other repository on the fake set', () {
    final fake = fakeRepositoryOverrides();
    final prod = prodOverrides();
    // the real auth override takes the place of the fake one
    expect(prod.length, fake.length);
  });
}
