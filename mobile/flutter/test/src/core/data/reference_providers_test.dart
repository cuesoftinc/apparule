import 'dart:async';

import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/data/reference_repository_fake.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

/// A countries read that never answers.
class _Silent extends ReferenceRepositoryFake {
  const _Silent();

  @override
  Future<List<CountryInfo>> countries() =>
      Completer<List<CountryInfo>>().future;
}

/// Boots a scope over [repository] and hands back a widget's ref.
Future<WidgetRef> _refOver(
  WidgetTester tester,
  ReferenceRepository repository,
) async {
  late WidgetRef out;
  await tester.pumpWidget(
    ProviderScope(
      retry: appProviderRetry,
      overrides: [referenceRepositoryProvider.overrideWithValue(repository)],
      child: Consumer(
        builder: (_, ref, _) {
          out = ref;
          return const SizedBox();
        },
      ),
    ),
  );
  return out;
}

void main() {
  testWidgets('a tap reading a failing reference settles at once, never '
      'waiting on a retrying read', (tester) async {
    final flaky = _Flaky(1000);
    final ref = await _refOver(tester, flaky);
    var countries = <CountryInfo>[
      const CountryInfo(code: 'X', name: 'X', currency: ''),
    ];
    FxTable? rates = const FxTable(base: 'X', perUnit: <String, double>{});
    var settled = 0;
    unawaited(
      readReference(ref, countriesProvider).then((v) {
        countries = v ?? const <CountryInfo>[];
        settled++;
      }),
    );
    unawaited(
      readReference(ref, fxRatesProvider).then((v) {
        rates = v;
        settled++;
      }),
    );
    await tester.pump();
    await tester.pump();
    expect(settled, 2);
    expect(countries, isEmpty);
    expect(rates, isNull);

    // Again while the providers are retrying: still at once.
    settled = 0;
    unawaited(readReference(ref, countriesProvider).then((_) => settled++));
    await tester.pump();
    expect(settled, 1);
    expect(flaky.countryReads, 1);
  });

  testWidgets('a served reference answers, and a read that never lands '
      'gives up after the wait', (tester) async {
    var ref = await _refOver(tester, const ReferenceRepositoryFake());
    List<CountryInfo>? served;
    unawaited(readReference(ref, countriesProvider).then((v) => served = v));
    await tester.pump();
    await tester.pump();
    expect(served, isNotEmpty);

    await tester.pumpWidget(const SizedBox());
    ref = await _refOver(tester, const _Silent());
    var settled = false;
    List<CountryInfo>? silent = const <CountryInfo>[];
    unawaited(
      readReference(ref, countriesProvider).then((v) {
        silent = v;
        settled = true;
      }),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(settled, isFalse);
    await tester.pump(referenceWait);
    expect(settled, isTrue);
    expect(silent, isNull);
  });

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
