import 'dart:async';

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/money_input.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/user_row.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/underline_select.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/presentation/your_body_stage.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/profile/presentation/profile_parts.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:flutter/widgets.dart' show ClipRRect;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, ListView, SingleChildScrollView, SizedBox;
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// The C84 lock of the You pages (profile, follow lists, settings, the
/// vault, earnings, designer onboarding and ads): at every iPad size each
/// page's chrome (its bars, and the picture of a form page) runs from the
/// rail to the window's right edge within the page margin, never a phone
/// column with bands either side; the pages whose content fills the window
/// also leave no blank band ([expectWholeScreen]); and every page lays out
/// at 2x text with no exception. Phones keep the phone layout. The real
/// faces are loaded, so a band is measured on the glyphs the device draws
/// (the test font's square em fills a row and hid real bands).
class YouPage {
  const YouPage(
    this.name,
    this.path, {
    this.designer = false,
    this.filled = true,
    this.before,
    this.ads,
    this.vault,
    this.overrides = const <Override>[],
    this.popover = false,
    this.rows = true,
    this.state,
    this.pictured = false,
    this.onPhone = true,
    this.stream = false,
  });

  /// A state page that stands beside its picture ([YouStatePicture]).
  final bool pictured;

  /// The page shows a picker beside its field ([Sheet.showAnchored]): a
  /// popover at the picker's own width, its Done and ticks in it.
  final bool popover;

  /// The inner blank band check of [expectWholeScreen]: off only where the
  /// Figma master ends the page above blank ground.
  final bool rows;

  /// What a Loading, Empty or Error page must draw: the state's finder.
  final Finder Function()? state;

  /// Checked on the phone too; the campaign steps reach their controls by
  /// the iPad page's taps, and the phone steps keep their own tests.
  final bool onPhone;

  /// A stream read in order (C121): one centred column, so each side may be
  /// blank by what the column leaves of the region.
  final bool stream;

  final List<Override> overrides;

  final String name;
  final String path;
  final bool designer;

  /// The content reaches both margins (lists, forms, panes); centred
  /// states and sparse grids only check their chrome.
  final bool filled;
  final Future<void> Function(WidgetTester tester)? before;
  final AdsRepositoryFake? Function()? ads;
  final MeasurementRepositoryFake? Function()? vault;
}

const List<({String name, Size size})> _sizes = <({String name, Size size})>[
  (name: '744x1133', size: Size(744, 1133)),
  (name: '1133x744', size: Size(1133, 744)),
  (name: '820x1180', size: Size(820, 1180)),
  (name: '1180x820', size: Size(1180, 820)),
  (name: '1024x1366', size: Size(1024, 1366)),
  (name: '1366x1024', size: Size(1366, 1024)),
];

Future<void> Function(WidgetTester) _tap(List<String> labels) =>
    (tester) async {
      for (final label in labels) {
        final found = find.text(label);
        // A long list builds its rows as they scroll in (large text).
        for (var i = 0; i < 8 && found.evaluate().isEmpty; i++) {
          await tester.drag(find.byType(ListView).last, const Offset(0, -300));
          await tester.pumpAndSettle();
        }
        expect(found, findsWidgets, reason: 'no "$label" to tap');
        await tester.ensureVisible(found.last);
        await tester.pumpAndSettle();
        await tester.tap(found.last);
        await tester.pumpAndSettle();
      }
    };

/// New Campaign up to step [step] (2 Audience, 3 Budget and Dates, 4 Review
/// and Pay): a post chosen, a budget typed.
Future<void> Function(WidgetTester) _campaignStep(int step) => (tester) async {
  await tester.tap(find.byType(ReelGridTile).first);
  await tester.pumpAndSettle();
  for (var i = 1; i < step; i++) {
    final money = find.byType(MoneyInput);
    if (money.evaluate().isNotEmpty) {
      await tester.enterText(
        find.descendant(of: money, matching: find.byType(EditableText)).first,
        '12000',
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    }
    await tester.ensureVisible(find.text('Continue').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
  }
  expect(
    find.textContaining('Step $step of 4'),
    findsOneWidget,
    reason: 'New Campaign did not reach step $step',
  );
};

/// The Budget and Dates step with [label]'s picker open.
Future<void> Function(WidgetTester) _picker(String label) => (tester) async {
  await _campaignStep(3)(tester);
  final select = find.widgetWithText(UnderlineSelect, label);
  await tester.ensureVisible(select.first);
  await tester.pumpAndSettle();
  await tester.tap(select.first);
  await tester.pumpAndSettle();
};

Future<void> _boost(WidgetTester tester) async {
  unawaited(
    showBoostSheet(
      tester.element(find.byType(AppShell)),
      postId: 'post-adaora-ivory-mermaid',
    ),
  );
  await tester.pumpAndSettle();
  expect(find.text('Boost Post'), findsWidgets);
}

class _ProfileMode extends ProfileViewModel {
  _ProfileMode(this.mode);

  /// loading, empty or error.
  final String mode;

  @override
  Future<OwnProfileState?> build() async {
    if (mode == 'loading') return Completer<OwnProfileState?>().future;
    if (mode == 'error') throw StateError('offline');
    final own = await super.build();
    return own?.copyWith(looks: const <Post>[]);
  }
}

class _NoCampaigns extends AdsRepositoryFake {
  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) async =>
      <Campaign>[];
}

class _FailingCampaigns extends AdsRepositoryFake {
  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) =>
      Future<List<Campaign>>.error(StateError('offline'));
}

