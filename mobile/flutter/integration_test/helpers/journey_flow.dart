import 'dart:async';

import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/height_field.dart';
import 'package:apparule/src/core/ui/manual_measure_row.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/try_on_pill.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/feed/presentation/designer_row.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_screen.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_actions.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/orders/presentation/country_field.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol_finders/patrol_finders.dart';

import 'journey_host.dart';
import 'review_flow.dart';

/// Quick pacing: nobody watches this run.
const ReviewFlowEnv journeyEnv = ReviewFlowEnv(
  beat: Duration(milliseconds: 500),
  keyDelay: Duration(milliseconds: 20),
  codeWait: Duration(seconds: 60),
);

/// A step's own account of why it failed: fixed words, safe for a public log.
class JourneyFailure implements Exception {
  JourneyFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A step that had nothing to exercise: reported as such, never as passed.
class _NotTested implements Exception {
  _NotTested(this.reason);

  final String reason;
}

/// What the app says on screen when something went wrong. A failure quotes
/// only these, never the screen's own text.
const List<String> _appErrors = <String>[
  'That code is not right',
  'Too many tries',
  'We couldn’t confirm this is the Apparule app',
  'We can’t check this right now',
  'You’re offline',
  'This account has been disabled',
  'Something went wrong',
  'We couldn’t load this',
  'Couldn’t load your feed',
  'Couldn’t load this post',
  'Couldn’t load Discover',
  'This look could not be loaded',
  'Fitting is taking longer than usual',
  '3D try on isn’t ready yet',
];

/// Every step of the journey in order. A step that cannot reach its screen, or
/// whose screenshot cannot be taken, fails; the steps after it are not run,
/// except deleting what the run saved and signing out.
/// [signInConfigured] and [shoot] are the host's, so the steps can also run
/// without one; [shoot] answers why it took no screenshot, or null.
Future<void> runJourney(
  PatrolTester $, {
  required Future<bool> Function() signInConfigured,
  required Future<String?> Function(String name) shoot,
  required void Function(String step, String status, [String detail]) report,
}) async {
  final journey = _Journey($, signInConfigured, shoot, report);
  report(
    'camera measurement capture',
    'NOT TESTED',
    'a simulator has no camera; measurements are typed in',
  );
  report(
    '3D body drawing',
    'NOT TESTED',
    'only that the app received the fitted model',
  );
  report(
    'photo consent',
    'NOT TESTED',
    'the run answers Not Now, so no photo is sent anywhere',
  );
  report(
    'Submit Request',
    'NOT TESTED',
    'never tapped, so placing an order is not exercised',
  );
  report('Apple and Google sign-in', 'NOT TESTED');
  await journey.run();
}

class _Journey {
  _Journey(this.$, this._signInConfigured, this._shoot, this._report);

  final PatrolTester $;
  final Future<bool> Function() _signInConfigured;
  final Future<String?> Function(String name) _shoot;
  final void Function(String step, String status, [String detail]) _report;

  ReviewFlowEnv get env => journeyEnv;

  bool _signedIn = false;
  String? _failed;

  /// Set once the run may have saved a measurement set.
  bool _typed = false;

  /// The post whose try-on picture, if any, this run asked for.
  String? _pictureAsked;

  Future<void> run() async {
    await _step('onboarding', _onboarding);
    await _step('welcome', _welcome);
    await _step('sign in by email code', _signIn);
    await _step('home feed with pictures', _home);
    await _step('open a post', _openPost);
    await _step('search', _search);
    await _step('manual measurement entry', _measurements);
    await _step('start a try-on', _tryOn);
    await _step('order request, last screen', _order);
    await _cleanUp();
    if (_signedIn) {
      // Run even after a failed step, so no session is left behind.
      await _step('sign out', _signOut, always: true);
    } else {
      _report('sign out', 'NOT RUN', 'never signed in');
    }
    if (_failed != null) fail('The journey failed at "$_failed"');
  }

