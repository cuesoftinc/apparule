import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/your_body_screen.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/pending_image.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/pump_fit_screen.dart';
import '../../../helpers/reduced_motion.dart';

/// Every wait the 6 Dec skeleton audit marked for a skeleton draws the
/// Figma-matched sweep and no spinner, and the sweep stops under reduced
/// motion (MI-19).

class _PendingProfile extends ProfileRepositoryFake {
  @override
  Future<Profile?> me() => Completer<Profile?>().future;
}

class _PendingResolve extends EarningsRepositoryFake {
  _PendingResolve() : super(viewer: 'maisonadaora');

  @override
  Future<BankResolution> resolveBank(String bankCode, String accountNumber) =>
      Completer<BankResolution>().future;
}

class _PendingBody implements BodyRepository {
  @override
  Future<BodyProfile?> currentBody() => Completer<BodyProfile?>().future;

  @override
  Future<Body3DModel?> body3d() => Completer<Body3DModel?>().future;
}

class _PendingLook extends TryOnRepositoryFake {
  @override
  Future<TryOnLook> look(String postId) => Completer<TryOnLook>().future;
}

class _PendingOrders extends OrderRepositoryFake {
  @override
  Future<List<Order>> orders() => Completer<List<Order>>().future;
}

class _PendingVault extends MeasurementRepositoryFake {
  @override
  Future<List<MeasurementSession>> vaultSessions() =>
      Completer<List<MeasurementSession>>().future;
}

class _PendingPost extends PostRepositoryFake {
  @override
  Future<Post> post(String id) => Completer<Post>().future;
}

class _PendingFeed extends PostRepositoryFake {
  @override
  Future<List<Post>> homeFeed() => Completer<List<Post>>().future;
}

typedef _Pump = Future<void> Function(WidgetTester tester);