class _NoReceipts extends AdsRepositoryFake {
  @override
  Future<List<Receipt>> receipts() async => <Receipt>[];
}

class _FailingReceipts extends AdsRepositoryFake {
  @override
  Future<List<Receipt>> receipts() =>
      Future<List<Receipt>>.error(StateError('offline'));
}

class _EmptyVault extends MeasurementRepositoryFake {
  @override
  Future<List<MeasurementSession>> vaultSessions() async =>
      <MeasurementSession>[];
}

final List<YouPage> youPages = <YouPage>[
  const YouPage('own profile', '/profile', filled: false),
  for (final label in <String>[
    'Start Date',
    'End Date',
    'Start Time',
    'Currency',
  ])
    YouPage(
      'ads new ${label.toLowerCase()} picker',
      '/ads/new',
      designer: true,
      filled: false,
      popover: true,
      onPhone: false,
      before: _picker(label),
    ),
  for (final (mode, state, pictured) in <(String, Finder Function(), bool)>[
    // The tabs row stays while loading: its skeleton in one column, the
    // real tabs over the tile skeleton when the panes stand side by side.
    (
      'loading',
      () => find.byWidgetPredicate(
        (w) => w is ProfileTabsSkeleton || w is ProfileTabs,
      ),
      false,
    ),
    // A shopper's Looks tab lists saved looks, so its empty state is the
    // saved one; a designer's is No looks yet.
    ('empty', () => find.byType(EmptyState), false),
    ('error', () => find.text('Retry'), true),
  ])
    YouPage(
      'own profile $mode',
      '/profile',
      filled: false,
      state: state,
      pictured: pictured,
      overrides: <Override>[
        profileViewModelProvider.overrideWith(() => _ProfileMode(mode)),
      ],
    ),
  const YouPage('boost post', '/profile', designer: true, before: _boost),
  const YouPage('designer own profile', '/profile', designer: true),
  const YouPage('edit profile', '/profile/edit'),
  const YouPage('public profile', '/profile/iyabo.asooke', filled: false),
  // A centred card over the dimmed profile, checked by its own test.
  const YouPage('followers', '/profile/iyabo.asooke/followers', filled: false),
  const YouPage('following', '/profile/iyabo.asooke/following', filled: false),
  const YouPage('settings', '/settings'),
  const YouPage('notification settings', '/settings/notifications'),
  const YouPage('privacy settings', '/settings/privacy'),
  const YouPage('account and data', '/settings/account'),
  YouPage(
    'delete account',
    '/settings/account',
    before: _tap(<String>['Delete Account']),
  ),
  YouPage(
    'delete confirm',
    '/settings/account',
    before: _tap(<String>['Delete Account', 'Delete My Account']),
  ),
  const YouPage('appearance', '/settings/appearance'),
  const YouPage('help', '/settings/help'),
  const YouPage('vault', '/vault'),
  YouPage(
    'empty vault',
    '/vault',
    filled: false,
    vault: _EmptyVault.new,
    state: () => find.text('No measurements yet'),
    pictured: true,
  ),
  const YouPage('earnings', '/earnings', designer: true),
  const YouPage('designer onboarding', '/designer/onboarding'),
  const YouPage(
    'payout account',
    '/designer/onboarding/payout',
    designer: true,
  ),
  const YouPage('ads manager', '/ads', designer: true, stream: true),
  YouPage(
    'ads empty',
    '/ads',
    designer: true,
    filled: false,
    ads: _NoCampaigns.new,
    state: () => find.text('No campaigns yet'),
    pictured: true,
  ),
  YouPage(
    'ads error',
    '/ads',
    designer: true,
    filled: false,
    ads: _FailingCampaigns.new,
    state: () => find.text('Retry'),
    pictured: true,
  ),
  YouPage(
    'ad receipts empty',
    '/ads/receipts',
    designer: true,
    filled: false,
    ads: _NoReceipts.new,
    state: () => find.byType(EmptyStateBody),
    pictured: true,
  ),
  YouPage(
    'ad receipts error',
    '/ads/receipts',
    designer: true,
    filled: false,
    ads: _FailingReceipts.new,
    state: () => find.text('Could not load your receipts'),
    pictured: true,
  ),
  const YouPage('new campaign', '/ads/new', designer: true),
  for (final (step, name) in <(int, String)>[
    (2, 'audience'),
    (3, 'budget and dates'),
    (4, 'review and pay'),
  ])
    YouPage(
      'new campaign $name',
      '/ads/new',
      designer: true,
      onPhone: false,
      before: _campaignStep(step),
    ),
  const YouPage('ad receipts', '/ads/receipts', designer: true),
  const YouPage('campaign detail', '/ads/cmp-adaora-mermaid', designer: true),
  const YouPage(
    'campaign review',
    '/ads/cmp-adaora-slip/review',
    designer: true,
  ),
  const YouPage('edit ad', '/ads/cmp-adaora-mermaid/edit', designer: true),
  const YouPage(
    'campaign payment',
    '/ads/cmp-adaora-mermaid/pay',
    designer: true,
  ),
  const YouPage('end campaign', '/ads/cmp-adaora-mermaid/end', designer: true),
  const YouPage(
    'add budget',
    '/ads/cmp-adaora-mermaid/add-budget',
    designer: true,
  ),
];