  /// Deletes what this run made, whatever happened to its steps.
  Future<void> _cleanUp() async {
    if (_typed || _pictureAsked != null) {
      // Leaving Try On stops it asking for the picture again.
      try {
        await _toTabs();
      } on Object {
        // The deletes need no particular screen.
      }
    }
    const set = 'delete the measurement set this run saved';
    if (_typed) {
      await _step(set, _deleteSet, always: true);
    } else {
      _report(set, 'NOT RUN', 'this run saved none');
    }
    const pictures = 'delete the try-on pictures this run asked for';
    if (_pictureAsked != null) {
      await _step(pictures, _deletePictures, always: true);
    } else {
      _report(pictures, 'NOT RUN', 'this run asked for none');
    }
  }

  Future<String> _deleteSet() async {
    // The run types a set only into an empty vault: a manual one is its own.
    Future<List<MeasurementSession>> mine() async => <MeasurementSession>[
      for (final saved in await _savedSets())
        if (saved.method == 'manual') saved,
    ];
    var found = await mine();
    if (found.isEmpty) {
      // A save that failed here may still be on its way.
      await pause($, env, 20);
      found = await mine();
    }
    if (found.isEmpty) return 'nothing had reached the vault';
    final actions = _container().read(vaultActionsProvider.notifier);
    for (final saved in found) {
      await actions
          .deleteSession(saved.id)
          .timeout(const Duration(seconds: 45));
    }
    if ((await mine()).isNotEmpty) {
      throw JourneyFailure('the measurement set is still in the vault');
    }
    return 'deleted, the way the app deletes one';
  }

  Future<String> _deletePictures() async {
    final repository = _container().read(tryOnRepositoryProvider);
    final postId = _pictureAsked!;
    await repository.deleteRender(postId).timeout(const Duration(seconds: 45));
    final look = await repository
        .look(postId)
        .timeout(const Duration(seconds: 45));
    if (look.render != null) {
      throw JourneyFailure('a try-on picture is still stored');
    }
    return '';
  }

  Future<void> _take(String name) async {
    final why = await _shoot(name);
    if (why != null) throw JourneyFailure('the screenshot $name $why');
  }

  Future<void> _step(
    String name,
    Future<String> Function() body, {
    bool always = false,
  }) async {
    if (_failed != null && !always) {
      _report(name, 'NOT RUN', 'after "$_failed" failed');
      return;
    }
    step(name);
    try {
      _report(name, 'PASS', await body());
    } on _NotTested catch (skipped) {
      _report(name, 'NOT TESTED', skipped.reason);
    } on Object catch (error, stack) {
      _failed ??= name;
      _report(name, 'FAIL', _why(error, stack));
      final shot = 'failed-${name.replaceAll(RegExp('[^a-z0-9]+'), '-')}';
      final why = await _shoot(shot);
      if (why != null) _report(shot, 'NOT TESTED', 'the screenshot $why');
    }
  }

  /// Never the error's own dump: a widget dump can carry what was typed.
  String _why(Object error, StackTrace stack) {
    final what = switch (error) {
      JourneyFailure(:final message) => message,
      TimeoutException() => redacted(error.toString().split('\n').first),
      Error() => _fault(error, stack),
      _ => 'unexpected ${error.runtimeType}',
    };
    final seen = <String>[
      for (final message in _appErrors)
        if (find.textContaining(message).evaluate().isNotEmpty) message,
    ];
    return seen.isEmpty ? what : '$what (the app says: ${seen.join('; ')})';
  }

  /// A programming error in a step: its message as far as the first widget
  /// list or typed value, and the line of this file it came from.
  String _fault(Error error, StackTrace stack) {
    final said = switch (error) {
      StateError(:final message) => message,
      // An argument error prints the argument it was given.
      ArgumentError(:final message) => '$message',
      _ => '$error',
    };
    final line = redacted(
      said.split(RegExp(r'\n|\[|TextEditingValue|┤')).first,
    ).trim();
    final frame = RegExp(r'journey_flow\.dart:\d+').firstMatch('$stack');
    return 'unexpected ${error.runtimeType}: '
        '${line.length > 160 ? line.substring(0, 160) : line}'
        '${frame == null ? '' : ' (${frame[0]})'}';
  }

