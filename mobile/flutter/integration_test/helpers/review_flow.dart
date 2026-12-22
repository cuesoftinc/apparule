import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';

/// Pacing and the accounts the App Review recording uses. The store review
/// account's address and fixed code never reach a define or a file: the host
/// driver hands them over at run time ([registerReviewExtensions]); without a
/// code the owner types it on the phone. [newEmail], when set, adds the
/// register and delete segment on a throwaway account.
class ReviewFlowEnv {
  const ReviewFlowEnv({
    this.newEmail = '',
    this.beat = const Duration(milliseconds: 1800),
    this.keyDelay = const Duration(milliseconds: 90),
    this.codeWait = const Duration(minutes: 6),
    this.ownerWait = const Duration(minutes: 3),
    this.mirrored = false,
  });

  final String newEmail;
  final Duration beat;
  final Duration keyDelay;

  /// How long a code may take: an emailed one, or the owner typing it.
  final Duration codeWait;

  /// How long the owner has for a system prompt (camera access).
  final Duration ownerWait;

  /// Whether the phone is shown through iPhone Mirroring, where apps cannot
  /// use the iPhone camera: the camera scene is then noted, not required.
  final bool mirrored;
}

const PatrolTesterConfig reviewConfig = PatrolTesterConfig(
  existsTimeout: Duration(seconds: 45),
  visibleTimeout: Duration(seconds: 45),
);

final Stopwatch _clock = Stopwatch();
Completer<String>? _codeWaiter;
String _reviewCode = '';
String _reviewEmail = '';
String _signUpEmail = '';
String _signUpCode = '';

/// The review account's address, once the host driver has handed it over.
String get reviewEmail => _reviewEmail;

/// The review account's fixed code, as handed over: the journey checks that
/// no screen it captures shows it.
String get reviewSignInCode => _reviewCode;

/// Registers the extensions the host driver calls: `ext.review.setCode`
/// with an emailed code the flow is waiting for,
/// `ext.review.setReviewAccount` with the review account's address and code,
/// and `ext.review.setSignUp` with the reserved sign-up address and its fixed
/// code (REVIEW_SIGNUP_EMAIL, REVIEW_SIGNUP_CODE), all kept in memory only.
/// None prints what it receives.
void registerReviewExtensions() {
  developer.registerExtension('ext.review.setCode', (method, params) async {
    final waiter = _codeWaiter;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete(params['code'] ?? '');
    }
    return developer.ServiceExtensionResponse.result('{"ok":true}');
  });
  developer.registerExtension('ext.review.setReviewAccount', (
    method,
    params,
  ) async {
    _reviewEmail = params['email'] ?? '';
    _reviewCode = params['code'] ?? '';
    return developer.ServiceExtensionResponse.result('{"ok":true}');
  });
  developer.registerExtension('ext.review.setSignUp', (method, params) async {
    _signUpEmail = params['email'] ?? '';
    _signUpCode = params['code'] ?? '';
    return developer.ServiceExtensionResponse.result('{"ok":true}');
  });
}

/// Sets the review account without a driver (the dry run on fakes).
@visibleForTesting
void debugReviewAccount(String email, String code) {
  _reviewEmail = email;
  _reviewCode = code;
}

/// Waits up to [wait] for the host driver to hand over the review account.
Future<void> waitForReviewAccount(
  PatrolTester $, [
  Duration wait = const Duration(seconds: 60),
]) async {
  final watch = Stopwatch()..start();
  while (_reviewEmail.isEmpty) {
    if (watch.elapsed > wait) {
      throw TimeoutException('The host driver sent no review account');
    }
    await $.tester.pump(const Duration(milliseconds: 200));
  }
}

/// Prints one `STEP` line per scene, with the seconds since the flow began.
void step(String name) {
  if (!_clock.isRunning) _clock.start();
  final s = (_clock.elapsedMilliseconds / 1000).toStringAsFixed(1);
  // ignore: avoid_print, the host reads these lines to time the recording.
  print('STEP $s $name');
}

