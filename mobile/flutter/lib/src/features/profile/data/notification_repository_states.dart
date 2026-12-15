import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';

/// `--dart-define=SAMPLE_NOTIFICATIONS=states` draws the Notifications states
/// on a phone, one per visit: the first visit waits 12 s and then fails
/// (Loading, then Error), the second visit answers empty, the third answers the
/// sample list (one row of every kind) with the order updates missing, and
/// every read after answers the sample list.
class NotificationRepositoryStates
    implements
        NotificationRepository,
        NotificationOrdersStatus,
        NotificationVisits {
  NotificationRepositoryStates({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final List<AppNotification> _sample = <AppNotification>[];
  bool _seeded = false;
  int _visits = 0;
  bool _visitRead = false;
  bool _ordersFailed = false;

  @override
  bool get orderUpdatesFailed => _ordersFailed;

  @override
  void beginVisit() {
    _visits++;
    _visitRead = true;
  }

  @override
  Future<PagedPage<AppNotification>> notificationsPage({String? cursor}) async {
    if (cursor != null) return pageOfList(_sampleList(), cursor);
    return pageOfList(await _firstRead(), null);
  }

  Future<List<AppNotification>> _firstRead() async {
    if (!_visitRead) return _sampleList();
    _visitRead = false;
    _ordersFailed = _visits == 3;
    switch (_visits) {
      case 1:
        await Future<void>.delayed(const Duration(seconds: 12));
        throw StateError('sample notifications error');
      case 2:
        return const <AppNotification>[];
      default:
        return _sampleList();
    }
  }

  List<AppNotification> _sampleList() {
    if (!_seeded) {
      _seeded = true;
      final now = _now();
      AppNotification note(
        String id,
        NotificationKind kind,
        String actor,
        String text,
        Duration ago, {
        String? thumb,
        bool unread = false,
      }) => AppNotification(
        id: id,
        kind: kind,
        payloadRef: id,
        text: text,
        actorUsername: actor,
        actorAvatarUrl: '/social/avatars/$actor.jpg',
        thumbUrl: thumb == null ? null : '/social/looks/$thumb.jpg',
        createdAt: now.subtract(ago),
        readAt: unread ? null : now,
      );
      _sample.addAll(<AppNotification>[
        note(
          's1',
          NotificationKind.like,
          'obi.nnamdi',
          'obi.nnamdi liked your look',
          const Duration(hours: 2),
          thumb: 'adaora-blush-ballgown',
          unread: true,
        ),
        note(
          's2',
          NotificationKind.message,
          'chinedu.ok',
          'chinedu.ok sent you a message',
          const Duration(hours: 1),
          thumb: 'adaora-corset-gown',
          unread: true,
        ),
        note(
          's3',
          NotificationKind.follow,
          'lerato.dlm',
          'lerato.dlm started following you',
          const Duration(hours: 5),
          unread: true,
        ),
        note(
          's4',
          NotificationKind.comment,
          'yabathreadclub',
          'yabathreadclub commented on your look',
          const Duration(hours: 9),
          thumb: 'adaora-ivory-mermaid',
          unread: true,
        ),
        note(
          's5',
          NotificationKind.quote,
          'maisonadaora',
          'maisonadaora quoted your request #APR-1033 · ₦40,000',
          const Duration(hours: 12),
          thumb: 'adaora-lace-aso-ebi',
          unread: true,
        ),
        note(
          's6',
          NotificationKind.storyReply,
          'akosua.b',
          'akosua.b replied to your story',
          const Duration(days: 1),
          thumb: 'adaora-satin-slip',
        ),
        note(
          's7',
          NotificationKind.statusChange,
          'temi.adeyemi',
          'temi.adeyemi order delivered',
          const Duration(days: 2),
          thumb: 'ytc-ankara-bomber',
        ),
        note(
          's8',
          NotificationKind.eventReminder,
          'kemi.asoebi',
          'Lagos Fashion Week starts tomorrow at 6pm',
          const Duration(days: 2),
        ),
        note(
          's9',
          NotificationKind.liveStarted,
          'atelier.ifeoma',
          'atelier.ifeoma is live now',
          const Duration(days: 3),
        ),
        note(
          's10',
          NotificationKind.messageRequest,
          'brian.otieno',
          'brian.otieno wants to message you',
          const Duration(days: 3),
        ),
        note(
          's11',
          NotificationKind.adReview,
          'apparule',
          'Your ad Maxi Set Launch is in review',
          const Duration(days: 4),
        ),
        note(
          's12',
          NotificationKind.adBudgetUsed,
          'apparule',
          'Your ad Ankara Suit Promotion used 67 percent of its budget',
          const Duration(days: 4),
        ),
        note(
          's13',
          NotificationKind.adEnded,
          'apparule',
          'Your ad Kaftan Season has ended',
          const Duration(days: 5),
        ),
        note(
          's14',
          NotificationKind.payout,
          'temi.adeyemi',
          'Payout released for order #APR-1058 · ₦55,800',
          const Duration(days: 6),
        ),
        note(
          's15',
          NotificationKind.parentConsentApproved,
          'Apparule',
          'Your parent or guardian approved your account. '
              'You can now post, message, measure and order.',
          const Duration(days: 6, hours: 2),
        ),
        note(
          's16',
          NotificationKind.parentConsentDeclined,
          'Apparule',
          'Your parent or guardian declined your account. '
              'You can ask them again from Parent Approval.',
          const Duration(days: 6, hours: 4),
        ),
        note(
          's17',
          NotificationKind.parentConsentExpired,
          'Apparule',
          'The link we emailed your parent or guardian expired. '
              'Send a new one from Parent Approval.',
          const Duration(days: 6, hours: 6),
        ),
      ]);
    }
    return List<AppNotification>.unmodifiable(_sample);
  }

  @override
  Future<void> markAllRead() async {}

  @override
  Future<void> markOrderKindsRead() async {}

  @override
  Future<void> remove(String id) async =>
      _sample.removeWhere((note) => note.id == id);

  /// The sample's unread rows apart from its orders: the bell dots as the
  /// samples show it, and the Orders tab carries no badge.
  @override
  Future<List<AppNotification>> unread() async => <AppNotification>[
    for (final note in _sampleList())
      if (note.unread && !note.kind.isOrderKind) note,
  ];
}
