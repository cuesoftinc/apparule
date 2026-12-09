import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/currency_picker.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// The New Campaign pickers (Button, Location, Currency) at the six tablet
/// sizes: a tap on a row hands the choice back, closes only the popover and
/// leaves the form where it was.
const List<Size> _sizes = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
  Size(1194, 834),
  Size(800, 1280),
  Size(1280, 800),
];

Future<void> _open(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
    viewerPersona: ViewerPersona.designer,
    adsRepository: AdsRepositoryFake(),
  );
  routerOf(tester).go('/ads/cmp-adaora-mermaid/edit');
  await tester.pumpAndSettle();
}

Uri _here(WidgetTester tester) =>
    routerOf(tester).routerDelegate.currentConfiguration.uri;

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

void main() {
  for (final size in _sizes) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    group('New Campaign pickers at $name', () {
      testWidgets('Button: a row sets the value and the form stays', (
        tester,
      ) async {
        await _open(tester, size);
        final before = _here(tester);
        await tester.tap(find.text('Button'));
        await tester.pumpAndSettle();
        expect(find.byType(MenuItem), findsWidgets);
        await tester.tap(find.text('Request This Look').last);
        await tester.pumpAndSettle();
        expect(find.byType(MenuItem), findsNothing);
        expect(_here(tester), before);
        expect(find.text('Request This Look'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Location: a row is chosen and the form stays', (
        tester,
      ) async {
        await _open(tester, size);
        final before = _here(tester);
        await _next(tester);
        await tester.tap(find.text('Location'));
        await tester.pumpAndSettle();
        expect(find.byType(MenuItem), findsWidgets);
        final picked = find.byType(MenuItem).first;
        await tester.tap(picked);
        await tester.pumpAndSettle();
        expect(find.byType(MenuItem), findsNothing);
        expect(_here(tester), before);
        expect(find.text('Location'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Currency: a row is chosen and the form stays', (
        tester,
      ) async {
        await _open(tester, size);
        final before = _here(tester);
        await _next(tester);
        await _next(tester);
        await tester.tap(find.text('Currency'));
        await tester.pumpAndSettle();
        expect(find.byType(CurrencyPicker), findsOneWidget);
        await tester.tap(
          find
              .descendant(
                of: find.byType(CurrencyPicker),
                matching: find.byType(Semantics),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(CurrencyPicker), findsNothing);
        expect(_here(tester), before);
        expect(find.text('Currency'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
