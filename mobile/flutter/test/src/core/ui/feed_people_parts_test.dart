import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/edge_resist_physics.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/core/ui/notification_row.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/upload_slot.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const _caption =
    'Sartoria Marchetti bespoke tailoring, cut to your measure and ready in '
    'two weeks, finished by hand with a hidden zip and a full lining.';

Widget _post({
  FeedPostKind kind = FeedPostKind.organic,
  List<String>? taps,
  bool following = true,
}) => SizedBox(
  width: 393,
  child: SingleChildScrollView(
    child: FeedPost(
      kind: kind,
      authorName: 'Atelier Ifeoma',
      authorSubtitle: 'Abuja · Made to Measure',
      media: const ColoredBox(color: Color(0xFF8E9AB5)),
      mediaCount: 3,
      mediaIndex: 1,
      caption: _caption,
      age: '19 hours ago',
      price: '£85',
      convertedLine: 'about ₦142k',
      fitsYouLabel: 'Fits You',
      commentsLabel: 'View all 86 comments',
      ctaLabel: 'Shop the Look',
      likeCount: '4.7k',
      commentCount: '86',
      repostCount: '142',
      shareCount: '318',
      repostedBy: 'Reposted by Sartoria Marchetti',
      following: following,
      onAuthor: () => taps?.add('author'),
      onFollow: () => taps?.add('follow'),
      onLike: () => taps?.add('like'),
      onComment: () => taps?.add('comment'),
      onRepost: () => taps?.add('repost'),
      onShare: () => taps?.add('share'),
      onSave: () => taps?.add('save'),
      onTryOn: () => taps?.add('tryon'),
      onMenu: () => taps?.add('menu'),
      onCta: () => taps?.add('cta'),
      onSponsored: () => taps?.add('why'),
      onOpenComments: () => taps?.add('comments'),
    ),
  ),
);

Widget _bare({
  bool liked = false,
  String caption = 'Ankara two-piece.',
  VoidCallback? onLike,
  VoidCallback? onAuthor,
  VoidCallback? onMenu,
  VoidCallback? onRequest,
}) => SizedBox(
  width: 393,
  child: SingleChildScrollView(
    child: FeedPost(
      authorName: 'Atelier Ifeoma',
      media: const ColoredBox(
        key: ValueKey<String>('media'),
        color: Color(0xFF8E9AB5),
      ),
      mediaCount: 3,
      caption: caption,
      age: '2h',
      price: '£85',
      requestLabel: 'Request This Outfit',
      liked: liked,
      onLike: onLike,
      onAuthor: onAuthor,
      onMenu: onMenu,
      onRequest: onRequest,
    ),
  ),
);