final List<String> _missing = <String>[];

/// Records [scene] as not shown when [shown] is false, printing what the
/// screen shows instead, and answers [shown].
bool need(String scene, {required bool shown}) {
  if (shown) return true;
  _missing.add(scene);
  final texts = <String>{
    for (final e in find.byType(Text).hitTestable().evaluate())
      if ((e.widget as Text).data case final String t when t.trim().isNotEmpty)
        t.trim(),
  };
  // ignore: avoid_print, the host reads these lines.
  print('MISSING $scene; the screen shows: ${texts.take(25).join(' | ')}');
  return false;
}

/// Fails the run, after it has played to the end, when a scene Apple asked
/// to see was not shown, so a video without it is never uploaded.
void failOnMissingScenes() {
  if (_missing.isEmpty) return;
  // ignore: avoid_print, the host reads these lines.
  print('MISSING SCENES: ${_missing.join(', ')}');
  final missing = List<String>.of(_missing);
  _missing.clear();
  throw TestFailure('The recording did not show: ${missing.join(', ')}');
}

/// Asks the owner to act on the phone: the host script turns `OWNER <what>`
/// into a prompt in the terminal.
void owner(String what) {
  // ignore: avoid_print, the host reads these lines.
  print('OWNER $what');
}

Future<void> pause(
  PatrolTester $,
  ReviewFlowEnv env, [
  double times = 1,
]) async {
  final frames = (env.beat.inMilliseconds * times / 100).ceil();
  for (var i = 0; i < frames; i++) {
    await $.tester.pump(const Duration(milliseconds: 100));
  }
}

/// Types through the field's editing state, one character per
/// [ReviewFlowEnv.keyDelay], so
/// the device shows it being typed. The state is read before the tap and
/// returned: after it the keyboard takes the bottom of the screen, and a row
/// of a list there is in no finder until the app has scrolled it back.
Future<EditableTextState> typeSlowly(
  PatrolTester $,
  ReviewFlowEnv env,
  Finder field,
  String text,
) async {
  final state = $.tester.state<EditableTextState>(field.first);
  await $.tester.tap(field.first);
  await $.pump(const Duration(milliseconds: 300));
  for (var i = 1; i <= text.length; i++) {
    state.updateEditingValue(
      TextEditingValue(
        text: text.substring(0, i),
        selection: TextSelection.collapsed(offset: i),
      ),
    );
    await $.tester.pump(env.keyDelay);
  }
  return state;
}

Future<void> tapText(PatrolTester $, ReviewFlowEnv env, String text) async {
  await $(text).waitUntilVisible();
  await pause($, env, 0.6);
  await $(text).tap();
  await $.pump(const Duration(milliseconds: 400));
}

Future<void> tapLabel(PatrolTester $, ReviewFlowEnv env, String label) async {
  final f = find.bySemanticsLabel(label).hitTestable();
  await $(f).waitUntilVisible();
  await pause($, env, 0.6);
  await $(f.first).tap();
  await $.pump(const Duration(milliseconds: 400));
}

Future<bool> exists(
  PatrolTester $,
  Finder finder, [
  Duration wait = const Duration(seconds: 4),
]) async {
  final tries = (wait.inMilliseconds / 150).ceil();
  for (var i = 0; i < tries; i++) {
    await $.tester.pump(const Duration(milliseconds: 150));
    if (finder.evaluate().isNotEmpty) return true;
  }
  return finder.evaluate().isNotEmpty;
}

/// Taps [text] when it shows within [wait]; logs and moves on otherwise.
Future<bool> maybeTapText(
  PatrolTester $,
  ReviewFlowEnv env,
  String text, {
  Duration wait = const Duration(seconds: 6),
}) async {
  if (!await exists($, find.text(text).hitTestable(), wait)) {
    // ignore: avoid_print, the host reads these lines.
    print('SKIP missing text "$text"');
    return false;
  }
  await tapText($, env, text);
  return true;
}

