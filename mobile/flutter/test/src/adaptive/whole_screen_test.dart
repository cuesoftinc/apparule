import 'dart:ui' show Size;

import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/data/email_sign_in_draft.dart';
import 'package:apparule/src/features/auth/domain/email_code_sent.dart';
import 'package:flutter/widgets.dart' show WidgetsApp;
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// The C84 lock: every page listed here fills the iPad window in portrait
/// and landscape, never leaving a blank band wider than the page margin at
/// either side (the phone screen lifted into a column, or a centred card).
///
/// A family that gets its iPad layout adds its pages to [wholeScreenPages]:
/// the route, whether the viewer is signed in, and the taps that reach the
/// state (a pager's later pages, an open sheet).
class WholeScreenPage {
  const WholeScreenPage(
    this.name,
    this.path, {
    this.signedIn = true,
    this.onboardingSeen = true,
    this.overrides = const <Override>[],
    this.before,
  });

  final String name;
  final String path;
  final bool signedIn;
  final bool onboardingSeen;
  final List<Override> overrides;

  /// Runs after the route opens and settles, to reach a later state.
  final Future<void> Function(WidgetTester tester)? before;
}

class _SeededDraft extends EmailSignInDraft {
  @override
  EmailCodeDraft? build() => const EmailCodeDraft(
    address: 'grace@example.com',
    sent: EmailCodeSent(
      expiresIn: Duration(minutes: 10),
      resendAfter: Duration(seconds: 30),
    ),
  );
}

/// Taps Next [times] times on the onboarding pager.
Future<void> Function(WidgetTester) _onboardingPage(int times) =>
    (tester) async {
      for (var i = 0; i < times; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
    };

final List<WholeScreenPage> wholeScreenPages = <WholeScreenPage>[
  for (var page = 0; page < 5; page++)
    WholeScreenPage(
      'onboarding page ${page + 1}',
      '/welcome',
      signedIn: false,
      onboardingSeen: false,
      before: _onboardingPage(page),
    ),
  const WholeScreenPage('sign-in', '/signin', signedIn: false),
  const WholeScreenPage('email request', '/signin/email', signedIn: false),
  WholeScreenPage(
    'email code',
    '/signin/code',
    signedIn: false,
    overrides: <Override>[
      emailSignInDraftProvider.overrideWith(_SeededDraft.new),
    ],
  ),
  const WholeScreenPage('age consent', '/onboarding/age'),
  const WholeScreenPage('first action', '/onboarding/first-action'),
];

Future<void> _open(
  WidgetTester tester,
  WholeScreenPage page,
  Size size, {
  double textScale = 1,
}) async {
  useWindow(tester, size, textScale: textScale);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: page.signedIn
        ? AuthRepositoryFake(initialSession: AuthRepositoryFake.seedSession)
        : AuthRepositoryFake(),
    preferences: <String, Object>{'onboarding_seen': page.onboardingSeen},
    overrides: page.overrides,
  );
  if (page.path != '/welcome') {
    routerOf(tester).go(page.path);
    await tester.pumpAndSettle();
  }
  await page.before?.call(tester);
  expect(
    routerOf(tester).routerDelegate.state.uri.path,
    page.path,
    reason: '${page.name} opened somewhere else',
  );
}

void main() {
  for (final size in wholeScreenSizes) {
    group(size.name, () {
      for (final page in wholeScreenPages) {
        testWidgets('${page.name} fills the window', (tester) async {
          WidgetsApp.debugAllowBannerOverride = false;
          addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          await expectWholeScreen(tester, reason: page.name);
        });

        testWidgets('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
