import 'package:apparule/src/core/data/reference_repository.dart';

const List<({String currency, double perUnit})> _sampleRates =
    <({String currency, double perUnit})>[
      (currency: 'NGN', perUnit: 1),
      (currency: 'USD', perUnit: 1500),
      (currency: 'GBP', perUnit: 1650),
      (currency: 'EUR', perUnit: 1400),
      (currency: 'GHS', perUnit: 140),
      (currency: 'KES', perUnit: 12),
      (currency: 'ZAR', perUnit: 87),
      (currency: 'XOF', perUnit: 2.66),
      (currency: 'AED', perUnit: 422),
      (currency: 'KRW', perUnit: 1.12),
      (currency: 'JPY', perUnit: 10.3),
    ];

/// The dev set's exchange rates: the indicative naira rates the API serves.
final FxTable kSampleFxRates = FxTable(
  base: _sampleRates.first.currency,
  perUnit: <String, double>{
    for (final rate in _sampleRates) rate.currency: rate.perUnit,
  },
);

/// The dev set's countries: the ones the sample world and its rates cover.
const List<CountryInfo> kSampleCountries = <CountryInfo>[
  CountryInfo(code: 'FR', name: 'France', currency: 'EUR'),
  CountryInfo(code: 'DE', name: 'Germany', currency: 'EUR'),
  CountryInfo(code: 'GH', name: 'Ghana', currency: 'GHS'),
  CountryInfo(code: 'JP', name: 'Japan', currency: 'JPY'),
  CountryInfo(code: 'KE', name: 'Kenya', currency: 'KES'),
  CountryInfo(code: 'NG', name: 'Nigeria', currency: 'NGN'),
  CountryInfo(code: 'SN', name: 'Senegal', currency: 'XOF'),
  CountryInfo(code: 'ZA', name: 'South Africa', currency: 'ZAR'),
  CountryInfo(code: 'KR', name: 'South Korea', currency: 'KRW'),
  CountryInfo(code: 'AE', name: 'United Arab Emirates', currency: 'AED'),
  CountryInfo(code: 'GB', name: 'United Kingdom', currency: 'GBP'),
  CountryInfo(code: 'US', name: 'United States', currency: 'USD'),
];

/// Reference data for the dev set.
class ReferenceRepositoryFake implements ReferenceRepository {
  const ReferenceRepositoryFake({
    this.countryList = kSampleCountries,
    this.rates,
  });

  final List<CountryInfo> countryList;

  /// The rates served; null serves [kSampleFxRates].
  final FxTable? rates;

  @override
  Future<List<CountryInfo>> countries() async => countryList;

  @override
  Future<FxTable> fxRates() async => rates ?? kSampleFxRates;
}