Future<bool> maybeTapLabel(
  PatrolTester $,
  ReviewFlowEnv env,
  String label, {
  Duration wait = const Duration(seconds: 6),
}) async {
  if (!await exists($, find.bySemanticsLabel(label).hitTestable(), wait)) {
    // ignore: avoid_print, the host reads these lines.
    print('SKIP missing label "$label"');
    return false;
  }
  await tapLabel($, env, label);
  return true;
}

Future<void> scrollDown(
  PatrolTester $,
  ReviewFlowEnv env, {
  double by = 420,
}) async {
  final scrollable = find.byType(Scrollable).hitTestable();
  if (scrollable.evaluate().isEmpty) return;
  await $.tester.fling(scrollable.first, Offset(0, -by), 600);
  await pause($, env, 0.8);
}

/// Pops routes until the tab bar shows again.
Future<void> backToTabs(PatrolTester $, ReviewFlowEnv env) async {
  final tabs = find.bySemanticsLabel('Reels').hitTestable();
  for (
    var i = 0;
    i < 8 && !await exists($, tabs, const Duration(seconds: 1));
    i++
  ) {
    await $.tester.binding.handlePopRoute();
    await pause($, env, 0.6);
  }
}

/// Taps through the first-launch onboarding to the welcome screen.
Future<void> skipOnboarding(PatrolTester $, ReviewFlowEnv env) async {
  if (!await exists($, find.text('Next'), const Duration(seconds: 20))) {
    return;
  }
  await pause($, env, 2.5);
  for (var i = 0; i < 6 && find.text('Get Started').evaluate().isEmpty; i++) {
    await tapText($, env, 'Next');
    await pause($, env, 1.5);
  }
  await tapText($, env, 'Get Started');
}

/// Welcome: the one "Email or phone number" field, Continue, then the code.
Future<void> signIn(
  PatrolTester $,
  ReviewFlowEnv env, {
  required String email,
  required Future<void> Function() code,
}) async {
  await $('Continue').waitUntilVisible();
  await pause($, env);
  await typeSlowly($, env, find.byType(EditableText), email);
  await pause($, env, 0.8);
  await tapText($, env, 'Continue');
  await $('Verification Code').waitUntilVisible();
  await pause($, env);
  await code();
  if (await exists($, find.text('Verify Code').hitTestable())) {
    await pause($, env, 0.6);
    final verify = find.text('Verify Code').hitTestable();
    if (verify.evaluate().isNotEmpty) await $(verify.first).tap();
    await $.pump(const Duration(milliseconds: 400));
  }
  // Leaves the code screen within the wait, or the test fails here.
  await waitGone($, find.text('Verification Code'), env.codeWait);
}

/// Waits until [finder] finds nothing, failing after [wait].
Future<void> waitGone(PatrolTester $, Finder finder, Duration wait) async {
  final watch = Stopwatch()..start();
  while (finder.evaluate().isNotEmpty) {
    if (watch.elapsed > wait) {
      throw TimeoutException('Still showing $finder after $wait');
    }
    await $.tester.pump(const Duration(milliseconds: 200));
  }
}

/// The code field on the code screen: types [code] when given, otherwise asks
/// the owner to type it on the phone and waits until all six digits are in
/// (or the screen has moved on, bounded by [ReviewFlowEnv.codeWait]).
Future<void> enterCode(
  PatrolTester $,
  ReviewFlowEnv env, {
  String code = '',
}) async {
  final field = find.byType(EditableText);
  if (code.isNotEmpty) {
    await typeSlowly($, env, field, code);
    await pause($, env, 0.8);
    return;
  }
  await $.tester.tap(field.first);
  await $.pump(const Duration(milliseconds: 300));
  owner('ENTER_CODE');
  final watch = Stopwatch()..start();
  while (true) {
    final shown = field.evaluate();
    if (shown.isEmpty) return;
    final typed = $.tester.widget<EditableText>(field.first).controller.text;
    if (typed.length >= 6) break;
    if (watch.elapsed > env.codeWait) {
      throw TimeoutException('No code typed within ${env.codeWait}');
    }
    await $.tester.pump(const Duration(milliseconds: 200));
  }
  owner('CODE_DONE');
  await pause($, env, 0.8);
}

