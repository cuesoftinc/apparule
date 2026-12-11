import 'dart:typed_data';

import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/confetti_burst.dart';
import 'package:apparule/src/core/ui/edge_resist_physics.dart';
import 'package:apparule/src/core/ui/flip_unit_toggle.dart';
import 'package:apparule/src/core/ui/gradient_refresh_spinner.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/morph_swap.dart';
import 'package:apparule/src/core/ui/post_card.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/step_slide.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'boot_app.dart';
import 'pump_app.dart';
import 'reduced_motion.dart';

/// Boots into the C8 detail under reduced motion — the MI-14 current-dot
/// pulse repeats, so a full-motion pumpAndSettle would never terminate
/// (the primitive's §5 fallback renders the same anatomy statically).
Future<void> _bootToOrderDetail(WidgetTester tester, String orderId) async {
  disableTestAnimations(tester);
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
  );
  routerOf(tester).go(OrderDetailRoute(id: orderId).location);
  await tester.pumpAndSettle();
}

/// Deterministic 1×1 gray PNG — the component pumps' media stand-in.
final ImageProvider<Object> pixelImage = MemoryImage(
  Uint8List.fromList(const <int>[
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xde, 0x00, 0x00, 0x00,
    0x0c, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0xe8, 0xe8, 0xe8, 0x00,
    0x00, 0x03, 0x34, 0x01, 0x99, 0xc1, 0xac, 0xc0, 0xb1, 0x00, 0x00, 0x00,
    0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
  ]),
);

/// One screen×MI row of the conformance registry (the interaction
/// audit's CLASS 6 lock): pages.md marks the MI active on the screen,
/// so the screen must INSTANTIATE the named core/ui primitive — an MI
/// can no longer ship as "active" while absent.
///
/// [pump] drives the screen to the state where the primitive renders;
/// while a lane still owns the wiring the row carries [pendingOwner]
/// instead and registers as a skipped test — the visible ledger. A lane
/// wires the MI, moves the row to `pump`, and the harness enforces it
/// forever after.
class MiRegistryEntry {
  const MiRegistryEntry({
    required this.screen,
    required this.mi,
    required this.primitive,
    this.pump,
    this.pendingOwner,
    this.finder,
  }) : assert(
         (pump == null) != (pendingOwner == null),
         'a row is either wired (pump) or pending (pendingOwner)',
       );

  /// The pages.md surface ("C2 Home feed").
  final String screen;

  /// The design.md §4 row ("MI-5 pull-to-refresh").
  final String mi;

  /// The named core/ui primitive type the screen must instantiate.
  final Type primitive;

  /// Drives the screen to where the primitive is on stage.
  final Future<void> Function(WidgetTester tester)? pump;

  /// The fix-wave lane that owns the wiring while pending.
  final String? pendingOwner;

  /// Overrides the default `find.byType(primitive)` for primitives that
  /// aren't widgets (EdgeResistPhysics is a ScrollPhysics — the harness
  /// asserts it by type on the host scrollable instead).
  final Finder Function()? finder;
}

/// The screen→active-MI table, derived from pages.md Part C and the
/// design.md §4 catalog. Wave 0 wires the shell badge and the C5
/// success burst; each lane flips its rows from pending to pumped as it
/// lands them.
final List<MiRegistryEntry> miRegistry = <MiRegistryEntry>[
  MiRegistryEntry(
    screen: 'Home header',
    mi: 'MI-16 unread dot on the messages icon',
    primitive: AppIconButton,
    pump: (tester) async {
      await tester.pumpApp(
        AppIconButton(
          icon: AppIcons.messages,
          unreadDot: true,
          semanticLabel: 'Messages',
          onPressed: () {},
        ),
      );
    },
  ),
  MiRegistryEntry(
    screen: 'C5 request stepper — success',
    mi: 'MI-10 confetti burst',
    primitive: ConfettiBurst,
    pump: (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
      );
      routerOf(
        tester,
      ).go(const RequestRoute(postId: 'post-adaora-ivory-mermaid').location);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(StatusPill),
          matching: find.text('Fresh'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit Request'));
      await tester.pumpAndSettle();
    },
  ),
  // -- pending rows: the lanes' wiring ledger -------------------------------
  MiRegistryEntry(
    screen: 'C2 home feed',
    mi: 'MI-5 pull-to-refresh',
    primitive: GradientRefreshSpinner,
    pump: (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
      );
    },
  ),
  MiRegistryEntry(
    screen: 'C3 explore',
    mi: 'MI-5 pull-to-refresh',
    primitive: GradientRefreshSpinner,
    pump: (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
      );
      routerOf(tester).go(const ExploreRoute().location);
      await tester.pumpAndSettle();
    },
  ),
  MiRegistryEntry(
    screen: 'C2/C4 post card carousel',
    mi: 'MI-4 edge-resist',
    primitive: EdgeResistPhysics,
    pump: (tester) async {
      await tester.pumpApp(
        SingleChildScrollView(
          child: SizedBox(
            width: 390,
            child: PostCard(
              username: 'aisha.garba.atelier',
              media: List<ImageProvider<Object>>.filled(2, pixelImage),
              liked: false,
              saved: false,
              likeCount: 12,
              caption: 'Ankara two-piece.',
              onToggleLike: () {},
              onToggleSave: () {},
            ),
          ),
        ),
      );
    },
    // The physics is not a widget — assert it by type on the carousel.
    finder: () => find.byWidgetPredicate(
      (widget) => widget is PageView && widget.physics is EdgeResistPhysics,
      description: 'PageView with EdgeResistPhysics',
    ),
  ),
  MiRegistryEntry(
    screen: 'C9/C12 user rows',
    mi: 'MI-7 150ms follow morph',
    primitive: MorphSwap,
    pump: (tester) async {
      await tester.pumpApp(
        UserRow(
          username: 'maisonadaora',
          meta: 'Adaora Okafor · designer',
          trailing: UserRowTrailing.follow,
          onFollow: () {},
        ),
      );
    },
  ),
  MiRegistryEntry(
    screen: 'C8 order thread',
    mi: 'MI-17 responding pulse',
    primitive: TypingBubble,
    pump: (tester) async {
      await _bootToOrderDetail(tester, 'req-apr-1031');
      await tester.enterText(find.byType(TextField), 'Do you ship to Ibadan?');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send message'));
      // Optimistic frame → server echo → the MI-17 hold-back begins:
      // the TypingBubble is on stage while the scripted reply hides.
      await tester.pump();
      await tester.pump();
      await tester.pump();
    },
  ),
  MiRegistryEntry(
    screen: 'C8 order timeline',
    mi: 'MI-14 connector draw + pulse',
    primitive: TimelineConnector,
    pump: (tester) => _bootToOrderDetail(tester, 'req-apr-1042'),
  ),
  MiRegistryEntry(
    screen: 'C5 request stepper — steps',
    mi: 'MI-10 24px step slide',
    primitive: StepSlide,
    pump: (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
      );
      routerOf(
        tester,
      ).go(const RequestRoute(postId: 'post-adaora-ivory-mermaid').location);
      await tester.pumpAndSettle();
    },
  ),
  MiRegistryEntry(
    screen: 'C6 manual measure row',
    mi: 'MI-13 unit flip',
    primitive: FlipUnitToggle,
    pump: (tester) async {
      await tester.pumpApp(
        Center(
          child: SizedBox(
            width: 358,
            child: ManualMeasureRow(
              name: 'shoulder',
              valueCm: 43,
              unit: MeasureUnit.cm,
              onChanged: (_) {},
              onUnitChanged: (_) {},
            ),
          ),
        ),
      );
    },
  ),
];
