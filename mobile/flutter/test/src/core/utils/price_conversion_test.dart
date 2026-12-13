import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/data/reference_repository_fake.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final rates = kSampleFxRates;

  group('convertedByLocale', () {
    test('writes the converted amount by the viewer locale', () {
      final en = convertedByLocale(
        72000,
        from: 'GBP',
        to: 'NGN',
        rates: rates,
        locale: 'en',
      );
      expect(en, '₦1,188,000');
      final de = convertedByLocale(
        72000,
        from: 'GBP',
        to: 'NGN',
        rates: rates,
        locale: 'de',
      );
      expect(de, contains('.'));
      expect(de, isNot(contains(',')));
    });

    test('is null for the same currency or a missing rate', () {
      expect(
        convertedByLocale(
          100,
          from: 'NGN',
          to: 'NGN',
          rates: rates,
          locale: 'en',
        ),
        isNull,
      );
      expect(
        convertedByLocale(
          100,
          from: 'GBP',
          to: null,
          rates: rates,
          locale: 'en',
        ),
        isNull,
      );
      expect(
        convertedByLocale(
          100,
          from: 'XXX',
          to: 'NGN',
          rates: rates,
          locale: 'en',
        ),
        isNull,
      );
    });
  });

  group('convertedCompact', () {
    test('pounds read as about naira in millions', () {
      expect(
        convertedCompact(72000, from: 'GBP', to: 'NGN', rates: rates),
        '₦1.2m',
      );
    });

    test('thousands round to k and small amounts stay whole', () {
      expect(
        convertedCompact(1000, from: 'GBP', to: 'NGN', rates: rates),
        '₦17k',
      );
      expect(
        convertedCompact(100, from: 'KES', to: 'NGN', rates: rates),
        '₦12',
      );
    });

    test('a currency with no minor unit reads its major amount', () {
      expect(
        convertedCompact(128000, from: 'JPY', to: 'NGN', rates: rates),
        '₦1.3m',
      );
    });

    test('the same currency or an unknown one has no conversion', () {
      expect(
        convertedCompact(500000, from: 'NGN', to: 'NGN', rates: rates),
        isNull,
      );
      expect(
        convertedCompact(500, from: 'XXX', to: 'NGN', rates: rates),
        isNull,
      );
    });

    test('converts into another viewer currency through the base', () {
      expect(
        convertedCompact(165000, from: 'NGN', to: 'GBP', rates: rates),
        '£1',
      );
      expect(
        convertedCompact(100000, from: 'GBP', to: 'USD', rates: rates),
        r'$1.1k',
      );
    });

    test('nothing converts before the viewer currency and rates arrive', () {
      expect(
        convertedCompact(72000, from: 'GBP', to: null, rates: rates),
        isNull,
      );
      expect(
        convertedCompact(72000, from: 'GBP', to: 'NGN', rates: null),
        isNull,
      );
    });

    test('the rates served are the ones used', () {
      const served = FxTable(
        base: 'NGN',
        perUnit: <String, double>{'NGN': 1, 'GBP': 2000},
      );
      expect(
        convertedCompact(100000, from: 'GBP', to: 'NGN', rates: served),
        '₦2m',
      );
    });
  });

  group('viewerCurrencyProvider', () {
    ProviderContainer container(String? region) {
      final c = ProviderContainer(
        overrides: <Override>[
          deviceRegionProvider.overrideWithValue(region),
          referenceRepositoryProvider.overrideWithValue(
            const ReferenceRepositoryFake(
              countryList: <CountryInfo>[
                CountryInfo(code: 'BR', name: 'Brazil', currency: 'BRL'),
                CountryInfo(
                  code: 'GB',
                  name: 'United Kingdom',
                  currency: 'GBP',
                ),
                CountryInfo(code: 'AQ', name: 'Antarctica', currency: ''),
              ],
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<String?> read(String? region) async {
      final c = container(region);
      await c.read(countriesProvider.future);
      return c.read(viewerCurrencyProvider);
    }

    test("is the currency of the phone's region", () async {
      expect(await read('GB'), 'GBP');
      expect(await read('br'), 'BRL');
    });

    test(
      'is unknown for no region, a region not listed, or no currency',
      () async {
        expect(await read(null), isNull);
        expect(await read('NG'), isNull);
        expect(await read('AQ'), isNull);
      },
    );

    test('is unknown until the countries arrive', () {
      expect(container('GB').read(viewerCurrencyProvider), isNull);
    });
  });
}
