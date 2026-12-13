import 'dart:convert';

import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:apparule/src/core/media/latest_photo_service_fake.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/reels/presentation/reel_record_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

class _Designer extends EarningsRepositoryFake {
  _Designer() : super(resolveDelay: Duration.zero);

  @override
  Future<DesignerStatus> status() async => const DesignerStatus(enabled: true);
}

Future<void> _open(WidgetTester tester, LatestPhotoServiceFake photos) async {
  tester.view
    ..physicalSize = const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const ReelRecordScreen(),
    earningsRepository: _Designer(),
    latestPhotoService: photos,
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

Finder _tile(Finder matching) =>
    find.descendant(of: find.bySemanticsLabel('Gallery'), matching: matching);

void main() {
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAE'
    'hQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  testWidgets('a granted library fills the Reel gallery tile', (tester) async {
    await _open(tester, LatestPhotoServiceFake(photo: pixel));
    expect(_tile(find.byType(Image)), findsOneWidget);
    expect(_tile(find.byIcon(AppIcons.image)), findsNothing);
  });

  testWidgets('a declined library keeps the Reel gallery icon', (tester) async {
    await _open(
      tester,
      LatestPhotoServiceFake(access: LatestPhotoAccess.denied),
    );
    expect(_tile(find.byType(Image)), findsNothing);
    expect(_tile(find.byIcon(AppIcons.image)), findsOneWidget);
  });
}
