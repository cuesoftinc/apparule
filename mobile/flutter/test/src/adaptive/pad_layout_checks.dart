import 'dart:math' as math;

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Element, Image, RichText, Scaffold, Theme, precacheImage;

// The iPad layout classes a blank-band measure cannot see (C84): a pane's
// title cut short, a phone button stretched across a pane, a picture
// cropped so the look no longer reads, a phone column standing under or
// beside a full-bleed picture, and a split with two ways back.

/// The widest a button gets on an iPad window: the widest phone's
/// full-width button (398) with room for a pane's own inset.
const double kPadButtonWidthMost = 440;

/// The least of a portrait picture's height a large picture shows: the
/// look reads from head to hem.
const double kLookHeightLeast = 0.85;

/// The least of a portrait picture's width a large picture shows.
const double kLookWidthLeast = 0.33;

/// A picture at least this large both ways is the page's media.
const double _mediaSide = 200;

/// Loads the app's own faces, so a title measures as it does on the
/// device: [expectTitlesWhole] means nothing in the test font.
Future<void> loadPadFonts() async {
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
}

String _where(String? reason) => reason == null ? '' : '$reason: ';

/// Fails when any header on the window cuts its title short.
void expectTitlesWhole(WidgetTester tester, {String? reason}) {
  final headers = find.byType(AppHeader);
  var read = 0;
  for (final header in headers.evaluate()) {
    final paragraphs = <RenderParagraph>[];
    void walk(Element element) {
      final object = element.renderObject;
      if (element.widget is RichText && object is RenderParagraph) {
        paragraphs.add(object);
      }
      element.visitChildElements(walk);
    }

    walk(header);
    for (final paragraph in paragraphs) {
      read++;
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason:
            '${_where(reason)}the header text '
            '"${paragraph.text.toPlainText()}" is cut short',
      );
    }
  }
  expect(read, greaterThan(0), reason: '${_where(reason)}a header title');
}

/// Fails when a button is wider than [kPadButtonWidthMost]: the phone's
/// full-width button stretched across an iPad pane.
void expectButtonsAtDesignedSize(WidgetTester tester, {String? reason}) {
  for (final button in find.byType(Button).evaluate()) {
    final box = button.renderObject! as RenderBox;
    if (!box.hasSize) continue;
    expect(
      box.size.width,
      lessThanOrEqualTo(kPadButtonWidthMost),
      reason:
          '${_where(reason)}the "${(button.widget as Button).label}" button '
          'is ${box.size.width.round()} px wide',
    );
  }
}

/// The large cover pictures on the window, with what part of each one's
/// height and width shows.
Iterable<({RenderImage image, Rect rect, double height, double width})>
_mediaOf(WidgetTester tester, {bool contained = false}) sync* {
  for (final object in tester.allRenderObjects) {
    if (object is! RenderImage || !object.attached || !object.hasSize) {
      continue;
    }
    final picture = object.image;
    if (picture == null) continue;
    final whole = contained && object.fit == BoxFit.contain;
    if (object.fit != BoxFit.cover && !whole) continue;
    final size = object.size;
    if (size.width < _mediaSide || size.height < _mediaSide) continue;
    if (whole) {
      // A contained picture never crops: all of it shows.
      yield (
        image: object,
        rect: object.localToGlobal(Offset.zero) & size,
        height: 1,
        width: 1,
      );
      continue;
    }
    final scale = math.max(
      size.width / picture.width,
      size.height / picture.height,
    );
    yield (
      image: object,
      rect: object.localToGlobal(Offset.zero) & size,
      height: size.height / (picture.height * scale),
      width: size.width / (picture.width * scale),
    );
  }
}

