/// One notification row in the sample world, one per kind.
class SampleNotification {
  const SampleNotification({
    required this.id,
    required this.kind,
    required this.actor,
    required this.message,
    required this.minutesAgo,
    this.unread = false,
    this.refId,
  });

  final String id;

  /// A `NotificationKind` wire name.
  final String kind;
  final String actor;
  final String message;
  final int minutesAgo;
  final bool unread;
  final String? refId;
}

/// One row per kind. The event reminder's "starts tomorrow" copy is computed
/// from the clock by the screen, never typed here.
const List<SampleNotification> sampleNotifications = <SampleNotification>[
  SampleNotification(
    id: 'sn-like',
    kind: 'like',
    actor: 'nneka.obi',
    message: 'liked your look.',
    minutesAgo: 3,
    unread: true,
    refId: 'post-zainab-strapless',
  ),
  SampleNotification(
    id: 'sn-comment',
    kind: 'comment',
    actor: 'chidi.okafor',
    message: 'commented on your look.',
    minutesAgo: 22,
    unread: true,
    refId: 'post-zainab-strapless',
  ),
  SampleNotification(
    id: 'sn-follow',
    kind: 'follow',
    actor: 'femi',
    message: 'started following you.',
    minutesAgo: 60,
  ),
  SampleNotification(
    id: 'sn-story-reply',
    kind: 'story_reply',
    actor: 'nneka.obi',
    message: 'replied to your story.',
    minutesAgo: 20,
    refId: 'conv-nneka',
  ),
  SampleNotification(
    id: 'sn-event',
    kind: 'event_reminder',
    actor: 'house.of.ade',
    message: 'Aso Oke Runway is on today.',
    minutesAgo: 100,
    refId: 'evt-aso-oke-runway',
  ),
  SampleNotification(
    id: 'sn-live',
    kind: 'live_started',
    actor: 'atelier.zainab',
    message: 'is live: Ankara Fittings Live.',
    minutesAgo: 8,
    refId: 'live-zainab-fittings',
  ),
  SampleNotification(
    id: 'sn-message',
    kind: 'message',
    actor: 'nneka.obi',
    message: 'sent you a message.',
    minutesAgo: 2,
    refId: 'conv-nneka',
  ),
  SampleNotification(
    id: 'sn-request',
    kind: 'message_request',
    actor: 'tolu.adeyemi',
    message: 'wants to message you.',
    minutesAgo: 35,
    refId: 'conv-request-tolu',
  ),
  SampleNotification(
    id: 'sn-ad-review',
    kind: 'ad_review',
    actor: 'apparule',
    message: 'Your ad Maxi Set Launch is in review.',
    minutesAgo: 120,
    refId: 'cmp-amara-maxi',
  ),
  SampleNotification(
    id: 'sn-ad-budget',
    kind: 'ad_budget_used',
    actor: 'apparule',
    message: 'Your ad Ankara Suit Promotion used 67 percent of its budget.',
    minutesAgo: 240,
    refId: 'cmp-amara-suit',
  ),
  SampleNotification(
    id: 'sn-ad-ended',
    kind: 'ad_ended',
    actor: 'apparule',
    message: 'Your ad Kaftan Season has ended.',
    minutesAgo: 2880,
    refId: 'cmp-amara-ended',
  ),
];