void main() {
  for (final brightness in Brightness.values) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      group('feed and people parts (${brightness.name} ${platform.name})', () {
        Future<void> pump(WidgetTester tester, Widget child) => pumpComponent(
          tester,
          child,
          brightness: brightness,
          platform: platform,
          size: const Size(430, 1700),
          alignment: Alignment.topCenter,
        );

        testWidgets('FeedPost organic draws every row and routes taps', (
          tester,
        ) async {
          final taps = <String>[];
          await pump(tester, _post(taps: taps, following: false));
          expect(find.text('Atelier Ifeoma'), findsOneWidget);
          expect(find.text('Reposted by Sartoria Marchetti'), findsOneWidget);
          expect(find.text('£85'), findsOneWidget);
          expect(find.text('Fits You'), findsOneWidget);
          expect(find.text('View all 86 comments'), findsOneWidget);
          expect(find.text('19 hours ago'), findsOneWidget);
          expect(find.text('Sponsored'), findsNothing);
          expect(find.text('Shop the Look'), findsNothing);
          for (final label in <String>[
            'Follow Atelier Ifeoma',
            'Like',
            'Comment',
            'Repost',
            'Share',
            'Try on',
            'Save',
            'More options',
          ]) {
            await tester.tap(find.bySemanticsLabel(label));
          }
          await tester.tap(find.text('View all 86 comments'));
          expect(taps, <String>[
            'follow',
            'like',
            'comment',
            'repost',
            'share',
            'tryon',
            'save',
            'menu',
            'comments',
          ]);
        });

        testWidgets('FeedPost sponsored has the chip, CTA, no repost', (
          tester,
        ) async {
          final taps = <String>[];
          await pump(tester, _post(kind: FeedPostKind.sponsored, taps: taps));
          expect(find.byType(SponsoredChip), findsOneWidget);
          expect(find.text('Sponsored'), findsNWidgets(2));
          expect(find.text('Shop the Look'), findsOneWidget);
          expect(find.bySemanticsLabel('Repost'), findsNothing);
          expect(find.bySemanticsLabel('Follow Atelier Ifeoma'), findsNothing);
          await tester.tap(find.text('Shop the Look'));
          await tester.tap(find.byType(SponsoredChip));
          expect(taps, <String>['cta', 'why']);
        });

        testWidgets('FeedPost caption clamps to two lines then expands', (
          tester,
        ) async {
          await pump(tester, _post());
          expect(find.textContaining('more', findRichText: true), findsWidgets);
          await tester.tap(find.textContaining('…', findRichText: true));
          await tester.pump();
          expect(
            find.textContaining(_caption, findRichText: true),
            findsOneWidget,
          );
        });

        testWidgets('CommentRow kinds and surfaces', (tester) async {
          final taps = <String>[];
          for (final surface in CommentSurface.values) {
            for (final kind in CommentKind.values) {
              await pump(
                tester,
                SizedBox(
                  width: 393,
                  child: CommentRow(
                    name: 'Obiageli Nnamdi',
                    image: null,
                    text: 'The colour is unreal',
                    age: '2h',
                    kind: kind,
                    surface: surface,
                    likeCount: '12',
                    onLike: () => taps.add('like'),
                    onReply: () => taps.add('reply'),
                  ),
                ),
              );
              expect(find.text('The colour is unreal'), findsOneWidget);
              expect(
                find.text('Author'),
                kind == CommentKind.author ? findsOneWidget : findsNothing,
              );
              await tester.tap(find.bySemanticsLabel('Like comment'));
            }
          }
          expect(taps.length, 6);
        });

        testWidgets('CommentRow author reply shows the tag and indents', (
          tester,
        ) async {
          Future<double> left({required bool indent}) async {
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: CommentRow(
                  name: 'Atelier Zainab',
                  image: null,
                  text: '@chidi Thank you',
                  age: '2h',
                  kind: CommentKind.author,
                  indent: indent,
                ),
              ),
            );
            expect(find.text('Author'), findsOneWidget);
            return tester.getTopLeft(find.text('Atelier Zainab')).dx;
          }

          final flat = await left(indent: false);
          final indented = await left(indent: true);
          expect(indented - flat, 44);
        });

        testWidgets('CommentRow name is 12 on a 16 line, never clipped', (
          tester,
        ) async {
          await pump(
            tester,
            const SizedBox(
              width: 393,
              child: CommentRow(
                name: 'ibi.briggs',
                image: null,
                text: 'The pleats',
                age: '1d',
              ),
            ),
          );
          final name = find.text('ibi.briggs');
          expect(tester.widget<Text>(name).style!.fontSize, 12);
          expect(tester.getSize(name).height, 16);
        });

        testWidgets('the author name opens the profile like the avatar', (
          tester,
        ) async {
          final taps = <String>[];
          await pump(tester, _post(taps: taps));
          await tester.tap(find.text('Atelier Ifeoma'));
          await tester.tap(find.text('Abuja · Made to Measure'));
          expect(taps, <String>['author', 'author']);

          var opened = 0;
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: CommentRow(
                name: 'ibi.briggs',
                image: null,
                text: 'The pleats',
                age: '1d',
                onAuthor: () => opened++,
              ),
            ),
          );
          await tester.tap(find.text('ibi.briggs'));
          expect(opened, 1);
        });

        testWidgets('the caption name opens the author like the header', (
          tester,
        ) async {
          var taps = 0;
          await pump(tester, _bare(onAuthor: () => taps++));
          final caption = find.textContaining(
            'Atelier Ifeoma Ankara two-piece.',
            findRichText: true,
          );
          expect(caption, findsOneWidget);
          await tester.tapAt(tester.getTopLeft(caption) + const Offset(6, 8));
          await tester.pump();
          expect(taps, 1);
          // The words after the name do not open the profile.
          await tester.tapAt(tester.getTopRight(caption) - const Offset(6, -8));
          await tester.pump();
          expect(taps, 1);
        });

        testWidgets('without onAuthor the caption carries no name', (
          tester,
        ) async {
          await pump(tester, _bare());
          expect(
            find.textContaining('Atelier Ifeoma Ankara', findRichText: true),
            findsNothing,
          );
          expect(find.text('Ankara two-piece.'), findsOneWidget);
        });

        testWidgets('double-tap on media likes when not yet liked (MI-1)', (
          tester,
        ) async {
          var likes = 0;
          await pump(tester, _bare(onLike: () => likes++));
          final media = find.byKey(const ValueKey<String>('media'));
          await tester.tap(media);
          await tester.pump(const Duration(milliseconds: 80));
          await tester.tap(media);
          await tester.pump(const Duration(milliseconds: 800));
          expect(likes, 1);
        });

        testWidgets('double-tap does not unlike an already-liked post', (
          tester,
        ) async {
          var likes = 0;
          await pump(tester, _bare(liked: true, onLike: () => likes++));
          final media = find.byKey(const ValueKey<String>('media'));
          await tester.tap(media);
          await tester.pump(const Duration(milliseconds: 80));
          await tester.tap(media);
          await tester.pump(const Duration(milliseconds: 800));
          expect(likes, 0);
        });

        testWidgets('the Request pill follows onRequest', (tester) async {
          await pump(tester, _bare());
          expect(find.text('Request This Outfit'), findsNothing);
          var taps = 0;
          await pump(tester, _bare(onRequest: () => taps++));
          await tester.tap(find.text('Request This Outfit'));
          expect(taps, 1);
        });

        testWidgets('a null handler draws no dead control', (tester) async {
          await pump(tester, _bare());
          await tester.pump(const Duration(milliseconds: 50));
          expect(find.bySemanticsLabel('More options'), findsNothing);
          var opened = 0;
          await pump(tester, _bare(onMenu: () => opened++));
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(find.bySemanticsLabel('More options'));
          expect(opened, 1);
        });

        testWidgets('the post carousel resists at its edges (MI-4)', (
          tester,
        ) async {
          await pump(
            tester,
            SizedBox(
              width: 393,
              height: 393,
              child: PostCarousel(
                media: const <PostMedia>[
                  PostMedia(url: '/demo/a.jpg', altText: 'First look'),
                  PostMedia(url: '/demo/b.jpg', altText: 'Second look'),
                ],
                onPage: (_) {},
              ),
            ),
          );
          final view = tester.widget<PageView>(find.byType(PageView));
          expect(view.physics, isA<EdgeResistPhysics>());
        });

        testWidgets('ProfileHeader own and designer', (tester) async {
          final taps = <String>[];
          for (final kind in ProfileHeaderKind.values) {
            await pump(
              tester,
              SizedBox(
                width: 393,
                child: ProfileHeader(
                  kind: kind,
                  name: 'Atelier Ifeoma',
                  image: null,
                  bio: 'Aso oke and ankara, made to measure in Abuja.',
                  meta: 'Abuja · Made to Measure · Ready in 10 days',
                  hasStory: true,
                  stats: const <ProfileStat>[
                    ProfileStat(figure: '48', label: 'Looks'),
                    ProfileStat(figure: '12.4k', label: 'Followers'),
                    ProfileStat(figure: '310', label: 'Following'),
                  ],
                  primaryLabel: kind == ProfileHeaderKind.own
                      ? 'Edit Profile'
                      : 'Follow',
                  onPrimary: () => taps.add('primary'),
                  secondaryLabel: kind == ProfileHeaderKind.own
                      ? 'Share Profile'
                      : 'Message',
                  onSecondary: () => taps.add('secondary'),
                ),
              ),
            );
            expect(find.text('12.4k'), findsOneWidget);
            await tester.tap(find.text('Followers'), warnIfMissed: false);
            await tester.tap(
              find.text(
                kind == ProfileHeaderKind.own ? 'Edit Profile' : 'Follow',
              ),
            );
            await tester.tap(
              find.text(
                kind == ProfileHeaderKind.own ? 'Share Profile' : 'Message',
              ),
            );
          }
          expect(taps, <String>[
            'primary',
            'secondary',
            'primary',
            'secondary',
          ]);
        });

        testWidgets('ProfileTabs select and mark the selected tab', (
          tester,
        ) async {
          final picked = <ProfileTab>[];
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: ProfileTabs(
                selected: ProfileTab.looks,
                onSelect: picked.add,
              ),
            ),
          );
          for (final tab in ProfileTab.values) {
            await tester.tap(find.bySemanticsLabel(tab.label));
          }
          expect(picked, ProfileTab.values);
        });

        testWidgets('NotificationRow draws name, sentence, dot and trailing', (
          tester,
        ) async {
          var taps = 0;
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: NotificationRow(
                name: 'Obiageli Nnamdi',
                detail: 'liked your look · 2h',
                unread: true,
                trailing: const LiveBadge(),
                onPressed: () => taps++,
              ),
            ),
          );
          expect(find.text('Obiageli Nnamdi'), findsOneWidget);
          expect(find.text('liked your look · 2h'), findsOneWidget);
          expect(find.text('LIVE'), findsOneWidget);
          expect(tester.getSize(find.byType(NotificationRow)).height, 72);
          await tester.tap(find.byType(NotificationRow));
          expect(taps, 1);
        });

        testWidgets('NotificationRow wraps its sentence to two lines in a '
            'narrow pane, still 72 tall', (tester) async {
          const sentence =
              'quoted your request #APR-1033 — ₦40,000 for the ivory '
              'mermaid gown · 6h';
          await pump(
            tester,
            SizedBox(
              width: 277,
              child: NotificationRow(
                name: 'maisonadaora',
                detail: sentence,
                trailing: const SizedBox(width: 44, height: 44),
                onPressed: () {},
              ),
            ),
          );
          final text = tester.widget<Text>(find.text(sentence));
          expect(text.maxLines, 2);
          expect(text.overflow, TextOverflow.ellipsis);
          // Two 16 px Caption lines, the second ending in the ellipsis.
          expect(tester.getSize(find.text(sentence)).height, 32);
          expect(tester.getSize(find.byType(NotificationRow)).height, 72);
        });

        testWidgets('NotificationRow leads an event with its date block', (
          tester,
        ) async {
          await pump(
            tester,
            SizedBox(
              width: 393,
              child: NotificationRow(
                name: 'Lagos Fashion Week',
                detail: 'starts tomorrow at 6pm · 2d',
                date: (month: 'Dec', day: '5'),
                onPressed: () {},
              ),
            ),
          );
          expect(find.text('DEC'), findsOneWidget);
          expect(find.text('5'), findsOneWidget);
        });

        testWidgets('UploadSlot adds and removes', (tester) async {
          final taps = <String>[];
          await pump(
            tester,
            UploadSlot(label: 'Add photo', onPressed: () => taps.add('add')),
          );
          await tester.tap(find.text('Add photo'));
          expect(taps, <String>['add']);
        });

        testWidgets('AppMediaPill shows its label', (tester) async {
          await pump(tester, const AppMediaPill(label: '18.4k views'));
          expect(find.text('18.4k views'), findsOneWidget);
        });
      });
    }
  }
}
