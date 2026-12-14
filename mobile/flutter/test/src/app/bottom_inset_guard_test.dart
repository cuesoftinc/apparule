import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';

/// Android draws the app edge to edge: the gesture bar sits over the
/// bottom of every screen. Nothing a person taps, and no page indicator,
/// may sit under it. Lists may scroll behind it; what is anchored to the
/// bottom of a screen (page dots, a flow's Next, the camera controls) may
/// not. A Pixel's gesture bar takes the bottom 48 here, the largest inset
/// Android hands an app (three-button navigation).
const double _gestureBar = 48;
const Size _screen = Size(412, 915);

/// The tappable semantics nodes outside any scroller, in screen coordinates.
List<({String label, Rect rect})> _anchoredTappables(WidgetTester tester) {
  final found = <({String label, Rect rect})>[];
  void visit(
    SemanticsNode node,
    Matrix4 toScreen, {
    required bool inScroller,
  }) {
    final transform = node.transform == null
        ? toScreen
        : (toScreen.clone()..multiply(node.transform!));
    final data = node.getSemanticsData();
    final scroller =
        inScroller ||
        data.flagsCollection.hasImplicitScrolling ||
        data.hasAction(SemanticsAction.scrollUp) ||
        data.hasAction(SemanticsAction.scrollDown) ||
        data.hasAction(SemanticsAction.scrollLeft) ||
        data.hasAction(SemanticsAction.scrollRight);
    if (!scroller &&
        !data.flagsCollection.isHidden &&
        (data.hasAction(SemanticsAction.tap) ||
            data.hasAction(SemanticsAction.longPress))) {
      final rect = MatrixUtils.transformRect(transform, node.rect);
      if (rect.top < _screen.height && !rect.isEmpty) {
        found.add((label: data.label, rect: rect));
      }
    }
    node.visitChildren((child) {
      visit(child, transform, inScroller: scroller);
      return true;
    });
  }

  final root = tester
      .binding
      .renderViews
      .first
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  visit(root, Matrix4.identity(), inScroller: false);
  return found;
}

void main() {
  final routes = <String, String>{
    'Measure guide': const CaptureGuideRoute().location,
    'Story camera': const StoryCreatorRoute().location,
    'Reel camera': const ReelRecordRoute().location,
    'measurement camera': const CaptureRoute().location,
    'request stepper': const RequestRoute(
      postId: 'post-iyabo-agbada-royal',
    ).location,
    'designer onboarding': const DesignerOnboardingRoute().location,
    'new ad campaign': const AdsCreateRoute().location,
  };

  for (final entry in routes.entries) {
    testWidgets('${entry.key}: nothing tappable and no page dots under the '
        'gesture bar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final semantics = tester.ensureSemantics();
      try {
        tester.view.physicalSize = _screen;
        tester.view.devicePixelRatio = 1;
        const insets = FakeViewPadding(top: 24, bottom: _gestureBar);
        tester.view.padding = insets;
        tester.view.viewPadding = insets;
        addTearDown(tester.view.reset);
        await pumpBootedApp(
          tester,
          reducedMotion: true,
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
        );
        routerOf(tester).go(entry.value);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));

        final limit = _screen.height - _gestureBar;
        final under = <String>[
          for (final t in _anchoredTappables(tester))
            if (t.rect.bottom > limit + 0.5) '"${t.label}" ${t.rect}',
          for (final dots in find.byType(AppPageDots).evaluate())
            if (tester.getRect(find.byWidget(dots.widget)).bottom > limit + 0.5)
              'page dots ${tester.getRect(find.byWidget(dots.widget))}',
        ];
        expect(under, isEmpty, reason: 'under the gesture bar');
      } finally {
        semantics.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