/// The review account's code: typed from what the host driver handed over
/// with the address, or, when it sent none, by the owner on the phone.
Future<void> reviewCode(PatrolTester $, ReviewFlowEnv env) =>
    enterCode($, env, code: _reviewCode);

/// An emailed code for [ReviewFlowEnv.newEmail]: whichever comes first, the
/// host writing it to `REVIEW_CODE_FILE` or the owner typing it on the phone.
Future<void> emailedCode(PatrolTester $, ReviewFlowEnv env) async {
  final waiter = Completer<String>();
  _codeWaiter = waiter;
  // ignore: avoid_print, the host reads this line to know a code is due.
  print('WAITING_FOR_CODE');
  final field = find.byType(EditableText);
  await $.tester.tap(field.first);
  await $.pump(const Duration(milliseconds: 300));
  owner('ENTER_CODE');
  final watch = Stopwatch()..start();
  while (!waiter.isCompleted) {
    if (field.evaluate().isEmpty) break;
    final typed = $.tester.widget<EditableText>(field.first).controller.text;
    if (typed.length >= 6) break;
    if (watch.elapsed > env.codeWait) {
      throw TimeoutException('No emailed code within ${env.codeWait}');
    }
    await $.tester.pump(const Duration(milliseconds: 200));
  }
  _codeWaiter = null;
  owner('CODE_DONE');
  if (waiter.isCompleted) {
    await enterCode($, env, code: await waiter.future);
  }
}

/// The screens a first sign-in may show: the age question and the body
/// question. An account that has answered them goes straight to the feed.
Future<void> firstSignInQuestions(PatrolTester $, ReviewFlowEnv env) async {
  if (await maybeTapText(
    $,
    env,
    'I am 18 or older',
    wait: const Duration(seconds: 8),
  )) {
    await pause($, env);
    await tapText($, env, 'Continue');
    await pause($, env);
  }
  if (await exists(
    $,
    find.text('Which Body Should We Show You?'),
    const Duration(seconds: 5),
  )) {
    await pause($, env);
    await tapText($, env, 'Skip');
    await pause($, env);
  }
}

/// You → More → Settings.
Future<void> openSettings(PatrolTester $, ReviewFlowEnv env) async {
  await backToTabs($, env);
  await tapLabel($, env, 'You');
  await pause($, env);
  // The You tab keeps its stack; tapping it again returns to the profile.
  final more = find.bySemanticsLabel('More').hitTestable();
  if (!await exists($, more, const Duration(seconds: 2))) {
    await tapLabel($, env, 'You');
    await pause($, env);
  }
  await tapLabel($, env, 'More');
  await tapText($, env, 'Settings');
  await pause($, env);
}

/// Settings → Log Out, back to the welcome screen.
Future<void> signOut(PatrolTester $, ReviewFlowEnv env) async {
  await openSettings($, env);
  await $.scrollUntilVisible(finder: $('Log Out'));
  await pause($, env, 0.6);
  await tapText($, env, 'Log Out');
  // Log Out asks first: the sheet's own Log Out confirms.
  await $('Log out?').waitUntilVisible();
  await $('Log Out').last.tap();
  await $('Continue').waitUntilVisible();
  await pause($, env, 1.5);
}

