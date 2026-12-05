import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notification_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Every API failure reaching a screen shows the designed error state
/// (alert glyph, one line, Retry) — never the raw exception text.

DioException _notFound() {
  final options = RequestOptions(path: '/api/v1/missing');
  return DioException(
    requestOptions: options,
    response: Response<void>(requestOptions: options, statusCode: 404),
    type: DioExceptionType.badResponse,
  );
}

class _FailingProfiles implements ProfileRepository {
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw _notFound();
  }
}

class _FailingNotifications implements NotificationRepository {
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw _notFound();
  }
}

class _FailingPosts implements PostRepository {
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw _notFound();
  }
}

void main() {
  final profileScreens = <String, Widget Function()>{
    'Profile': ProfileScreen.new,
    'Settings': SettingsScreen.new,
    'Notification settings': NotificationSettingsScreen.new,
    'Privacy settings': PrivacySettingsScreen.new,
    'Account and data': AccountDataScreen.new,
    'Edit profile': EditProfileScreen.new,
  };

  Future<void> expectDesignedError(WidgetTester tester) async {
    await tester.pumpAndSettle();

    expect(find.byType(AppLoadFailed), findsOneWidget);
    expect(find.text("We couldn't load this. Try again."), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.textContaining('404'), findsNothing);
    expect(find.textContaining('validateStatus'), findsNothing);
    expect(find.textContaining("doesn't exist"), findsNothing);
  }

  for (final entry in profileScreens.entries) {
    testWidgets('${entry.key} maps an API 404 to the designed error and '
        'Retry asks again', (tester) async {
      final repository = _FailingProfiles();
      await tester.pumpApp(entry.value(), profileRepository: repository);
      await expectDesignedError(tester);

      final before = repository.calls;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.calls, greaterThan(before));
      expect(find.byType(AppLoadFailed), findsOneWidget);
    });
  }

  testWidgets('Notifications maps an API 404 to the designed error', (
    tester,
  ) async {
    await tester.pumpApp(
      const NotificationsScreen(),
      notificationRepository: _FailingNotifications(),
    );
    await expectDesignedError(tester);
  });

  final postScreens = <String, Widget Function()>{
    'Public profile': () => const PublicProfileScreen(username: 'nobody.here'),
    'Post detail': () => const PostDetailScreen(postId: 'missing'),
    'Comments': () => const CommentsScreen(postId: 'missing'),
    'Discover': ExploreScreen.new,
    'Follow list': () => const FollowListScreen(
      username: 'nobody.here',
      initialKind: FollowListKind.followers,
    ),
  };

  for (final entry in postScreens.entries) {
    testWidgets('${entry.key} maps an API 404 to the designed error and '
        'Retry asks again', (tester) async {
      final repository = _FailingPosts();
      await tester.pumpApp(entry.value(), postRepository: repository);
      await expectDesignedError(tester);

      final before = repository.calls;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.calls, greaterThan(before));
      expect(find.byType(AppLoadFailed), findsOneWidget);
    });
  }
}