/// Decodes every picture on the window, so the picture checks read the
/// pictures and not their empty boxes.
Future<void> decodePictures(WidgetTester tester) async {
  final images = find.byType(Image).evaluate().toList();
  await tester.runAsync(() async {
    for (final element in images) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.pump();
}

/// Fails when a large portrait picture crops its look: less than
/// [kLookHeightLeast] of its height (a head or a hem cut off) or less than
/// [kLookWidthLeast] of its width shows. A page with a look ([looks]) must
/// show at least one large portrait picture, so the check reads something.
void expectLooksWhole(
  WidgetTester tester, {
  String? reason,
  bool looks = false,
}) {
  var read = 0;
  for (final media in _mediaOf(tester, contained: true)) {
    final picture = media.image.image!;
    if (picture.height <= picture.width) continue;
    read++;
    expect(
      media.height,
      greaterThanOrEqualTo(kLookHeightLeast),
      reason:
          '${_where(reason)}the picture at ${media.rect} shows '
          '${(media.height * 100).round()}% of its height',
    );
    expect(
      media.width,
      greaterThanOrEqualTo(kLookWidthLeast),
      reason:
          '${_where(reason)}the picture at ${media.rect} shows '
          '${(media.width * 100).round()}% of its width',
    );
  }
  if (looks) {
    expect(read, greaterThan(0), reason: '${_where(reason)}a look to read');
  }
}

/// Fails when the room beside or under a full-bleed picture leaves a blank
/// band wider than the page margin and a phone part's own inset (its rows
/// and its capped buttons end there) at either side: a phone column
/// standing under a picture band, or in the pane beside it.
Future<void> expectBesideMediaFilled(
  WidgetTester tester, {
  String? reason,
}) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  Rect? room;
  for (final media in _mediaOf(tester)) {
    final rect = media.rect;
    if (rect.width >= window.width * 0.9 && rect.bottom < window.height - 1) {
      room = Rect.fromLTRB(0, rect.bottom, window.width, window.height);
    } else if (rect.height >= window.height * 0.9) {
      room = rect.left <= 1
          ? Rect.fromLTRB(rect.right, 0, window.width, window.height)
          : Rect.fromLTRB(0, 0, rect.left, window.height);
    }
  }
  // A Loading, Empty or Error state stands centred in its pane by design.
  if (room == null ||
      find.byType(StateMessage).evaluate().isNotEmpty ||
      find.byType(EmptyStateBody).evaluate().isNotEmpty) {
    return;
  }
  final (:rgba, :width, :grounds) = await _windowPixels(tester);
  final top = room.top.ceil();
  final bottom = room.bottom.floor();
  bool blank(int x) {
    var samples = 0;
    var other = 0;
    for (var y = top; y < bottom; y += 2) {
      final i = (y * width + x) * 4;
      samples++;
      if (!_isGround(rgba, i, grounds)) other++;
    }
    final limit = math.max(3, (samples * 0.01).ceil());
    return other <= limit;
  }

  final left = room.left.ceil();
  final right = room.right.floor() - 1;
  var leftBand = 0;
  for (var x = left; x <= right && blank(x); x++) {
    leftBand++;
  }
  var rightBand = 0;
  for (var x = right; x >= left && blank(x); x--) {
    rightBand++;
  }
  final allowed =
      AdaptiveMetrics.pageMargin(window.width) + AppSpaceTokens.s16 + 4;
  expect(
    leftBand,
    lessThanOrEqualTo(allowed),
    reason:
        '${_where(reason)}a $leftBand px blank band at the left of the room '
        'beside the picture ($room)',
  );
  expect(
    rightBand,
    lessThanOrEqualTo(allowed),
    reason:
        '${_where(reason)}a $rightBand px blank band at the right of the room '
        'beside the picture ($room)',
  );
}

/// The window's pixels (RGBA rows `width` wide) and the app's grounds
/// (Surface, Ground, Immersive) as RGB.
Future<({Uint8List rgba, int width, List<int> grounds})> _windowPixels(
  WidgetTester tester,
) async {
  final colors = Theme.of(
    tester.element(find.byType(Scaffold).first),
  ).extension<AppColors>()!;
  final grounds = <int>{
    for (final c in <Color>[
      colors.bgSurface,
      colors.bgGround,
      colors.bgImmersive,
    ])
      ((c.r * 255).round() << 16) |
          ((c.g * 255).round() << 8) |
          (c.b * 255).round(),
  }.toList();
  late Uint8List rgba;
  late int width;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & view.size);
    width = image.width;
    rgba = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
  });
  return (rgba: rgba, width: width, grounds: grounds);
}