/// Settings → Account and Data → Delete Account → Delete My Account → type
/// DELETE. Only [confirm] taps the last Delete My Account; the review
/// account is never deleted, so it backs out there instead.
Future<void> walkAccountDeletion(
  PatrolTester $,
  ReviewFlowEnv env, {
  required bool confirm,
  required String signedInAs,
}) async {
  if (confirm &&
      (signedInAs.isEmpty ||
          signedInAs.trim().toLowerCase() ==
              reviewEmail.trim().toLowerCase())) {
    throw StateError('The recording never deletes the review account.');
  }
  await openSettings($, env);
  await $.scrollUntilVisible(finder: $('Account and Data'));
  await tapText($, env, 'Account and Data');
  await pause($, env);
  await $.scrollUntilVisible(finder: $('Delete Account'));
  await tapText($, env, 'Delete Account');
  await pause($, env, 1.5);
  step('delete: explained');
  await $.scrollUntilVisible(finder: $('Delete My Account'));
  await tapText($, env, 'Delete My Account');
  await pause($, env);
  step('delete: type DELETE');
  await typeSlowly($, env, find.byType(EditableText), 'DELETE');
  await pause($, env, 1.5);
  if (!confirm) {
    step('delete: stop before the last tap (review account)');
    await backToTabs($, env);
    return;
  }
  final last = find.text('Delete My Account').hitTestable();
  await $(last.last).tap();
  step('delete: done');
  await pause($, env, 3);
}

/// Settings → Privacy and Consent → Blocked Accounts: unblocks the first
/// account, then returns to the tab bar.
Future<void> unblockAccounts(PatrolTester $, ReviewFlowEnv env) async {
  step('unblock: settings');
  await openSettings($, env);
  await $.scrollUntilVisible(finder: $('Account and Data'));
  await tapText($, env, 'Account and Data');
  await pause($, env);
  await $.scrollUntilVisible(finder: $('Privacy and Consent'));
  await tapText($, env, 'Privacy and Consent');
  await pause($, env);
  await $.scrollUntilVisible(finder: $('Blocked Accounts'));
  await tapText($, env, 'Blocked Accounts');
  await pause($, env, 2);
  step('unblock: unblock');
  for (var i = 0; i < 5 && await maybeTapText($, env, 'Unblock'); i++) {
    await pause($, env, 2);
  }
  final empty = await exists($, find.text('No blocked accounts'));
  if (!need('unblock: no blocked accounts left', shown: empty)) {
    // ignore: avoid_print, the host reads these lines.
    print(
      'CLEANUP NEEDED: run tool/review_recording.sh with '
      'TARGET=integration_test/app_review_cleanup_test.dart CAPTURE=none',
    );
  }
  await pause($, env);
  await backToTabs($, env);
}

/// Launch to signed in as the review account: onboarding, the welcome
/// screen, the email and its code, then any first sign-in question.
Future<void> launchAndSignIn(PatrolTester $, ReviewFlowEnv env) async {
  await waitForReviewAccount($);
  step('1 launch: onboarding');
  await skipOnboarding($, env);
  step('1 launch: welcome');
  await $('Continue').waitUntilVisible();
  await pause($, env, 2);
  step('2 sign in: review account');
  await signIn(
    $,
    env,
    email: reviewEmail,
    code: () => reviewCode($, env),
  );
  step('2 sign in: first-time questions');
  await firstSignInQuestions($, env);
  await pause($, env, 2);
}

/// Home, Discover and Reels: browse, like, open the comments.
Future<void> browse(PatrolTester $, ReviewFlowEnv env) async {
  step('3 home: feed');
  await backToTabs($, env);
  await tapLabel($, env, 'Home');
  await pause($, env, 2);
  await scrollDown($, env);
  await scrollDown($, env);
  step('3 discover');
  await tapLabel($, env, 'Discover');
  await pause($, env, 2.5);
  await scrollDown($, env);
  step('4 reels: open');
  await tapLabel($, env, 'Reels');
  await pause($, env, 3);
  step('4 reels: like');
  if (await maybeTapLabel($, env, 'Like')) await pause($, env);
  step('4 reels: comments');
  if (await maybeTapLabel($, env, 'Comment')) {
    await pause($, env, 2);
    await $.tester.binding.handlePopRoute();
    await pause($, env);
  }
  step('4 reels: unlike');
  if (await maybeTapLabel($, env, 'Unlike')) await pause($, env);
}