  Future<void> _until(
    String what,
    bool Function() reached, [
    Duration wait = const Duration(seconds: 45),
  ]) async {
    final watch = Stopwatch()..start();
    while (true) {
      await $.tester.pump(const Duration(milliseconds: 200));
      if (reached()) return;
      if (watch.elapsed > wait) {
        throw JourneyFailure('not reached in ${wait.inSeconds} s: $what');
      }
    }
  }

  bool _shown(Finder finder) => finder.evaluate().isNotEmpty;

  /// The app's providers, read from outside any one screen.
  ProviderContainer _container() => ProviderScope.containerOf(
    $.tester.element(find.byType(Navigator).first),
    listen: false,
  );

  Future<T> _read<T>(ProviderListenable<Future<T>> what) async {
    final subscription = _container().listen(what, (_, _) {});
    try {
      return await subscription.read().timeout(const Duration(seconds: 45));
    } finally {
      subscription.close();
    }
  }

  /// The saved measurement sets, as the server has them now.
  Future<List<MeasurementSession>> _savedSets() {
    _container().invalidate(vaultViewModelProvider);
    return _read(vaultViewModelProvider.future);
  }

  /// Not Now to the photo question, if it is asked: the run never agrees to a
  /// photo going to the try-on provider.
  Future<void> _declinePhoto([
    Duration wait = const Duration(seconds: 4),
  ]) async {
    if (!await exists($, find.text('Use Your Photo').hitTestable(), wait)) {
      return;
    }
    await tapText($, env, 'Not Now');
    await pause($, env);
  }

  Future<void> _tap(Finder finder, String what) async {
    await _until(what, () => _shown(finder));
    await $.tester.ensureVisible(finder.first);
    await pause($, env);
    await $.tester.tap(finder.first);
    await $.tester.pump(const Duration(milliseconds: 400));
  }

  /// Scrolls [list] until [target] is on screen: what a lazy list has off
  /// screen is in no finder.
  Future<void> _scrollTo(Finder list, Finder target, String what) async {
    for (var i = 0; i < 30 && !_shown(target); i++) {
      await $.tester.drag(list, const Offset(0, -200));
      await pause($, env);
    }
    if (!_shown(target)) throw JourneyFailure('$what is not on the screen');
  }

  /// A tab bar button. The label alone is not enough: the profile has its own
  /// Reels tab above the bar.
  Finder _tabButton(String label) => find
      .descendant(
        of: find.byType(AppTabBar),
        matching: find.bySemanticsLabel(label),
      )
      .hitTestable();

  /// Back to the tab bar, by a screen's own Back where it has one: the vault
  /// opened after a save has nothing under it to pop to.
  Future<void> _toTabs() async {
    final tabs = _tabButton('Reels');
    final back = find.bySemanticsLabel('Back').hitTestable();
    for (var i = 0; i < 8; i++) {
      if (await exists($, tabs, const Duration(seconds: 1))) return;
      if (_shown(back)) {
        await $.tester.tap(back.first);
      } else {
        await $.tester.binding.handlePopRoute();
      }
      await pause($, env);
    }
    throw JourneyFailure('no way back to the tab bar');
  }

  Future<void> _tab(String label) async {
    await _toTabs();
    await _tap(_tabButton(label), 'the $label tab');
  }

  Future<String> _onboarding() async {
    await _until('onboarding', () => _shown(find.text('Next')));
    await _take('01-onboarding');
    await skipOnboarding($, env);
    return '';
  }

  Future<String> _welcome() async {
    await _until(
      'the welcome screen',
      () =>
          _shown(find.byType(SignInScreen)) &&
          _shown(find.text('Continue')) &&
          _shown(find.byType(EditableText)),
    );
    await _take('02-welcome');
    return '';
  }

