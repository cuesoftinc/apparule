import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/data/reference_repository_fake.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fails the first [failures] reads of each, then serves the dev set.
class _Flaky extends ReferenceRepositoryFake {
  _Flaky(this.failures);

  int failures;
  int countryReads = 0;
  int rateReads = 0;

  @override
  Future<List<CountryInfo>> countries() async {
    countryReads++;
    if (countryReads <= failures) throw StateError('offline');
    return super.countries();
  }

  @override
  Future<FxTable> fxRates() async {
    rateReads++;
    if (rateReads <= failures) throw StateError('offline');
    return super.fxRates();
  }
}

void main() {
  testWidgets('countries and rates that failed are asked again, not kept '
      'broken for the session', (tester) async {
    final flaky = _Flaky(2);
    // The app's own policy (no retry) is the container's: the reference
    // providers carry their own.
    final container = ProviderContainer(
      retry: appProviderRetry,
      overrides: [referenceRepositoryProvider.overrideWithValue(flaky)],
    );
    addTearDown(container.dispose);
    final countries = container.listen(countriesProvider, (_, _) {});
    final rates = container.listen(fxRatesProvider, (_, _) {});

    await tester.pump();
    expect(countries.read().hasError, isTrue);
    expect(rates.read().hasError, isTrue);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(flaky.countryReads, 3);
    expect(flaky.rateReads, 3);
    expect(countries.read().value, isNotEmpty);
    expect(rates.read().value?.perUnit['USD'], 1500);
  });

  test('the retry backs off and settles at a minute', () {
    expect(referenceRetry(0, StateError('x')), const Duration(seconds: 2));
    expect(referenceRetry(2, StateError('x')), const Duration(seconds: 8));
    expect(referenceRetry(9, StateError('x')), const Duration(minutes: 1));
  });
}
