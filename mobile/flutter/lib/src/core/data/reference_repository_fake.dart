import 'package:apparule/src/core/data/reference_repository.dart';

/// The dev set's exchange rates: the indicative naira rates the API serves.
const FxTable kSampleFxRates = FxTable(
  base: 'NGN',
  perUnit: <String, double>{
    'NGN': 1,
    'USD': 1500,
    'GBP': 1650,
    'EUR': 1400,
    'GHS': 140,
    'KES': 12,
    'ZAR': 87,
    'XOF': 2.66,
    'AED': 422,
    'KRW': 1.12,
    'JPY': 10.3,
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
    this.rates = kSampleFxRates,
  });

  final List<CountryInfo> countryList;
  final FxTable rates;

  @override
  Future<List<CountryInfo>> countries() async => countryList;

  @override
  Future<FxTable> fxRates() async => rates;
}