/// Reports the Reel on screen, blocks its account from the report, then
/// unblocks it in Settings.
Future<void> reportAndBlock(PatrolTester $, ReviewFlowEnv env) async {
  step('5 report: options');
  await backToTabs($, env);
  await tapLabel($, env, 'Reels');
  await pause($, env, 2);
  await tapLabel($, env, 'More options');
  await pause($, env);
  await tapText($, env, 'Report Post');
  await pause($, env);
  step('5 report: reason');
  await tapText($, env, 'Spam or scam');
  await pause($, env);
  await tapText($, env, 'Submit Report');
  await $('Report sent').waitUntilVisible();
  await pause($, env, 1.5);
  step('5 block: from the report');
  final block = find.textContaining(RegExp('^Block ')).hitTestable();
  if (need('block from the report', shown: await exists($, block))) {
    final name = (block.first.evaluate().first.widget as Text).data;
    // ignore: avoid_print, the host reads these lines.
    print('BLOCKING $name');
    await $(block.first).tap();
    await pause($, env);
    final confirm = find.text(name ?? '').hitTestable();
    await $(confirm.last).tap();
    await pause($, env, 1.5);
  }
  await maybeTapText($, env, 'Done', wait: const Duration(seconds: 2));
  await backToTabs($, env);
  await unblockAccounts($, env);
}

/// The photo consent sheet ("Use Your Photo"), which opens by itself on the
/// Measure tab and in Try On until it is answered: held on screen at a
/// reading pace so Apple sees what is asked, then Allow. When the Measure
/// portrait then asks which body to show, Woman and Continue. False when no
/// sheet showed within [wait].
Future<bool> allowPhotoConsent(
  PatrolTester $,
  ReviewFlowEnv env, {
  Duration wait = const Duration(seconds: 4),
}) async {
  if (!await exists($, find.text('Use Your Photo').hitTestable(), wait)) {
    return false;
  }
  step('consent: use your photo');
  await pause($, env, 4);
  await tapText($, env, 'Allow');
  await pause($, env);
  if (await exists($, find.text('Which Body Should We Show?').hitTestable())) {
    step('consent: which body');
    await pause($, env, 2);
    await tapText($, env, 'Woman');
    await tapText($, env, 'Continue');
    await pause($, env);
  }
  return true;
}

/// Measure: the tab, then the capture flow up to the live camera (camera
/// permission is a system prompt the owner taps), without taking a photo.
Future<void> measureWithCamera(PatrolTester $, ReviewFlowEnv env) async {
  step('6 measure: tab');
  await backToTabs($, env);
  await tapLabel($, env, 'Measure');
  await pause($, env, 3);
  // The photo consent opens over the tab before any way into the camera.
  await allowPhotoConsent($, env);
  step('6 measure: start capture');
  if (await maybeTapText($, env, 'Measure Again')) {
    // Measured before: a sheet offers the camera or typing them in.
    await maybeTapText($, env, 'Use your camera');
  } else if (await allowPhotoConsent($, env, wait: Duration.zero) &&
      await maybeTapText($, env, 'Measure Again')) {
    // The consent showed late, over the tab; the camera is behind it.
    await maybeTapText($, env, 'Use your camera');
  } else if (!await maybeTapText($, env, 'Measure Now')) {
    need('measure: a way into the camera', shown: false);
    await backToTabs($, env);
    return;
  }
  await pause($, env);
  // A first scan asks which measurement template to use.
  if (await maybeTapText(
    $,
    env,
    'Women\u2019s Measurements',
    wait: const Duration(seconds: 3),
  )) {
    await pause($, env);
  }
  step('6 measure: guide');
  for (var i = 0; i < 6; i++) {
    if (await maybeTapText(
      $,
      env,
      'Start Capture',
      wait: const Duration(seconds: 2),
    )) {
      break;
    }
    if (!await maybeTapText($, env, 'Next', wait: const Duration(seconds: 2))) {
      break;
    }
    await pause($, env);
  }
  step('6 measure: camera permission');
  owner('ALLOW_CAMERA');
  final shutter = find.bySemanticsLabel(RegExp('^Take Photo'));
  final live = await exists($, shutter, env.ownerWait);
  if (!live && env.mirrored) {
    // ignore: avoid_print, the host reads these lines.
    print('NOTE no live camera: iPhone Mirroring blocks the camera');
  } else if (need('measure: live camera', shown: live)) {
    step('6 measure: live camera');
    await pause($, env, 4);
  }
  owner('CAMERA_DONE');
  await backToTabs($, env);
}

