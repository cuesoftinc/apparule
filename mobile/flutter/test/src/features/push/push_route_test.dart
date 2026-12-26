import 'package:apparule/src/features/push/presentation/push_route.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tapped push opens the screen its data names: order pushes C8, payout
/// pushes C14, and anything without a destination the activity sheet.
void main() {
  test('an order push opens the order the push names (C8)', () {
    for (final kind in <String>['quote', 'status_change']) {
      final route = pushRoute(<String, String>{
        'kind': kind,
        'notification_id': 'n-1',
        'ref_kind': 'request',
        'ref_id': 'req-apr-1042',
      });
      expect(route, isA<OrderDetailRoute>(), reason: kind);
      expect((route! as OrderDetailRoute).id, 'req-apr-1042');
    }
  });

  test('a payout push opens earnings (C14), with no record id', () {
    expect(
      pushRoute(<String, String>{'kind': 'payout', 'notification_id': 'n-2'}),
      isA<EarningsRoute>(),
    );
    expect(
      pushRoute(<String, String>{'kind': 'payout_ready'}),
      isA<PayoutAccountRoute>(),
    );
  });

  test('a message push opens its chat and a comment its post', () {
    final chat = pushRoute(<String, String>{
      'kind': 'message',
      'ref_id': 'conv-1',
    });
    expect((chat! as ChatRoute).id, 'conv-1');
    final post = pushRoute(<String, String>{
      'kind': 'comment',
      'ref_id': 'post-1',
    });
    expect((post! as PostDetailRoute).id, 'post-1');
  });

  test('a ready try-on push opens Try On for its post', () {
    final route = pushRoute(<String, String>{
      'kind': 'try_on_ready',
      'notification_id': 'n-3',
      'ref_kind': 'post',
      'ref_id': 'post-1',
    });
    expect((route! as TryOnRoute).postId, 'post-1');
  });

  test('a push that names no record opens the activity sheet', () {
    // The "N new likes" summary carries the kind and nothing else.
    expect(
      pushRoute(<String, String>{'kind': 'like'}),
      isA<NotificationsRoute>(),
    );
    // A follow push names the follower by username and opens that profile;
    // the "N new followers" summary names nobody and opens the sheet.
    expect(
      pushRoute(<String, String>{'kind': 'follow', 'ref_id': 'ada.designs'}),
      isA<PublicProfileRoute>().having(
        (route) => route.username,
        'username',
        'ada.designs',
      ),
    );
    expect(
      pushRoute(<String, String>{'kind': 'follow'}),
      isA<NotificationsRoute>(),
    );
    // A kind a newer server sends.
    expect(
      pushRoute(<String, String>{'kind': 'something_new', 'ref_id': 'x'}),
      isA<NotificationsRoute>(),
    );
    expect(pushRoute(const <String, String>{}), isA<NotificationsRoute>());
  });

  test('the silent capture result has no destination', () {
    expect(
      pushRoute(<String, String>{
        'kind': 'capture_result',
        'ref_kind': 'session',
        'ref_id': 's-1',
      }),
      isNull,
    );
  });
}