  /// The one step that knows how the account signs in.
  Future<String> _signIn() async {
    if (!await _signInConfigured()) {
      throw JourneyFailure(
        'sign-in is not configured: the JOURNEY_SIGNIN_EMAIL and '
        'JOURNEY_SIGNIN_CODE secrets of the MobileJourney environment are '
        'empty',
      );
    }
    await waitForReviewAccount($);
    await signIn(
      $,
      env,
      email: reviewEmail,
      code: () => reviewCode($, env),
    );
    _signedIn = true;
    // Asked of a new account only.
    await firstSignInQuestions($, env);
    await _until(
      'the tab bar after sign-in',
      () => _shown(_tabButton('Reels')),
    );
    await _take('03-signed-in');
    return '';
  }

  Finder _feedCards() => find.descendant(
    of: find.byType(HomeScreen),
    matching: find.byType(PostFeedCard),
  );

  Future<String> _home() async {
    await _tab('Home');
    // An account that follows no one has an empty Following feed.
    await tapText($, env, 'For You');
    await _until(
      'a For You picture decoded from the network',
      () => _feedCards().evaluate().any((e) => _picture(e) != null),
      const Duration(seconds: 60),
    );
    await pause($, env, 2);
    await _take('04-home');
    return 'a feed picture loaded from the network and was decoded';
  }

  Future<String> _openPost() async {
    final viewer = await _read(
      signedInViewerProvider.future,
    );
    Element? card;
    for (var i = 0; i < 10 && card == null; i++) {
      for (final element in _feedCards().evaluate()) {
        final widget = element.widget as PostFeedCard;
        if (widget.ad == null &&
            !widget.post.reel &&
            !viewer.owns(widget.post.designer.username) &&
            _picture(element) != null) {
          card = element;
          break;
        }
      }
      if (card == null) await scrollDown($, env);
    }
    if (card == null) {
      throw JourneyFailure('For You has no picture post by another account');
    }
    final post = (card.widget as PostFeedCard).post;
    _designer = post.designer.username;
    final picture = _picture(card)!;
    await Scrollable.ensureVisible(picture, alignment: 0.5);
    await pause($, env);
    await $.tester.tapAt(_centre(picture));
    final detail = find.byWidgetPredicate(
      (w) => w is PostDetailScreen && w.postId == post.id,
    );
    await _until(
      'the post, with its picture decoded',
      () =>
          _shown(find.descendant(of: detail, matching: find.text('Post'))) &&
          find
              .descendant(of: detail, matching: find.byType(PostFeedCard))
              .evaluate()
              .any((e) => _picture(e) != null),
    );
    await _take('05-post');
    return '';
  }

  String _designer = '';

  Future<String> _search() async {
    await _tab('Discover');
    final field = find.descendant(
      of: find.byType(ExploreScreen),
      matching: find.byType(EditableText),
    );
    await _until('the Discover search field', () => _shown(field));
    await typeSlowly($, env, field, _designer);
    FocusManager.instance.primaryFocus?.unfocus();
    await pause($, env, 2);
    await _tap(
      find.descendant(
        of: find.byType(ChipRow),
        matching: find.text('Designers'),
      ),
      'the Designers filter',
    );
    await _until(
      "the opened post's designer in the search results",
      () => _shown(
        find.byWidgetPredicate(
          (w) => w is DesignerRow && w.designer.username == _designer,
        ),
      ),
    );
    await pause($, env, 2);
    await _take('06-search');
    return "found the opened post's designer";
  }