Future<void> _open(
  WidgetTester tester,
  YouPage page,
  Size size, {
  double textScale = 1,
}) async {
  useWindow(tester, size, textScale: textScale);
  final persona = page.designer
      ? ViewerPersona.designer
      : ViewerPersona.shopper;
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    viewerPersona: persona,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
    adsRepository:
        page.ads?.call() ?? AdsRepositoryFake(viewer: persona.username),
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    measurementRepository: page.vault?.call(),
    overrides: page.overrides,
  );
  routerOf(tester).go(page.path);
  await tester.pumpAndSettle();
  await page.before?.call(tester);
}

/// The chrome of the page: every bar on screen and the picture of a form
/// page, as one span from its leftmost to its rightmost edge.
({double left, double right}) _chromeSpan(WidgetTester tester) {
  var left = double.infinity;
  var right = -double.infinity;
  final boxes = <Finder>[
    find.byType(AppHeader),
    find.byKey(AdaptiveFormPage.mediaKey),
    find.byKey(YouMediaScaffold.mediaKey),
    find.byType(ProfileTabs),
  ];
  for (final finder in boxes) {
    for (final element in finder.evaluate()) {
      final box = element.renderObject;
      if (box is! RenderBox || !box.hasSize || box.size.isEmpty) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.left < left) left = rect.left;
      if (rect.right > right) right = rect.right;
    }
  }
  return (left: left, right: right);
}

/// No exception was thrown while the page laid out; the reason carries the
/// whole report (the overflowing widget and where it was built).
void _expectNoError(WidgetTester tester, String name) {
  final error = tester.takeException();
  expect(error, isNull, reason: '$name: $error');
}

/// The widest a button may be on an iPad page: the phone's full-width
/// button (343 at 375) and a little; a button stretched across a pane or a
/// region is the phone page lifted (C84).
const double _buttonMax = 360;

void _expectDesignedButtons(WidgetTester tester, String name) {
  // A form page's actions span its form pane, as the phone step does; its
  // own lock owns them (AdaptiveFormPage).
  final formButtons = find
      .descendant(
        of: find.byType(AdaptiveFormPage),
        matching: find.byType(Button),
      )
      .evaluate()
      .toSet();
  for (final element in find.byType(Button).evaluate()) {
    if (formButtons.contains(element)) continue;
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize) continue;
    final label = (element.widget as Button).label;
    expect(
      box.size.width,
      lessThanOrEqualTo(_buttonMax),
      reason: '$name: "$label" is ${box.size.width} px wide',
    );
  }
}

/// A state page draws its state; one that stands beside its picture on an
/// iPad window gives the picture at least a third of the region, never a
/// phone-size message alone in it (C84).
void _expectStatePicture(WidgetTester tester, YouPage page) {
  expect(page.state!(), findsWidgets, reason: '${page.name}: its state');
  if (!page.pictured) return;
  final picture = find.byKey(YouStatePicture.pictureKey);
  expect(picture, findsOneWidget, reason: '${page.name}: the state picture');
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final region = (window.width - _railRight(tester)) * window.height;
  final rect = tester.getRect(picture);
  expect(
    rect.width * rect.height,
    greaterThanOrEqualTo(region / 3),
    reason: '${page.name}: the picture is ${rect.size}',
  );
}

