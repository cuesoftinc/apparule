import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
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

/// Every API failure reaching a screen shows a designed state, never the
/// raw exception text: a 404 on a profile, post, follow list or comments is
/// the not-found state (no Retry, a way back); every other failure is the
/// load-failed state (alert glyph, one line, Retry).

DioException _status(int code) {
  final options = RequestOptions(path: '/api/v1/missing');
  return DioException(
    requestOptions: options,
    response: Response<void>(requestOptions: options, statusCode: code),
    type: DioExceptionType.badResponse,
  );
}

class _FailingProfiles implements ProfileRepository {
  _FailingProfiles(this.status);

  final int status;
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw _status(status);
  }
}

class _FailingNotifications implements NotificationRepository {
  _FailingNotifications(this.status);

  final int status;
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw _status(status);
  }
}

class _FailingPosts implements PostRepository {
  _FailingPosts(this.status);

  final int status;
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw _status(status);
  }
}

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  final profileScreens = <String, Widget Function()>{
    'Profile': ProfileScreen.new,
    'Edit Profile': EditProfileScreen.new,
  };
  final settingsScreens = <String, Widget Function()>{
    'Settings': SettingsScreen.new,
    'Notification settings': NotificationSettingsScreen.new,
    'Privacy settings': PrivacySettingsScreen.new,
    'Account and data': AccountDataScreen.new,
    'Appearance': AppearanceScreen.new,
  };

  Future<void> expectDesignedError(WidgetTester tester) async {
    await tester.pumpAndSettle();

    expect(find.byType(AppLoadFailed), findsOneWidget);
    expect(find.text('We couldn’t load this. Try again.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.textContaining('404'), findsNothing);
    expect(find.textContaining('validateStatus'), findsNothing);
    expect(find.textContaining('not available'), findsNothing);
    expect(find.byType(NotFoundState), findsNothing);
  }

  Future<void> expectNotFound(
    WidgetTester tester, {
    required EmptyStateKind kind,
  }) async {
    await tester.pumpAndSettle();

    expect(find.byType(NotFoundState), findsOneWidget);
    expect(find.text(kind.title(_en)), findsOneWidget);
    expect(find.text(kind.body(_en)), findsOneWidget);
    expect(find.text(kind.cta(_en)!), findsOneWidget);
    expect(find.byType(AppLoadFailed), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('We couldn’t load this. Try again.'), findsNothing);
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.textContaining('404'), findsNothing);
  }

  Future<void> expectPostUnavailable(WidgetTester tester) async {
    await tester.pumpAndSettle();

    const kind = EmptyStateKind.postUnavailable;
    expect(find.text(kind.title(_en)), findsOneWidget);
    expect(find.text(kind.body(_en)), findsOneWidget);
    expect(find.text(kind.cta(_en)!), findsOneWidget);
    expect(find.byType(AppLoadFailed), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.textContaining('404'), findsNothing);
  }

  for (final entry in settingsScreens.entries) {
    testWidgets('${entry.key} maps an API 500 to the Settings error state and '
        'Try Again asks again', (tester) async {
      final repository = _FailingProfiles(500);
      await tester.pumpApp(entry.value(), profileRepository: repository);
      await tester.pumpAndSettle();

      expect(find.byType(StateMessage), findsOneWidget);
      expect(find.text('Couldn’t load settings'), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.textContaining('DioException'), findsNothing);

      final before = repository.calls;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(repository.calls, greaterThan(before));
      expect(find.byType(StateMessage), findsOneWidget);
    });
  }

  for (final entry in profileScreens.entries) {
    testWidgets('${entry.key} maps an API 500 to the designed error and '
        'Retry asks again', (tester) async {
      final repository = _FailingProfiles(500);
      // The default test window takes the iPad layout, whose error state
      // shows a picture: its sweep stands still so the pumps settle.
      await tester.pumpApp(
        entry.value(),
        profileRepository: repository,
        reducedMotion: true,
      );
      await expectDesignedError(tester);

      final before = repository.calls;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.calls, greaterThan(before));
      expect(find.byType(AppLoadFailed), findsOneWidget);
    });
  }

  testWidgets('Notifications maps an API 500 to the designed error', (
    tester,
  ) async {
    await tester.pumpApp(
      const NotificationsScreen(),
      notificationRepository: _FailingNotifications(500),
    );
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t load notifications'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.textContaining('DioException'), findsNothing);
  });

  final postScreens = <String, Widget Function()>{
    'Public profile': () => const PublicProfileScreen(username: 'nobody.here'),
    'Follow list': () => const FollowListScreen(
      username: 'nobody.here',
      initialKind: FollowListKind.followers,
    ),
  };

  for (final entry in postScreens.entries) {
    testWidgets('${entry.key} maps an API 500 to the designed error and '
        'Retry asks again', (tester) async {
      final repository = _FailingPosts(500);
      await tester.pumpApp(entry.value(), postRepository: repository);
      await expectDesignedError(tester);

      final before = repository.calls;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.calls, greaterThan(before));
      expect(find.byType(AppLoadFailed), findsOneWidget);
    });
  }
  final postStateScreens = <String, (Widget Function(), String)>{
    'Post detail': (
      () => const PostDetailScreen(postId: 'missing'),
      'Couldn’t load this post',
    ),
    'Comments': (
      () => const CommentsScreen(postId: 'missing'),
      'Couldn’t load comments',
    ),
    'Discover': (ExploreScreen.new, 'Couldn’t load Discover'),
  };

  for (final entry in postStateScreens.entries) {
    testWidgets('${entry.key} maps an API 500 to the Error State and Try '
        'Again asks again', (tester) async {
      final repository = _FailingPosts(500);
      await tester.pumpApp(entry.value.$1(), postRepository: repository);
      await tester.pumpAndSettle();

      expect(find.text(entry.value.$2), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.textContaining('DioException'), findsNothing);
      expect(find.textContaining('500'), findsNothing);

      final before = repository.calls;
      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      expect(repository.calls, greaterThan(before));
      expect(find.text(entry.value.$2), findsOneWidget);
    });
  }

  group('a 404 means the thing does not exist', () {
    testWidgets('Profile shows the not-found state', (tester) async {
      await tester.pumpApp(
        const ProfileScreen(),
        profileRepository: _FailingProfiles(404),
      );
      await expectNotFound(tester, kind: EmptyStateKind.profileUnavailable);
    });

    testWidgets('Public profile names the username', (tester) async {
      await tester.pumpApp(
        const PublicProfileScreen(username: 'nobody.here'),
        postRepository: _FailingPosts(404),
      );
      await expectNotFound(tester, kind: EmptyStateKind.profileUnavailable);
    });

    testWidgets('Follow list names the username', (tester) async {
      await tester.pumpApp(
        const FollowListScreen(
          username: 'nobody.here',
          initialKind: FollowListKind.followers,
        ),
        postRepository: _FailingPosts(404),
      );
      await expectNotFound(tester, kind: EmptyStateKind.profileUnavailable);
    });

    testWidgets('Post detail shows the post not-found state', (tester) async {
      await tester.pumpApp(
        const PostDetailScreen(postId: 'missing'),
        postRepository: _FailingPosts(404),
      );
      await expectPostUnavailable(tester);
    });

    testWidgets('Comments shows the post not-found state', (tester) async {
      await tester.pumpApp(
        const CommentsScreen(postId: 'missing'),
        postRepository: _FailingPosts(404),
      );
      await expectPostUnavailable(tester);
    });

    testWidgets('Discover keeps the Error State with Try Again', (
      tester,
    ) async {
      await tester.pumpApp(
        const ExploreScreen(),
        postRepository: _FailingPosts(404),
      );
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load Discover'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
    });
  });
}