  /// Try On and ordering need one saved measurement set. The run types one
  /// only when the account has none, and deletes it afterwards.
  Future<String> _measurements() async {
    await _tab('Measure');
    await _declinePhoto();
    final tab = find.byType(MeasureTabScreen);
    await _until('the Measure tab', () => _shown(tab));
    if ((await _savedSets()).isNotEmpty) {
      await pause($, env, 2);
      await _take('07-measurements');
      throw _NotTested(
        'a set was already saved on the account, so none was typed',
      );
    }

    await tapText($, env, 'Measure Now');
    await tapText($, env, 'Enter manually');
    final screen = find.byType(ManualEntryScreen);
    final height = find.descendant(
      of: find.byType(HeightField),
      matching: find.byType(EditableText),
    );
    final chooser = find.text('Women’s Measurements');
    await _until(
      'manual entry',
      () => _shown(screen) && (_shown(height) || _shown(chooser)),
    );
    if (!_shown(height)) await tapText($, env, 'Women’s Measurements');
    await _until('the height field', () => _shown(height));
    // Feet and inches, or one box of centimetres.
    final boxes = height.evaluate().length;
    for (var i = 0; i < boxes; i++) {
      await typeSlowly($, env, height.at(i), boxes == 1 ? '168' : '56'[i]);
    }
    final values = await _typeRows(screen);
    FocusManager.instance.primaryFocus?.unfocus();
    final save = find.byWidgetPredicate(
      (w) =>
          (w is AppTopBarAction && w.label == 'Save to Vault') ||
          (w is Button && w.label == 'Save to Vault'),
    );
    // On Android the top bar scrolls away with the list: bring it back.
    for (var i = 0; i < 15 && !_shown(save.hitTestable()); i++) {
      await $.tester.drag(values, const Offset(0, 500));
      await pause($, env);
    }
    // From here a set may exist that the run has to delete.
    _typed = true;
    await _tap(save.hitTestable(), 'Save to Vault');
    await _until('the save to finish', () => !_shown(screen));
    if ((await _savedSets()).isEmpty) {
      throw JourneyFailure('the saved set is not in the vault');
    }
    await pause($, env, 2);
    await _take('07-measurements');
    return 'typed in by hand and saved to the account';
  }

  /// Types the middle of each row's range, in the unit the row shows, into
  /// every row of the chosen template; returns the list they are in. The
  /// list builds only what is near the screen, so the rows are scrolled to
  /// one by one.
  Future<Finder> _typeRows(Finder screen) async {
    final template = await _read(manualTemplateProvider.future);
    if (template == null) throw JourneyFailure('no measurement template');
    final list = find
        .descendant(of: screen, matching: find.byType(Scrollable))
        .first;
    final specs = kManualTemplates[template]!;
    for (final spec in specs) {
      final row = find.byWidgetPredicate(
        (w) => w is ManualMeasureRow && w.name == spec.name,
      );
      await _scrollTo(list, row, 'a manual entry row');
      final unit = $.tester.widget<ManualMeasureRow>(row).unit;
      final middle = (spec.min + spec.max) / 2;
      final shown = unit == MeasureUnit.inch ? middle / 2.54 : middle;
      final box = find.descendant(
        of: row,
        matching: find.byType(EditableText),
      );
      await $.tester.ensureVisible(box);
      await $.tester.pump(const Duration(milliseconds: 200));
      final typed = await typeSlowly($, env, box, shown.toStringAsFixed(1));
      typed.performAction(TextInputAction.done);
      await $.tester.pump(const Duration(milliseconds: 200));
    }
    final entry = ProviderScope.containerOf(
      $.tester.element(screen),
      listen: false,
    ).read(manualEntryViewModelProvider);
    if (entry.valuesCm.length != specs.length || !entry.canSave) {
      throw JourneyFailure('manual entry did not take every measurement');
    }
    return list;
  }

