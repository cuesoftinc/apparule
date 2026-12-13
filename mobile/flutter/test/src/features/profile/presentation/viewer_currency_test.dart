import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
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

Future<String?> _accountCountry(String? country) async {
  final container = ProviderContainer(
    overrides: [
      settingsViewModelProvider.overrideWith(() => _Account(country)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(settingsViewModelProvider.future);
  return container.read(accountCountryProvider);
}

void main() {
  test("is the account's own country, in capitals", () async {
    expect(await _accountCountry('GB'), 'GB');
    expect(await _accountCountry(' gh '), 'GH');
  });

  test('is unknown when the account names none, never assumed', () async {
    expect(await _accountCountry(null), isNull);
    expect(await _accountCountry(''), isNull);
  });
}
