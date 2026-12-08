import 'dart:async' show unawaited;

import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';

/// Apple 1.2: Report then Block ends like a direct Block wherever the Report
/// starts. In post detail on an iPad, Share opens the Share Look card, whose
/// Report reaches Block; the blocked author's post leaves with the toast, the
/// same as the ⋯ path.
void main() {
  const postId = 'post-iyabo-agbada-royal';
  late SafetyRepositoryFake safety;
  late String author;
  late String name;

  Future<void> openPost(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final post = await PostRepositoryFake().post(postId);
    author = post.designer.username;
    name = post.designer.displayName;
    safety = SafetyRepositoryFake();
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      safetyRepository: safety,
    );
    // The push future resolves only when the route pops.
    unawaited(
      routerOf(tester).push<void>(const PostDetailRoute(id: postId).location),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailScreen), findsOneWidget);
  }

  Future<void> reportThenBlock(WidgetTester tester) async {
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Submit Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block $name'));
    await tester.pumpAndSettle();
    expect(find.text('Block $name?'), findsOneWidget);
    await tester.tap(find.widgetWithText(Button, 'Block $name'));
    await tester.pumpAndSettle();
  }

  Future<void> expectEndedLikeBlock(WidgetTester tester) async {
    expect(await safety.isBlocked(author), isTrue);
    expect(find.text('You blocked @$author'), findsOneWidget);
    expect(find.byType(PostDetailScreen), findsNothing);
  }

  for (final size in <String, Size>{
    'iPad portrait': const Size(744, 1133),
    'wide iPad': const Size(1133, 744),
  }.entries) {
    testWidgets('Share → Report → Block leaves the post on ${size.key}', (
      tester,
    ) async {
      await openPost(tester, size.value);
      await tester.tap(find.bySemanticsLabel('Share').first);
      await tester.pumpAndSettle();
      expect(find.text('Share Look'), findsOneWidget);
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      await reportThenBlock(tester);
      await expectEndedLikeBlock(tester);
    });

    testWidgets('⋯ → Report → Block leaves the post on ${size.key}', (
      tester,
    ) async {
      await openPost(tester, size.value);
      await tester.tap(find.bySemanticsLabel('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report Post'));
      await tester.pumpAndSettle();
      await reportThenBlock(tester);
      await expectEndedLikeBlock(tester);
    });
  }
}
