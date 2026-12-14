import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// The You tab: the Figma header, counts off the lists, the four tabs.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<void> pump(WidgetTester tester, {SafetyRepositoryFake? safety}) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      reducedMotion: true,
      const ProfileScreen(),
      postRepository: PostRepositoryFake(now: () => pinned),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
      safetyRepository: safety,
      measurementRepository: MeasurementRepositoryFake(now: () => pinned),
      earningsRepository: EarningsRepositoryFake(
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a portrait iPad stacks the tabs under the header, full width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1032, 1376);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      reducedMotion: true,
      const ProfileScreen(),
      postRepository: PostRepositoryFake(now: () => pinned),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
      measurementRepository: MeasurementRepositoryFake(now: () => pinned),
      earningsRepository: EarningsRepositoryFake(
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();

    final tabs = tester.getRect(find.byType(ProfileTabs));
    final header = tester.getRect(find.text('Edit Profile'));
    expect(tabs.top, greaterThan(header.bottom));
    expect(tabs.width, greaterThan(800));
  });

  testWidgets('renders the header: handle, identity, counts off the lists, '
      'Edit Profile beside Share Profile', (tester) async {
    await pump(tester);

    expect(find.text('@temi.adeyemi'), findsOneWidget);
    expect(find.text('Temitope Adeyemi'), findsOneWidget);
    expect(
      find.text(
        'Lagos girl who lives in ankara and lace. Saving looks for owambe '
        'season.',
      ),
      findsOneWidget,
    );
    expect(find.text('Looks'), findsOneWidget);
    expect(find.text('Followers'), findsOneWidget);
    expect(find.text('Following'), findsOneWidget);
    // A shopper's Looks are the saved ones: the count is the grid's.
    expect(find.text('2'), findsWidgets);
    expect(find.text('Edit Profile'), findsOneWidget);
    expect(find.text('Share Profile'), findsOneWidget);
  });

  testWidgets('an item under review puts a banner over the header', (
    tester,
  ) async {
    final safety = SafetyRepositoryFake()
      ..reviewItems['p1'] = ReviewItem(
        id: 'p1',
        title: 'Strapless Ankara dress',
        postedAt: pinned,
      );
    await pump(tester, safety: safety);
    expect(find.text('Your post is under review'), findsOneWidget);
    expect(find.text('See Details'), findsOneWidget);
    expect(find.text('@temi.adeyemi'), findsOneWidget);
  });

  testWidgets('nothing under review, no banner', (tester) async {
    await pump(tester, safety: SafetyRepositoryFake());
    expect(find.text('Your post is under review'), findsNothing);
  });

  testWidgets('the avatar is an 86 px Story Ring with the add badge', (
    tester,
  ) async {
    await pump(tester);

    final ring = tester.widget<StoryRing>(find.byType(StoryRing));
    expect(ring.kind, StoryRingKind.ownAdd);
    expect(ring.size, StoryRingSize.xl);
  });

  testWidgets('the plus and the more control ride the header; more lists '
      'the vault, notifications, orders and settings', (tester) async {
    await pump(tester);

    expect(find.bySemanticsLabel('Create'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('More'));
    await tester.pumpAndSettle();
    expect(find.text('Measurement Vault'), findsWidgets);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Orders'), findsWidgets);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('choosing a more entry closes the sheet under a nested '
      'navigator', (tester) async {
    var chosen = 0;
    await tester.pumpApp(
      reducedMotion: true,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: ProfileMoreButton(
              title: 'Your Profile',
              entries: <ProfileMenuEntry>[
                ProfileMenuEntry(AppIcons.settings, 'Settings', () => chosen++),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('More'));
    await tester.pumpAndSettle();
    expect(find.text('Your Profile'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(chosen, 1);
    expect(find.text('Your Profile'), findsNothing);
  });

  testWidgets('four tabs: saved looks first, an empty Reels tab, an empty '
      'Tagged tab in the Figma words', (tester) async {
    await pump(tester);

    // Looks lists the account's own looks, so a shopper's is empty; the
    // saved set (2 seeded) opens from the Saved shortcut.
    expect(find.byType(ReelGridTile), findsNothing);
    expect(find.text('No looks yet'), findsOneWidget);
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(find.byType(ReelGridTile), findsNWidgets(2));
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Reels'));
    await tester.pumpAndSettle();
    expect(find.text('No Reels yet'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Tagged'));
    await tester.pumpAndSettle();
    expect(find.text('No tagged looks yet'), findsOneWidget);
    expect(
      find.text('Looks designers tag you in show up here.'),
      findsOneWidget,
    );
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester);
    await expectContentClearOfTopInsets(tester);
  });

  group('Own profile in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          reducedMotion: true,
          const ProfileScreen(),
          variant,
          postRepository: PostRepositoryFake(now: () => pinned),
          profileRepository: ProfileRepositoryFake(now: () => pinned),
          overrides: <Override>[
            clockProvider.overrideWith(
              (ref) =>
                  () => pinned,
            ),
          ],
        );

        expect(find.text('Temitope Adeyemi'), findsOneWidget);
        expect(find.text('Edit Profile'), findsOneWidget);
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;
        final name = tester.widget<Text>(find.text('Temitope Adeyemi'));
        expect(name.style?.color, colors.textPrimary);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
