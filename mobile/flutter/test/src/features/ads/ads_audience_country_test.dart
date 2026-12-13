import 'dart:async' show unawaited;
import 'dart:ui' show Size;

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/features/ads/data/ads_json.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Image, Scaffold, Scrollable;

import '../../../helpers/boot_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;

/// The ads fake that keeps every draft it is sent.
class _Recording extends AdsRepositoryFake {
  _Recording() : super(viewer: ViewerPersona.designer.username);

  final List<AdDraft> sent = <AdDraft>[];

  @override
  Future<Campaign> create(AdDraft draft) {
    sent.add(draft);
    return super.create(draft);
  }
}

Future<void> _boot(
  WidgetTester tester,
  AdsRepositoryFake ads, {
  required String? country,
}) async {
  useWindow(tester, const Size(393, 852));
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: ViewerPersona.designer,
    reducedMotion: true,
    preferences: <String, Object>{'capture_guide_seen': true},
    adsRepository: ads,
    earningsRepository: EarningsRepositoryFake(
      viewer: ViewerPersona.designer.username,
      resolveDelay: Duration.zero,
    ),
    overrides: [
      accountCountryProvider.overrideWithValue(country),
      // No phone region either: the account alone names the country.
      deviceRegionProvider.overrideWithValue(null),
      viewerCurrencyProvider.overrideWithValue('NGN'),
    ],
  );
}

void main() {
  group('AudienceDraft', () {
    test('names no country until one is given, and then reaches it', () {
      const none = AudienceDraft();
      expect(none.country, isNull);
      expect(none.toJson()['regions'], isEmpty);
      expect(const AudienceDraft(country: 'GH').toJson()['regions'], <Object>[
        <String, String>{'country': 'GH'},
      ]);
    });

    test('a campaign read back with no region names no country', () {
      expect(
        audienceFromJson(<String, Object?>{'kind': 'everyone'}).country,
        isNull,
      );
      expect(
        audienceFromJson(<String, Object?>{
          'kind': 'everyone',
          'regions': <Object?>[],
        }).country,
        isNull,
      );
      expect(
        audienceFromJson(<String, Object?>{
          'kind': 'everyone',
          'regions': <Object?>[
            <String, Object?>{'country': 'KE'},
          ],
        }).country,
        'KE',
      );
    });
  });

  group('Boost', () {
    Future<_Recording> boost(WidgetTester tester, String? country) async {
      final ads = _Recording();
      await _boot(tester, ads, country: country);
      routerOf(tester).go('/');
      await tester.pumpAndSettle();
      unawaited(
        showBoostSheet(
          tester.element(find.byType(Scaffold).first),
          postId: 'post-iyabo-agbada-royal',
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.textContaining('Boost for '));
      await tester.pumpAndSettle();
      expect(ads.sent, hasLength(1));
      return ads;
    }

    testWidgets("reaches the account's own country", (tester) async {
      final ads = await boost(tester, 'GH');
      expect(ads.sent.single.audience.country, 'GH');
      expect(ads.sent.single.audience.toJson()['regions'], <Object>[
        <String, String>{'country': 'GH'},
      ]);
    });

    testWidgets('with no country known reaches everywhere, never one '
        'assumed', (tester) async {
      final ads = await boost(tester, null);
      expect(ads.sent.single.audience.country, isNull);
      expect(ads.sent.single.audience.toJson()['regions'], isEmpty);
    });
  });

  group('New Campaign Location', () {
    Future<void> toAudience(WidgetTester tester, String? country) async {
      await _boot(tester, _Recording(), country: country);
      routerOf(tester).go('/ads/new');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Image).first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Continue'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Who Should See It'), findsOneWidget);
    }

    testWidgets('opens on the empty picker when no country is known', (
      tester,
    ) async {
      await toAudience(tester, null);
      expect(find.text('Everywhere'), findsOneWidget);
      expect(find.text('Nigeria'), findsNothing);

      await tester.tap(find.text('Everywhere'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kenya'));
      await tester.pumpAndSettle();
      expect(find.text('Kenya'), findsOneWidget);
      expect(find.text('Everywhere'), findsNothing);
    });

    testWidgets('with no country picked, Review says Everywhere and the '
        'campaign names no region', (tester) async {
      final ads = _Recording();
      await _boot(tester, ads, country: null);
      routerOf(tester).go('/ads/new');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Image).first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Continue'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Continue'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.scrollUntilVisible(
        find.text('Continue'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.textContaining('· Everywhere'), findsOneWidget);
      expect(find.textContaining('· Nigeria'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Submit for Review'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Submit for Review'));
      await tester.pumpAndSettle();
      expect(ads.sent.single.audience.toJson()['regions'], isEmpty);
    });

    testWidgets("opens on the account's own country", (tester) async {
      await toAudience(tester, 'GH');
      expect(find.text('Ghana'), findsOneWidget);
      expect(find.text('Everywhere'), findsNothing);
    });
  });
}
