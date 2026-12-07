import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One country: its ISO 3166 code, its name and the ISO 4217 currency it
/// uses (empty where none is named).
@immutable
class CountryInfo {
  const CountryInfo({
    required this.code,
    required this.name,
    required this.currency,
  });

  final String code;
  final String name;
  final String currency;
}

/// Exchange rates: what one whole unit of each currency costs in [base].
@immutable
class FxTable {
  const FxTable({required this.base, required this.perUnit});

  final String base;
  final Map<String, double> perUnit;
}

/// The reference data screens share: every country, and the exchange rates
/// prices are converted with.
abstract class ReferenceRepository {
  Future<List<CountryInfo>> countries();

  Future<FxTable> fxRates();
}

/// Overridden per entrypoint (di.dart): the API, or the fake on dev.
final Provider<ReferenceRepository> referenceRepositoryProvider =
    Provider<ReferenceRepository>(
      (ref) => throw UnimplementedError(
        'referenceRepositoryProvider is overridden by fakeRepositoryOverrides',
      ),
    );

/// Every country, by name; read once per session.
final FutureProvider<List<CountryInfo>> countriesProvider =
    FutureProvider<List<CountryInfo>>(
      (ref) => ref.watch(referenceRepositoryProvider).countries(),
    );

/// The exchange rates; read once per session.
final FutureProvider<FxTable> fxRatesProvider = FutureProvider<FxTable>(
  (ref) => ref.watch(referenceRepositoryProvider).fxRates(),
);

/// The country with ISO code [code] in [countries], or null.
CountryInfo? countryByCode(Iterable<CountryInfo>? countries, String? code) {
  if (countries == null || code == null) return null;
  final upper = code.toUpperCase();
  return countries.where((c) => c.code == upper).firstOrNull;
}