/// Try On from a Reel, then Order This up to the request's last screen;
/// Submit Request is never tapped.
Future<void> tryOnAndOrder(PatrolTester $, ReviewFlowEnv env) async {
  step('7 try on');
  await backToTabs($, env);
  await tapLabel($, env, 'Reels');
  await pause($, env, 2);
  final pill = find.text('Try On').hitTestable();
  for (
    var i = 0;
    i < 8 && !await exists($, pill, const Duration(seconds: 2));
    i++
  ) {
    await scrollDown($, env, by: 700);
  }
  if (!need('try on', shown: pill.evaluate().isNotEmpty)) {
    await backToTabs($, env);
    return;
  }
  await tapText($, env, 'Try On');
  await pause($, env, 2);
  // The first Try On asks to use the shopper's photo before it renders.
  if (await allowPhotoConsent($, env, wait: const Duration(seconds: 6))) {
    await pause($, env, 2);
  }
  await pause($, env, 2);
  step('7 order this');
  final order = find.text('Order This');
  final orderShown = await exists($, order, const Duration(seconds: 8));
  if (orderShown) {
    // Below the picture on the photo layout: scroll it into view first.
    await $.tester.ensureVisible(order.first);
    await pause($, env);
    await $.tester.tap(order.first);
    await $.pump(const Duration(milliseconds: 400));
  }
  if (need('order this', shown: orderShown)) {
    await pause($, env, 2);
    for (var i = 0; i < 4; i++) {
      if (find.text('Submit Request').evaluate().isNotEmpty) break;
      if (!await maybeTapText($, env, 'Continue')) break;
      await pause($, env, 2);
    }
    step('7 order: stop before Submit Request');
    await pause($, env, 2);
  }
  await backToTabs($, env);
}

/// The whole recording, in the order Apple's request lists: launch, sign in,
/// the core flows, report and block, camera, ordering, account deletion,
/// sign out; then, with [ReviewFlowEnv.newEmail] (else the reserved sign-up
/// address the host driver handed over), register and delete a throwaway
/// account.
Future<void> runReviewFlow(PatrolTester $, ReviewFlowEnv env) async {
  await launchAndSignIn($, env);
  await browse($, env);
  await reportAndBlock($, env);
  await measureWithCamera($, env);
  await tryOnAndOrder($, env);
  step('8 delete: walk (review account kept)');
  await walkAccountDeletion(
    $,
    env,
    confirm: false,
    signedInAs: reviewEmail,
  );
  step('9 sign out');
  await signOut($, env);
  final newEmail = env.newEmail.isNotEmpty ? env.newEmail : _signUpEmail;
  if (newEmail.isEmpty) {
    step('done');
    failOnMissingScenes();
    return;
  }
  // The reserved sign-up address takes its fixed code (nothing is emailed to
  // it); without the code the owner types it on the phone.
  final fixed = newEmail == _signUpEmail && _signUpCode.isNotEmpty;
  step('10 register: new account');
  await signIn(
    $,
    env,
    email: newEmail,
    code: () =>
        fixed ? enterCode($, env, code: _signUpCode) : emailedCode($, env),
  );
  await firstSignInQuestions($, env);
  await pause($, env, 3);
  step('10 delete: new account');
  await walkAccountDeletion(
    $,
    env,
    confirm: true,
    signedInAs: newEmail,
  );
  step('done');
  failOnMissingScenes();
}
