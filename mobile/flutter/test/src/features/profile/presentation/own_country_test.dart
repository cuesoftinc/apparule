import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/own_country.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Account extends SettingsViewModel {
  _Account(this.country);

  final String? country;

  @override
  Future<Profile?> build() async => Profile(
    id: 'a-1',
    username: 'ada',
    displayName: 'Ada',
    email: 'ada@example.test',
    location: country == null
        ? null
        : ProfileLocation(city: 'City', state: '', country: country!),
  );
}

Future<String?> _startingCountry({String? account, String? device}) async {
  final container = ProviderContainer(
    overrides: [
      settingsViewModelProvider.overrideWith(() => _Account(account)),
      deviceRegionProvider.overrideWithValue(device),
    ],
  );
  addTearDown(container.dispose);
  await container.read(settingsViewModelProvider.future);
  return container.read(ownCountryProvider);
}

/// A form's starting country is the account's own, else the device's region,
/// else none: never a fixed country, so a phone set to Kenya or Brazil starts
/// on its own.
void main() {
  test("the account's saved country wins over the device's", () async {
    expect(await _startingCountry(account: 'GH', device: 'KE'), 'GH');
  });

  test('without a saved country the device region is used', () async {
    for (final region in <String>['KE', 'BR', 'GB', 'NG']) {
      expect(await _startingCountry(device: region), region);
    }
    expect(await _startingCountry(account: '', device: 'ke'), 'KE');
  });

  test('with neither the form starts on no country', () async {
    expect(await _startingCountry(), isNull);
    expect(ownCountryCode(account: ' ', device: ''), isNull);
  });
}
