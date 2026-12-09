import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository_api.dart';
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('enable and disable are idempotent and persist', () async {
    final fake = RolesRepositoryFake();

    expect(await fake.roles(), isEmpty);
    expect(await fake.enable(modelRole), <String>{modelRole});
    expect(await fake.enable(modelRole), <String>{modelRole});
    expect(await fake.enable(organiserRole), <String>{
      modelRole,
      organiserRole,
    });
    expect(await fake.disable(modelRole), <String>{organiserRole});
    expect(await fake.disable(modelRole), <String>{organiserRole});
  });

  test('a minor cannot enable the organiser role but can be a model', () async {
    final fake = RolesRepositoryFake(isAdult: () => false);

    await expectLater(
      fake.enable(organiserRole),
      throwsA(
        isA<NoAccessError>().having((e) => e.reason, 'reason', 'age_band'),
      ),
    );
    expect(await fake.enable(modelRole), <String>{modelRole});
  });

  test('myRolesProvider reads and follows the switches', () async {
    final container = ProviderContainer(
      overrides: [
        rolesRepositoryProvider.overrideWithValue(
          RolesRepositoryFake(roles: <String>{modelRole}),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(await container.read(myRolesProvider.future), <String>{modelRole});
    await container.read(myRolesProvider.notifier).enable(organiserRole);
    expect(container.read(myRolesProvider).value, <String>{
      modelRole,
      organiserRole,
    });
    await container.read(myRolesProvider.notifier).disable(modelRole);
    expect(container.read(myRolesProvider).value, <String>{organiserRole});
  });

  test('rolesFromJson reads the roles list', () {
    expect(
      rolesFromJson(<String, dynamic>{
        'roles': <String>['organiser', 'model'],
      }),
      <String>{'organiser', 'model'},
    );
    expect(rolesFromJson(<String, dynamic>{}), isEmpty);
    expect(rolesFromJson(null), isEmpty);
  });
}
