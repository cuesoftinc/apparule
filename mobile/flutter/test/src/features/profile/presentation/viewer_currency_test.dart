import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:apparule/src/core/utils/region_currency.dart';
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

Future<String?> _viewerCurrency({String? account, String? device}) async {
  final container = ProviderContainer(
    overrides: [
      settingsViewModelProvider.overrideWith(() => _Account(account)),
      deviceRegionProvider.overrideWithValue(device),
    ],
  );
  addTearDown(container.dispose);
  await container.read(settingsViewModelProvider.future);
  return container.read(viewerCurrencyProvider);
}

void main() {
  test("the account's own country names the viewer's currency", () async {
    expect(await _viewerCurrency(account: 'GB', device: 'NG'), 'GBP');
    expect(await _viewerCurrency(account: 'gh', device: 'US'), 'GHS');
  });

  test("the phone's region answers when the account names none", () async {
    expect(await _viewerCurrency(device: 'FR'), 'EUR');
    expect(await _viewerCurrency(account: 'AQ', device: 'JP'), 'JPY');
  });

  test('no currency is assumed when neither names one', () async {
    expect(await _viewerCurrency(), isNull);
    expect(await _viewerCurrency(account: 'AQ', device: 'AQ'), isNull);
  });

  test('every euro area member prices in euros', () {
    // The 21 members since Bulgaria joined on 1 January 2026.
    const members = <String>[
      'AT', 'BE', 'BG', 'HR', 'CY', 'EE', 'FI', 'FR', 'DE', 'GR', 'IE', //
      'IT', 'LV', 'LT', 'LU', 'MT', 'NL', 'PT', 'SK', 'SI', 'ES',
    ];
    for (final member in members) {
      expect(currencyForRegion(member), 'EUR', reason: member);
    }
  });

  test('a Bulgarian account or phone reads prices in euros', () async {
    expect(await _viewerCurrency(account: 'BG'), 'EUR');
    expect(await _viewerCurrency(device: 'BG'), 'EUR');
  });

  test('every region currency is in the money table', () {
    expect(kRegionCurrencies, isNotEmpty);
    for (final entry in kRegionCurrencies.entries) {
      expect(kCurrencies, contains(entry.value), reason: entry.key);
      expect(entry.key, matches(RegExp(r'^[A-Z]{2}$')));
    }
    expect(currencyForRegion(' ng '), 'NGN');
    expect(currencyForRegion(''), isNull);
    expect(currencyForRegion(null), isNull);
  });
}
