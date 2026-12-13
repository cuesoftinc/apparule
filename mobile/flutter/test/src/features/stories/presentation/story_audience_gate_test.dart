import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// A story fake that keeps the audience each post asked for.
class _Recording extends StoryRepositoryFake {
  _Recording() : super(states: 'post-uploading');

  final List<StoryAudience> audiences = <StoryAudience>[];

  @override
  Future<StoryItem> post({
    required String mediaAsset,
    String? caption,
    String? lookPostId,
    StoryAudience audience = StoryAudience.followers,
    void Function(StoryPostStage stage, double? fraction)? onStage,
  }) {
    audiences.add(audience);
    return super.post(
      mediaAsset: mediaAsset,
      caption: caption,
      lookPostId: lookPostId,
      audience: audience,
      onStage: onStage,
    );
  }
}

/// The designer side as the account reads it, switched off mid-test.
class _Designer extends EarningsRepositoryFake {
  _Designer() : super(resolveDelay: Duration.zero);

  bool enabled = true;

  @override
  Future<DesignerStatus> status() async => DesignerStatus(enabled: enabled);
}

/// Takes a photo, taps the audience pill, posts, and returns the audience the
/// repository was asked for.
Future<StoryAudience> _postWith(
  WidgetTester tester, {
  required bool designer,
  required bool adult,
  required String shown,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final stories = _Recording();
  await tester.pumpApp(
    const StoryCreatorScreen(),
    storyRepository: stories,
    signedInViewer: SignedInViewer(
      id: 'acct-ada',
      username: 'ada.okafor',
      displayName: 'Ada Okafor',
      isDesigner: designer,
      isAdult: adult,
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.bySemanticsLabel('Take photo'));
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.text('Followers'), findsOneWidget);
  // The edit stage is the first to read the account: let it land.
  await tester.pump();
  await tester.pump();
  await tester.tap(find.text('Followers'));
  await tester.pump();
  expect(find.text(shown), findsOneWidget);
  await tester.tap(find.bySemanticsLabel('Post story'));
  await tester.pump(const Duration(milliseconds: 300));
  final audience = stories.audiences.single;
  await tester.pumpWidget(const SizedBox());
  return audience;
}

/// The Everyone choice opens only where the API takes it (stories.go): a
/// designer account aged 18 and over. Anyone else keeps Followers.
void main() {
  testWidgets('an adult designer can post to Everyone', (tester) async {
    expect(
      await _postWith(tester, designer: true, adult: true, shown: 'Everyone'),
      StoryAudience.everyone,
    );
  });

  testWidgets('a designer under 18, or with no age band, keeps Followers', (
    tester,
  ) async {
    expect(
      await _postWith(tester, designer: true, adult: false, shown: 'Followers'),
      StoryAudience.followers,
    );
  });

  testWidgets('an adult who is not a designer keeps Followers', (tester) async {
    expect(
      await _postWith(tester, designer: false, adult: true, shown: 'Followers'),
      StoryAudience.followers,
    );
  });

  testWidgets('Everyone chosen, then lost before posting, posts to Followers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stories = _Recording();
    final designer = _Designer();
    await tester.pumpApp(
      const StoryCreatorScreen(),
      storyRepository: stories,
      earningsRepository: designer,
      viewerPersona: ViewerPersona.shopper,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.bySemanticsLabel('Take photo'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Followers'));
    await tester.pump();
    expect(find.text('Everyone'), findsOneWidget);
    // The designer side goes off and the account is read again.
    designer.enabled = false;
    ProviderScope.containerOf(
      tester.element(find.byType(StoryCreatorScreen)),
    ).invalidate(signedInViewerProvider);
    await tester.pump();
    await tester.pump();
    expect(find.text('Followers'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Post story'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(stories.audiences.single, StoryAudience.followers);
    await tester.pumpWidget(const SizedBox());
  });
}
