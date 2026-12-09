import 'package:apparule/src/core/ui/comment_row.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/core/ui/notification_row.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/upload_slot.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/platform_golden.dart';

const _caption =
    'Sartoria Marchetti bespoke tailoring, cut to your measure and ready in '
    'two weeks, finished by hand with a hidden zip and a full lining.';

Widget _post(FeedPostKind kind, {bool following = true}) => FeedPost(
  kind: kind,
  authorName: 'Atelier Ifeoma',
  authorSubtitle: 'Abuja · Made to Measure',
  media: const ColoredBox(color: Color(0xFF8E9AB5)),
  mediaCount: 3,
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
  repostedBy: kind == FeedPostKind.organic
      ? 'Reposted by Sartoria Marchetti'
      : null,
  following: following,
  onFollow: () {},
  onLike: () {},
  onComment: () {},
  onRepost: () {},
  onShare: () {},
  onSave: kind == FeedPostKind.sponsored ? () {} : null,
  onTryOn: kind == FeedPostKind.organic ? () {} : null,
  onMenu: () {},
  onCta: () {},
  onSponsored: () {},
  onOpenComments: () {},
);

/// Feed Post (290:2491), Comment Row (500:3280), Profile Header (528:4038),
/// Profile Tabs (527:5149), Notification Row (527:4787), Upload Slot,
/// Media Pill. Light and Dark, iOS and Android.
void main() {
  platformGoldenTest(
    'Feed Post organic and sponsored',
    fileName: 'feed_post',
    scenarios: <String, Widget Function()>{
      'organic': () =>
          SizedBox(height: 860, child: _post(FeedPostKind.organic)),
      'organic follow': () => SizedBox(
        height: 860,
        child: _post(FeedPostKind.organic, following: false),
      ),
      'sponsored': () =>
          SizedBox(height: 880, child: _post(FeedPostKind.sponsored)),
    },
  );

  platformGoldenTest(
    'Comment Row kinds',
    fileName: 'comment_row',
    scenarios: <String, Widget Function()>{
      for (final surface in CommentSurface.values)
        for (final kind in CommentKind.values)
          '${surface.name} ${kind.name}': () => surface == CommentSurface.reels
              ? GoldenMediaBackdrop(
                  width: 393,
                  child: CommentRow(
                    name: 'Obiageli Nnamdi',
                    image: null,
                    text: 'The colour is unreal',
                    age: '2h',
                    kind: kind,
                    surface: surface,
                    likeCount: '12',
                  ),
                )
              : CommentRow(
                  name: 'Obiageli Nnamdi',
                  image: null,
                  text: 'The colour is unreal',
                  age: '2h',
                  kind: kind,
                  surface: surface,
                  likeCount: '12',
                ),
    },
  );

  platformGoldenTest(
    'Profile Header, Tabs and Notification Row',
    fileName: 'profile_parts',
    pumpBeforeTest: precacheThenFrame,
    scenarios: <String, Widget Function()>{
      for (final kind in ProfileHeaderKind.values)
        kind.name: () => ProfileHeader(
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
          onPrimary: () {},
          secondaryLabel: kind == ProfileHeaderKind.own
              ? 'Share Profile'
              : 'Message',
          onSecondary: () {},
        ),
      for (final tab in ProfileTab.values)
        'tabs ${tab.name}': () => ProfileTabs(selected: tab, onSelect: (_) {}),
      'notifications': () => Column(
        children: <Widget>[
          NotificationRow(
            name: 'Chidi Okafor',
            detail: 'liked your look · 2h',
            unread: true,
            thumb: goldenPhoto,
            onPressed: () {},
          ),
          NotificationRow(
            name: 'Tunde Bello',
            detail: 'started following you · 5h',
            unread: true,
            trailing: const FollowChip(label: 'Follow Back', onPressed: null),
            onPressed: () {},
          ),
          NotificationRow(
            name: 'Lagos Fashion Week',
            detail: 'starts tomorrow at 6pm · 2d',
            date: (month: 'Dec', day: '5'),
            onPressed: () {},
          ),
          NotificationRow(
            name: 'Atelier Fans',
            detail: 'is live now · 3d',
            trailing: const LiveBadge(),
            onPressed: () {},
          ),
        ],
      ),
      'upload slot': () => Row(
        children: <Widget>[
          UploadSlot(label: 'Add photo', onPressed: () {}),
          const SizedBox(width: 12),
          UploadSlot(
            label: 'Add photo',
            image: goldenPhoto,
            onPressed: () {},
            onRemove: () {},
          ),
        ],
      ),
      'media pill': () => const GoldenMediaBackdrop(
        child: Wrap(
          spacing: 8,
          children: <Widget>[
            AppMediaPill(label: '18.4k views'),
            AppMediaPill(label: 'Original audio', icon: Icons.music_note),
          ],
        ),
      ),
    },
  );
}