/// A picker opens beside its field, at the picker's own width: never a card
/// centred over a dimmed window, its Done stretched or a tick far from its
/// label (C84).
void _expectPopover(WidgetTester tester, String name) {
  final done = find.text('Done');
  final ticks = find.byIcon(AppIcons.check);
  final parts = <Finder>[
    if (done.evaluate().isNotEmpty) done,
    if (ticks.evaluate().isNotEmpty) ticks,
  ];
  expect(parts, isNotEmpty, reason: '$name: the picker is open');
  for (final part in parts) {
    final scope = find.ancestor(
      of: part.last,
      matching: find.byType(SingleChildScrollView),
    );
    final rect = tester.getRect(scope.first);
    expect(
      rect.width,
      lessThanOrEqualTo(Sheet.popoverWidth + 1),
      reason: '$name: the picker is ${rect.width} px wide',
    );
  }
}

double _railRight(WidgetTester tester) {
  final rails = find.byType(AppSideRail);
  if (rails.evaluate().isEmpty) return 0;
  final box = tester.renderObject<RenderBox>(rails.first);
  return box.localToGlobal(Offset.zero).dx + box.size.width;
}

void main() {
  setUpAll(() async {
    const faces = <String, List<String>>{
      'Space Grotesk': <String>[
        'assets/fonts/SpaceGrotesk-Medium.ttf',
        'assets/fonts/SpaceGrotesk-Bold.ttf',
      ],
      'Plus Jakarta Sans': <String>[
        'assets/fonts/PlusJakartaSans-Regular.ttf',
        'assets/fonts/PlusJakartaSans-SemiBold.ttf',
        'assets/fonts/PlusJakartaSans-Bold.ttf',
      ],
    };
    for (final MapEntry(:key, :value) in faces.entries) {
      final loader = FontLoader(key);
      for (final asset in value) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  // Followers and Following open as the centred Sheet card over the profile
  // from 600 up (the web's Figma Followers card), never a whole page.
  for (final size in _sizes) {
    for (final tail in <String>['followers', 'following']) {
      testWidgets('$tail is a centred card at ${size.name}', (tester) async {
        await _open(
          tester,
          YouPage(tail, '/profile/iyabo.asooke/$tail', filled: false),
          size.size,
        );
        _expectNoError(tester, tail);
        final card = tester.getRect(
          find
              .ancestor(
                of: find.byType(UserRow).first,
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        expect(card.width, closeTo(sheetCardWidth(size.size), 1));
        expect(card.center.dx, closeTo(size.size.width / 2, 1));
      });
    }
  }

  for (final size in _sizes) {
    group(size.name, () {
      for (final page in youPages) {
        testWidgets('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          _expectNoError(tester, page.name);
          final margin = AdaptiveMetrics.pageMargin(size.size.width) + 2;
          final span = _chromeSpan(tester);
          final start = _railRight(tester);
          expect(
            span.left,
            lessThanOrEqualTo(start + margin),
            reason:
                '${page.name}: the chrome starts at ${span.left}, '
                'more than $margin past the rail ($start)',
          );
          expect(
            span.right,
            greaterThanOrEqualTo(size.size.width - margin),
            reason:
                '${page.name}: the chrome ends at ${span.right}, '
                'more than $margin before the window edge',
          );
          if (page.filled) {
            await expectWholeScreen(
              tester,
              reason: page.name,
              rows: page.rows,
              stream: page.stream,
            );
          }
          if (page.state != null) _expectStatePicture(tester, page);
          _expectDesignedButtons(tester, page.name);
          if (page.popover) _expectPopover(tester, page.name);
        });

        testWidgets('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          _expectNoError(tester, page.name);
        });
      }
    });
  }

  for (final size in _sizes) {
    testWidgets('${size.name} the vault shows the 3D body', (tester) async {
      await _open(tester, const YouPage('vault', '/vault'), size.size);
      expect(find.byType(YourBodyStage), findsOneWidget);
      expect(find.text('No 3D body yet'), findsNothing);
      final stage = find.byType(YourBodyStage);
      // The Figma iPad master's three callouts (959:26006), hip included
      // (C24).
      for (final label in <String>['Bust', 'Waist', 'Hips']) {
        expect(
          find.descendant(of: stage, matching: find.text(label)),
          findsOneWidget,
          reason: label,
        );
      }
    });
  }

  testWidgets('a phone keeps the phone layout', (tester) async {
    for (final page in youPages.where((page) => page.onPhone)) {
      // A fresh scope for each page: the state pages carry overrides.
      await tester.pumpWidget(const SizedBox.shrink());
      await _open(tester, page, const Size(375, 812));
      expect(tester.takeException(), isNull, reason: page.name);
      expect(find.byType(AppSideRail), findsNothing, reason: page.name);
      expect(find.byKey(YouMediaScaffold.mediaKey), findsNothing);
      expect(find.byKey(AdaptiveFormPage.mediaKey), findsNothing);
    }
  });
}
