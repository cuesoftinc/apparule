import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/features/ads/data/ads_json.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Image;

import 'ads_screens_test.dart' show open;

/// No country is assumed for an ad: a new campaign starts on the viewer's
/// region, a boost (and any ad that names none) is shown everywhere.
void main() {
  Future<void> toAudience(WidgetTester tester, String? region) async {
    await open(
      tester,
      '/ads/new',
      overrides: [deviceRegionProvider.overrideWithValue(region)],
    );
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Who Should See It'), findsOneWidget);
  }

  testWidgets("a new campaign's audience starts on the viewer's region", (
    tester,
  ) async {
    await toAudience(tester, 'GH');
    expect(find.text('Ghana'), findsOneWidget);
    expect(find.text('Nigeria'), findsNothing);
    expect(find.text('Everywhere'), findsNothing);
  });

  testWidgets('with no region known it is shown everywhere, never a fixed '
      'country', (tester) async {
    await toAudience(tester, null);
    expect(find.text('Everywhere'), findsOneWidget);
    expect(find.text('Nigeria'), findsNothing);
  });

  test('an audience that names no country sends no region, and reads back '
      'as none', () {
    const boost = AudienceDraft();
    expect(boost.country, isNull);
    expect(boost.toJson()['regions'], isEmpty);
    expect(audienceFromJson(boost.toJson()).country, isNull);
    expect(
      audienceFromJson(<String, dynamic>{'kind': 'everyone'}).country,
      isNull,
    );
    const ghana = AudienceDraft(country: 'GH');
    expect(ghana.toJson()['regions'], <Map<String, String>>[
      <String, String>{'country': 'GH'},
    ]);
    expect(audienceFromJson(ghana.toJson()).country, 'GH');
  });
}