Future<void> _pumpApp(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(393, 852),
  ProfileRepositoryFake? profile,
  EarningsRepositoryFake? earnings,
  OrderRepositoryFake? orders,
  MeasurementRepositoryFake? measurements,
  PostRepositoryFake? posts,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    screen,
    profileRepository: profile,
    earningsRepository: earnings,
    orderRepository: orders,
    measurementRepository: measurements,
    postRepository: posts,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

final Map<String, _Pump> _screens = <String, _Pump>{
  'Edit profile': (tester) =>
      _pumpApp(tester, const EditProfileScreen(), profile: _PendingProfile()),
  'Payout account resolving': (tester) async {
    await _pumpApp(
      tester,
      const PayoutAccountScreen(),
      size: const Size(393, 1000),
      earnings: _PendingResolve(),
    );
    await tester.tap(find.byType(AppSelectField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GTBank').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0123456789');
    await tester.pump(const Duration(milliseconds: 100));
  },
  'Your Body': (tester) => pumpFitScreen(
    tester,
    YourBodyScreen(
      onBack: () {},
      onRetake: () {},
      onTryLooks: () {},
    ),
    brightness: Brightness.light,
    platform: TargetPlatform.iOS,
    overrides: <Override>[
      bodyRepositoryProvider.overrideWithValue(_PendingBody()),
    ],
  ),
  'Try On': (tester) => pumpFitScreen(
    tester,
    TryOnScreen(postId: 'p1', onBack: () {}, onOrder: (_, _) {}),
    brightness: Brightness.light,
    platform: TargetPlatform.iOS,
    overrides: <Override>[
      tryOnRepositoryProvider.overrideWithValue(_PendingLook()),
    ],
  ),
  'Orders': (tester) =>
      _pumpApp(tester, const OrdersScreen(), orders: _PendingOrders()),
  'Vault': (tester) =>
      _pumpApp(tester, const VaultScreen(), measurements: _PendingVault()),
  'Post detail on an expanded window': (tester) => _pumpApp(
    tester,
    const PostDetailScreen(postId: 'post-iyabo-agbada-royal'),
    size: const Size(1133, 744),
    posts: _PendingPost(),
  ),
};

void main() {
  for (final entry in _screens.entries) {
    group(entry.key, () {
      testWidgets('draws skeletons that sweep and no spinner', (tester) async {
        await entry.value(tester);
        expect(find.byType(Skeleton), findsWidgets);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester.binding.transientCallbackCount,
          greaterThan(0),
          reason: 'the skeleton sweep is running',
        );
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('the skeletons stand still under reduced motion', (
        tester,
      ) async {
        disableTestAnimations(tester);
        await entry.value(tester);
        expect(find.byType(Skeleton), findsWidgets);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(const SizedBox());
      });
    });
  }

  group('Orders loading', () {
    testWidgets('is three order cards in the loaded list layout', (
      tester,
    ) async {
      await _screens['Orders']!(tester);
      expect(
        find.byKey(const ValueKey<String>('orders-skeleton-card')),
        findsNWidgets(3),
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is SkeletonRow && w.kind == SkeletonRowKind.orderCard,
        ),
        findsNothing,
      );
      expect(find.byType(AppBone), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Vault loading', () {
    testWidgets('ends in two 52 px button blocks', (tester) async {
      await _screens['Vault']!(tester);
      expect(find.byType(SkeletonButton), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Post detail loading on an expanded window', () {
    testWidgets('draws the media block beside loading comment rows', (
      tester,
    ) async {
      await _screens['Post detail on an expanded window']!(tester);
      expect(
        find.byWidgetPredicate(
          (w) => w is SkeletonRow && w.kind == SkeletonRowKind.notification,
        ),
        findsNWidgets(5),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Edit profile loading', () {
    testWidgets('draws four fields and the button block', (tester) async {
      await _screens['Edit profile']!(tester);
      expect(find.byType(SkeletonField), findsNWidgets(4));
      expect(find.byType(SkeletonButton), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Your Body and Try On loading', () {
    testWidgets('the 3D stage waits on a body-shaped skeleton', (tester) async {
      await tester.pumpWidget(
        _host(
          BodyViewer3D(
            modelSource: 'https://example.test/body.glb',
            surfaceBuilder: (context, spec) => const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(BodyFigureSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Story creator look picker', () {
    testWidgets('opens at once on loading rows, no spinner', (tester) async {
      await _pumpApp(tester, const StoryCreatorScreen(), posts: _PendingFeed());
      await tester.tap(find.bySemanticsLabel('Take photo'));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is CreatorTool && w.spec.icon == AppIcons.tryOn,
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SkeletonMenuRows), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Picture slots', () {
    testWidgets('SkeletonImage sweeps until the picture lands', (tester) async {
      final image = PendingImage();
      await tester.pumpWidget(_host(SkeletonImage(image: image)));
      await tester.pump();
      expect(find.byType(SkeletonFill), findsOneWidget);
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await image.complete(tester);
      await tester.pump();
      await tester.pump();
      expect(find.byType(SkeletonFill), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('AppPhotoSlot and AppPhoto sweep while their picture loads', (
      tester,
    ) async {
      final slot = PendingImage();
      final photo = PendingImage();
      await tester.pumpWidget(
        _host(
          Column(
            children: <Widget>[
              SizedBox(width: 80, height: 80, child: AppPhotoSlot(image: slot)),
              AppPhoto(image: photo, width: 80, height: 80),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SkeletonFill), findsNWidgets(2));
      await slot.complete(tester);
      await photo.complete(tester);
      await tester.pump();
      await tester.pump();
      expect(find.byType(SkeletonFill), findsNothing);
    });

    testWidgets('a picture slot stands still under reduced motion', (
      tester,
    ) async {
      disableTestAnimations(tester);
      await tester.pumpWidget(_host(SkeletonImage(image: PendingImage())));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SkeletonFill), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });
}

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SizedBox(width: 393, height: 600, child: child)),
);