  Future<String> _tryOn() async {
    final viewer = await _read(signedInViewerProvider.future);
    // A Reel draws Try On as a pill, a feed post as an icon. A customer
    // orders another account's look, so an own post's icon is passed over.
    final offer = find.byElementPredicate((element) {
      final widget = element.widget;
      if (widget is TryOnPill) return true;
      if (widget is! AppTapArea || widget.semanticLabel != 'Try on') {
        return false;
      }
      final card = element.findAncestorWidgetOfExactType<PostFeedCard>();
      return card != null && !viewer.owns(card.post.designer.username);
    }).hitTestable();
    Future<bool> search(int tries, Future<void> Function() further) async {
      for (var i = 0; i < tries; i++) {
        if (await exists($, offer, const Duration(seconds: 2))) return true;
        await further();
      }
      return false;
    }

    await _tab('Reels');
    var found = await search(8, () => scrollDown($, env, by: 700));
    if (!found) {
      await _tab('Home');
      await tapText($, env, 'For You');
      // Short drags: a long fling can carry a card's icons past the screen.
      final feed = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      found = await search(24, () async {
        await $.tester.drag(feed, const Offset(0, -300));
        await pause($, env);
      });
    }
    if (!found) {
      throw JourneyFailure('no Reel or For You post offers Try On');
    }
    await pause($, env, 2);
    await $.tester.tap(offer.first);
    await $.tester.pump(const Duration(milliseconds: 400));

    final screen = find.byType(TryOnScreen);
    await _until('the Try On screen', () => _shown(screen));
    final postId = $.tester.widget<TryOnScreen>(screen).postId;
    final container = _container();
    final provider = tryOnViewModelProvider(postId);
    final watch = Stopwatch()..start();
    var lookRead = false;
    var retried = false;
    late TryOnState state;
    Future<void> look() async {
      await $.tester.pump(const Duration(milliseconds: 500));
      // An account never asked about its photo is asked here.
      await _declinePhoto(Duration.zero);
      state = container.read(provider);
      // The look as first read says what was stored before this run.
      if (!lookRead && state.look != null) {
        lookRead = true;
        if (state.look!.render == null) _pictureAsked = postId;
      }
    }

    // The 3D claim: only a fitted body counts.
    while (true) {
      await look();
      if (state.phase == TryOnPhase.ready) break;
      if (state.phase == TryOnPhase.notReady ||
          state.phase == TryOnPhase.noMeasurements) {
        throw JourneyFailure('try-on stopped at ${state.phase.name}');
      }
      final failed = state.phase == TryOnPhase.failed;
      // The app gives up on a fit after 240 s; this bounds anything longer.
      if (failed || watch.elapsed > const Duration(minutes: 5)) {
        if (retried) {
          throw JourneyFailure(
            'no 3D fit after two tries (phase ${state.phase.name})',
          );
        }
        retried = true;
        watch.reset();
        // What the screen's Try Again does.
        container.read(provider.notifier).reload();
        await $.tester.pump(const Duration(milliseconds: 500));
      }
    }

    // The picture claim: only an image from the network, decoded and drawn.
    bool drawn() =>
        state.photo == TryOnPhotoPhase.ready &&
        _picture($.tester.element(screen), under: TryOnPhotoStage) != null;
    Future<void> settle() async {
      final wait = Stopwatch()..start();
      do {
        await look();
      } while (!drawn() &&
          (state.photo == TryOnPhotoPhase.ready ||
              state.photo == TryOnPhotoPhase.rendering) &&
          wait.elapsed < const Duration(seconds: 60));
    }

    await settle();
    if (state.photo == TryOnPhotoPhase.failed) {
      // What the picture's own Try Again does; it could not be made or loaded.
      container.read(provider.notifier).retryPhoto();
      await settle();
      if (state.photo == TryOnPhotoPhase.failed) {
        throw JourneyFailure('the try-on picture failed twice');
      }
    }
    final picture = drawn();
    if (!picture && state.photo == TryOnPhotoPhase.ready) {
      throw JourneyFailure('a try-on picture was ready but never loaded');
    }
    await pause($, env, 2);
    await _take('08-try-on');
    final fit = retried
        ? 'the fitted 3D model arrived on the second try'
        : 'the fitted 3D model arrived';
    if (!picture) {
      _report(
        'photo-realistic try-on picture',
        'NOT TESTED',
        'none was drawn (${state.photo.name})',
      );
      return fit;
    }
    return '$fit, and the picture loaded and was decoded';
  }

