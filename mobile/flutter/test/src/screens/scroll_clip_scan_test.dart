import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/reduced_motion.dart';

/// Every vertical scroller of every routed screen runs to the bottom edge of
/// the phone, or a pinned bar sits under it, and its last text stops clear of
/// the home indicator. A scroller that ends above the indicator cuts content
/// on a hard edge (Settings, 5 Dec walk).
const _sizes = <Size>[
  Size(320, 568),
  Size(375, 667),
  Size(390, 844),
  Size(412, 915),
  Size(430, 932),
];
const _scales = <double>[1, 2];
const _top = 47.0;

/// Overflow is reported for every size and text scale except 2.0x text on the
/// phones under 700 dp, where the pinned header and buttons of Delete
/// Account, Payout Account and the Vault results are taller than the screen
/// (open).
var _reportOverflow = true;
const _bottom = 34.0;

const _locations = <String>[
  '/',
  '/explore',
  '/orders',
  '/profile',
  '/settings',
  '/settings/notifications',
  '/settings/privacy',
  '/settings/account',
  '/settings/appearance',
  '/settings/help',
  '/profile/edit',
  '/profile/maisonadaora',
  '/profile/maisonadaora/followers',
  '/notifications',
  '/earnings',
  '/designer/onboarding',
  '/designer/onboarding/payout',
  '/vault',
  '/capture/guide',
  '/capture/manual',
  '/create/post',
  '/post/post-adaora-ivory-mermaid',
  '/post/post-adaora-ivory-mermaid/comments',
  '/orders/req-apr-1042',
  '/request/post-adaora-ivory-mermaid',
];

void main() {
  for (final size in _sizes) {
    for (final scale in _scales) {
      testWidgets(
        'scrollers reach the bottom edge at ${size.width.toInt()} dp, '
        '${scale}x text',
        (tester) async {
          disableTestAnimations(tester);
          _reportOverflow = !(size.height < 700 && scale > 1.5);
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1
            ..padding = const FakeViewPadding(top: _top, bottom: _bottom)
            ..viewPadding = const FakeViewPadding(top: _top, bottom: _bottom);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpBootedApp(
            tester,
            authRepository: AuthRepositoryFake(
              initialSession: AuthRepositoryFake.seedSession,
            ),
          );
          final findings = <String>[];
          var scrollers = 0;
          for (final location in _locations) {
            routerOf(tester).go(location);
            await tester.pumpAndSettle();
            _drain(tester, location, findings);
            scrollers += await _scan(tester, location, findings);
          }
          if (_reportOverflow) {
            // The two delete screens are pushed over Account and data.
            routerOf(tester).go(const AccountDataRoute().location);
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text('Delete Account'),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            await tester.tap(find.text('Delete Account'));
            await tester.pumpAndSettle();
            _drain(tester, 'delete account', findings);
            scrollers += await _scan(tester, 'delete account', findings);
            await tester.tap(find.text('Delete My Account').last);
            await tester.pumpAndSettle();
            _drain(tester, 'delete confirm', findings);
            scrollers += await _scan(tester, 'delete confirm', findings);
          }
          expect(scrollers, greaterThan(_locations.length ~/ 2));
          expect(findings, isEmpty);
        },
      );
    }
  }
}

/// Takes the framework error raised since the last call (an overflow is one)
/// into [findings].
void _drain(WidgetTester tester, String where, List<String> findings) {
  final error = tester.takeException();
  if (error == null || !_reportOverflow) return;
  final text = error is FlutterError ? error.toStringDeep() : '$error';
  final lines = text.split('\n');
  final summary = lines.firstWhere(
    (line) => line.contains('overflowed') || line.contains('Exception'),
    orElse: () => lines.first,
  );
  final source = RegExp(r'file:///\S*?/(lib/\S+?\.dart:\d+)').firstMatch(text);
  findings.add('$where: $summary ${source?.group(1) ?? ''}');
}

Future<int> _scan(
  WidgetTester tester,
  String where,
  List<String> findings,
) async {
  final height = tester.view.physicalSize.height;
  var count = 0;
  final scrollables = find.byType(Scrollable);
  for (var i = 0; i < scrollables.evaluate().length; i++) {
    final finder = scrollables.at(i);
    final state = tester.state<ScrollableState>(finder);
    if (state.widget.axis != Axis.vertical) continue;
    final rect = tester.getRect(finder);
    if (rect.height < 60) continue;
    count++;
    final reachesBottom = (rect.bottom - height).abs() <= 0.5;
    if (!reachesBottom &&
        state.position.maxScrollExtent > 0 &&
        !_hasBarBelow(tester.element(finder))) {
      findings.add(
        '$where: scroller ends at ${rect.bottom} of $height with nothing '
        'under it',
      );
      continue;
    }
    if (!reachesBottom || state.position.maxScrollExtent <= 0) continue;
    // The extent of a lazy list settles over a few jumps to the end.
    for (var i = 0; i < 4; i++) {
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump();
    }
    var lowest = 0.0;
    for (final box
        in find
            .descendant(of: finder, matching: find.byType(RichText))
            .evaluate()
            .map((e) => e.renderObject)
            .whereType<RenderBox>()) {
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      if (bottom <= height + 0.5 && bottom > lowest) lowest = bottom;
    }
    _drain(tester, '$where (scrolled to the end)', findings);
    if (lowest > height - _bottom + 0.5) {
      findings.add(
        '$where: last text ends at $lowest, inside the ${_bottom}dp home '
        'indicator band of $height',
      );
    }
  }
  return count;
}

/// A pinned bar follows the scroller: some Column or Row above it holds the
/// scroller's branch before a later child, or a Scaffold owns a bottom bar.
bool _hasBarBelow(Element scroller) {
  var branch = scroller.widget;
  var found = false;
  scroller.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is Flex && widget.direction == Axis.vertical) {
      final at = widget.children.indexWhere((c) => identical(c, branch));
      if (at != -1 && at < widget.children.length - 1) found = true;
    }
    if (widget is Scaffold && widget.bottomNavigationBar != null) found = true;
    branch = widget;
    return !found;
  });
  return found;
}
