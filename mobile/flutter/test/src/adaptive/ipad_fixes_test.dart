import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/choice_card.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

const Size _portrait = Size(744, 1133);
const Size _landscape = Size(1133, 744);

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path, {
  SafetyRepositoryFake? safety,
}) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    safetyRepository: safety,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('own profile on iPad portrait: avatar beside the stats, buttons '
      'keep their width, the review banner stays', (tester) async {
    final safety = SafetyRepositoryFake()
      ..reviewItems['p1'] = ReviewItem(
        id: 'p1',
        title: 'Strapless Ankara dress',
        postedAt: DateTime.utc(2026, 7, 22, 12),
      );
    await _open(tester, _portrait, '/profile', safety: safety);
    expect(find.text('Your post is under review'), findsOneWidget);
    final looks = tester.getRect(find.text('Looks'));
    final followers = tester.getRect(find.text('Followers'));
    expect(followers.left - looks.right, lessThan(80));
    final edit = tester.getRect(find.text('Edit Profile'));
    final share = tester.getRect(find.text('Share Profile'));
    expect(share.left, greaterThan(edit.right));
    expect(share.right, lessThan(_portrait.width * 0.8));
  });

  testWidgets('own profile on iPad portrait: the tabs and grid stay clear of '
      'the side rail', (tester) async {
    await _open(tester, _portrait, '/profile');
    final scroll = tester.getRect(find.byType(AppRefreshScrollView).first);
    expect(
      scroll.left,
      greaterThanOrEqualTo(
        AdaptiveMetrics.railWidth + AdaptiveMetrics.railGap + 20,
      ),
    );
  });

  testWidgets('own profile on an expanded window: the banner heads the left '
      'pane', (tester) async {
    final safety = SafetyRepositoryFake()
      ..reviewItems['p1'] = ReviewItem(
        id: 'p1',
        title: 'Strapless Ankara dress',
        postedAt: DateTime.utc(2026, 7, 22, 12),
      );
    await _open(tester, _landscape, '/profile', safety: safety);
    final banner = tester.getRect(find.text('Your post is under review'));
    final header = tester.getRect(find.text('Edit Profile'));
    expect(banner.top, lessThan(header.top));
    expect(banner.left, lessThan(_landscape.width / 2));
  });

  testWidgets('Messages on iPad portrait is one centred column, no panes', (
    tester,
  ) async {
    await _open(tester, _portrait, '/messages');
    expect(find.text('Your messages'), findsNothing);
    final title = tester.getRect(find.text('Messages').first);
    expect(title.center.dx, greaterThan(_portrait.width * 0.3));
  });

  testWidgets('Messages on an expanded window asks to pick a conversation', (
    tester,
  ) async {
    await _open(tester, _landscape, '/messages');
    expect(find.text('Your messages'), findsOneWidget);
    expect(
      find.text('Pick a conversation or start a new one.'),
      findsOneWidget,
    );
  });

  testWidgets('the rail + opens the phone Create list beside it (N224)', (
    tester,
  ) async {
    await _open(tester, _landscape, '/home');
    final plus = find.descendant(
      of: find.byType(AppSideRail),
      matching: find.byIcon(AppIcons.plus),
    );
    final button = tester.getRect(plus);
    await tester.tap(plus);
    await tester.pumpAndSettle();
    // The same rows as the phone sheet: one list, showCreateChooser.
    for (final row in <String>['Take Measurements', 'Post an Outfit']) {
      expect(find.text(row), findsOneWidget);
    }
    expect(find.text('Go Live'), findsOneWidget);
    // Anchored: opens at the plus's trailing side, its top level with it.
    // The first card sits just past the plus's rail item (the item's own
    // inset, the 8 gap and the list's 20 inset), never out in the window.
    final first = tester.getRect(
      find.ancestor(
        of: find.text('Take Measurements'),
        matching: find.byType(ChoiceCard),
      ),
    );
    expect(first.left, greaterThan(button.right));
    expect(first.left - button.right, lessThan(100));
    expect(first.left, lessThan(_landscape.width / 3));
    // Level with the plus, moved up only as far as the list needs to fit
    // the window: the list spans the plus's height.
    final last = tester.getRect(find.byType(ChoiceCard).last);
    expect(first.top, lessThanOrEqualTo(button.center.dy));
    expect(last.bottom, greaterThanOrEqualTo(button.center.dy));
    expect(last.bottom, lessThanOrEqualTo(_landscape.height));
  });

  test('the Messages folder resets when the list closes', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sub = container.listen(messagesFolderProvider, (_, _) {});
    container
        .read(messagesFolderProvider.notifier)
        .select(MessagesFolder.requests);
    expect(container.read(messagesFolderProvider), MessagesFolder.requests);
    sub.close();
    await container.pump();
    expect(container.read(messagesFolderProvider), MessagesFolder.primary);
  });
}