  Future<String> _order() async {
    await _tap(
      find.descendant(
        of: find.byType(TryOnScreen),
        matching: find.text('Order This'),
      ),
      'Order This',
    );
    final stepper = find.byType(RequestStepperScreen);
    Finder inStepper(Finder matching) =>
        find.descendant(of: stepper, matching: matching);
    // One tap per step and never a retry: Submit Request takes the place
    // Continue had.
    final next = inStepper(find.text('Continue'));
    await _until(
      'the measurement step',
      () => _shown(inStepper(find.text('Pick a Measurement Snapshot'))),
    );
    await _tap(next, 'Continue on the measurement step');

    Finder boxOf(String label) => inStepper(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is AppTextField && w.label == label,
        ),
        matching: find.byType(EditableText),
      ),
    );
    await _until(
      'the delivery step',
      () => !_shown(inStepper(find.text('Pick a Measurement Snapshot'))),
    );
    await pause($, env);
    // The address is below the choices: on an iPhone, below the screen.
    final form = inStepper(find.byType(Scrollable)).first;
    const delivery = <String, String>{
      'Recipient Name': 'Journey Test',
      'Address Line 1': '1 Test Street',
      'City': 'Lagos',
      'State': 'Lagos',
      'Phone': '+2348000000000',
    };
    for (final MapEntry(:key, :value) in delivery.entries) {
      await _scrollTo(form, boxOf(key), 'the $key field');
      await $.tester.ensureVisible(boxOf(key));
      final box = $.tester.widget<EditableText>(boxOf(key));
      if (box.controller.text.trim().isEmpty) {
        await typeSlowly($, env, boxOf(key), value);
      }
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await pause($, env);
    final country = inStepper(find.byType(CountryField));
    await _until('the country field', () => _shown(country));
    if ($.tester.widget<CountryField>(country).controller.text.trim().isEmpty) {
      await _tap(country, 'the country field');
      final query = find.descendant(
        of: find.byType(SearchField),
        matching: find.byType(EditableText),
      );
      await _until('the country list', () => _shown(query));
      await typeSlowly($, env, query, 'Nigeria');
      await pause($, env);
      await $.tester.tap(find.text('Nigeria').hitTestable().last);
      await pause($, env, 2);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await pause($, env, 2);
    await _tap(next, 'Continue on the delivery step');

    await _until(
      'the review step with Submit Request',
      () =>
          _shown(inStepper(find.text('Review Your Request'))) &&
          _shown(inStepper(find.text('Submit Request'))),
    );
    await pause($, env, 2);
    await _take('09-order-review');
    return 'reached Submit Request, which is not tapped';
  }

  Future<String> _signOut() async {
    await _toTabs();
    await signOut($, env);
    await _until(
      'the welcome screen after Log Out',
      () =>
          _shown(find.byType(SignInScreen)) && !_shown(find.byType(AppTabBar)),
    );
    _signedIn = false;
    await _take('10-signed-out');
    return '';
  }
}

bool _remote(ImageProvider<Object> provider) {
  final source = provider is ResizeImage ? provider.imageProvider : provider;
  return source is NetworkImage ||
      source is CachedNetworkImageProvider ||
      source is FallbackImage;
}

/// The element of a picture under [scope] that came from the network, has been
/// decoded and is on the screen; null when there is none. Only what [under]
/// draws counts (a post's media, never an avatar); neither does a widget
/// waiting for its bytes, a failed one or a bundled asset.
Element? _picture(Element scope, {Type under = PostCarousel}) {
  Element? found;
  bool decoded(Element element) {
    final widget = element.widget;
    if (widget is RawImage && (widget.image?.width ?? 0) > 1) return true;
    var any = false;
    element.visitChildren((child) => any = any || decoded(child));
    return any;
  }

  void visit(Element element, {required bool media}) {
    if (found != null) return;
    final widget = element.widget;
    if (media && widget is Image && _remote(widget.image) && decoded(element)) {
      final box = element.renderObject;
      final view = View.of(element);
      final screen = view.physicalSize / view.devicePixelRatio;
      if (box is RenderBox &&
          box.hasSize &&
          (box.localToGlobal(Offset.zero) & box.size).overlaps(
            Offset.zero & screen,
          )) {
        found = element;
        return;
      }
    }
    element.visitChildren(
      (child) => visit(child, media: media || widget.runtimeType == under),
    );
  }

  visit(scope, media: false);
  return found;
}

Offset _centre(Element element) {
  final box = element.renderObject! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}