/// Whether the pixel at byte [i] is one of the [grounds].
bool _isGround(Uint8List rgba, int i, List<int> grounds) => grounds.any(
  (g) =>
      (rgba[i] - ((g >> 16) & 0xFF)).abs() <= 2 &&
      (rgba[i + 1] - ((g >> 8) & 0xFF)).abs() <= 2 &&
      (rgba[i + 2] - (g & 0xFF)).abs() <= 2,
);

/// The most of a page's height that may stand blank under its content.
const double kPageBlankBottomMost = 0.2;

/// Fails when the [page] (a detail page, or a pane's page) leaves more
/// than [kPageBlankBottomMost] of its height blank under its content: a
/// phone stack that ends half way down a tall iPad page (C84).
Future<void> expectPageFillsHeight(
  WidgetTester tester,
  Finder page, {
  String? reason,
}) async {
  expect(page, findsWidgets, reason: '${_where(reason)}the page');
  final rect = tester.getRect(page.last);
  final (:rgba, :width, :grounds) = await _windowPixels(tester);
  final left = rect.left.ceil();
  final right = rect.right.floor();
  final top = rect.top.ceil();
  bool blankRow(int y) {
    var samples = 0;
    var other = 0;
    for (var x = left; x < right; x += 2) {
      samples++;
      if (!_isGround(rgba, (y * width + x) * 4, grounds)) other++;
    }
    return other <= math.max(2, (samples * 0.01).ceil());
  }

  var blank = 0;
  for (var y = rect.bottom.floor() - 1; y >= top && blankRow(y); y--) {
    blank++;
  }
  expect(
    blank,
    lessThanOrEqualTo((rect.height * kPageBlankBottomMost).round()),
    reason:
        '${_where(reason)}the bottom $blank px of the ${rect.height.round()} '
        'px page ($rect) stand blank',
  );
}

/// Fails when the window draws more than one Back: a split's detail pane
/// keeps none of its own, the list's is the way out.
///
/// A page opened from the detail inside its pane ([nested]: an order's
/// details or dispute) keeps one Back to the detail beside the list's.
void expectOneBack(
  WidgetTester tester, {
  String? reason,
  bool nested = false,
}) {
  final backs = find.byWidgetPredicate(
    (widget) => widget is AppHeader && widget.onBack != null,
  );
  expect(
    backs.evaluate().length,
    lessThanOrEqualTo(nested ? 2 : 1),
    reason: '${_where(reason)}more than one Back on the window',
  );
}

/// Fails when Group Info's rows run different widths in a pane: the Mute
/// Notifications switch must end where the Add People row above it ends,
/// as each member's menu ends at its row's end.
void expectGroupRowsAligned(WidgetTester tester, {String? reason}) {
  final add = find.ancestor(
    of: find.text('Add People'),
    matching: find.byType(MenuItem),
  );
  final toggle = find.byType(AppSwitch);
  expect(add, findsOneWidget, reason: '${_where(reason)}Add People');
  expect(toggle, findsOneWidget, reason: '${_where(reason)}the Mute switch');
  final row = tester.getRect(add);
  expect(
    tester.getRect(toggle).right,
    greaterThanOrEqualTo(row.right - AppSpaceTokens.s24),
    reason:
        '${_where(reason)}the Mute switch ends at '
        '${tester.getRect(toggle).right.round()}, short of the row end '
        'at ${row.right.round()}',
  );
}

/// Every check above, on a loaded iPad page.
Future<void> expectPadLayout(
  WidgetTester tester, {
  String? reason,
  bool nested = false,
  bool looks = false,
}) async {
  await decodePictures(tester);
  expectTitlesWhole(tester, reason: reason);
  expectButtonsAtDesignedSize(tester, reason: reason);
  expectLooksWhole(tester, reason: reason, looks: looks);
  await expectBesideMediaFilled(tester, reason: reason);
  expectOneBack(tester, reason: reason, nested: nested);
}
