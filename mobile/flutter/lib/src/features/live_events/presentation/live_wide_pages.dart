import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The bundled picture the designer-only gates stand beside: designers at
/// work.
abstract final class LivePictures {
  static const String designers = 'assets/onboarding/designers.jpg';
}

/// A bundled picture cover-fitted into its box, kept out of the semantics
/// tree (it only sets the scene).
class LiveAssetPhoto extends StatelessWidget {
  const LiveAssetPhoto(
    this.asset, {
    this.alignment = Alignment.center,
    super.key,
  });

  final String asset;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    fit: BoxFit.cover,
    alignment: alignment,
    excludeFromSemantics: true,
  );
}

/// The page header of the iPad live pages: back and the centred title on
/// the page's ground, as every page of the family and the phone draw it.
/// Its 16 px sides are inset to meet [margin].
class LiveWideHeader extends StatelessWidget {
  const LiveWideHeader({
    required this.title,
    required this.margin,
    this.onBack,
    super.key,
  });

  final String title;
  final double margin;

  /// Null leaves the screen.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: math.max(0, margin - LiveLayout.partInset),
    ),
    child: AppHeader(
      title: title,
      backLabel: context.l10n.liveBack,
      onBack: onBack ?? () => leaveScreen(context),
    ),
  );
}

/// A page built around one picture across the whole iPad window (C84):
/// the designer-only gates, a stream that has not started and the summary
/// of a finished live.
///
/// Portrait: the header, then the [media] full bleed across the window,
/// filling all the height the [content] leaves (so no blank band opens
/// between them), then the content at the page margins at its own height
/// (it scrolls when large text needs more than [minMediaShare] leaves).
/// Landscape: the header and the content stand in a pane at the left
/// ([AdaptiveMetrics.sidePaneWidth]), the back control where every page of
/// the family keeps it and the content centred in its height, and the
/// media fills the rest of the window to its right edge.
class LiveMediaPage extends StatelessWidget {
  const LiveMediaPage({
    required this.title,
    required this.media,
    required this.content,
    this.onBack,
    this.contentMaxWidth = AdaptiveMetrics.readableWidth,
    this.minMediaShare = 0.3,
    super.key,
  });

  final String title;

  /// The picture, filling its box.
  final Widget media;
  final Widget content;
  final VoidCallback? onBack;

  /// The widest the content runs in portrait, centred; infinity fills the
  /// page margins.
  final double contentMaxWidth;

  /// The least share of the window height the media keeps in portrait.
  final double minMediaShare;

  /// The media's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('live-media-page-media');

  /// The content's box, for layout tests.
  @visibleForTesting
  static const Key contentKey = ValueKey<String>('live-media-page-content');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: liveGround(context),
      body: AdaptiveMetrics.isLandscape(window)
          ? _landscape(context, window)
          : _portrait(context, window),
    );
  }

  Widget _media(BuildContext context) => KeyedSubtree(
    key: mediaKey,
    child: SizedBox.expand(
      child: ColoredBox(
        color: context.appColors.bgRaised,
        child: ClipRect(child: media),
      ),
    ),
  );

  Widget _portrait(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    return CustomMultiChildLayout(
      delegate: _MediaAboveContent(minMedia: window.height * minMediaShare),
      children: <Widget>[
        LayoutId(
          id: _Slot.header,
          child: Padding(
            padding: EdgeInsets.only(top: padding.top),
            child: LiveWideHeader(title: title, margin: margin, onBack: onBack),
          ),
        ),
        LayoutId(id: _Slot.media, child: _media(context)),
        LayoutId(
          id: _Slot.content,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              margin,
              AppSpaceTokens.s32,
              margin,
              AppSpaceTokens.s32 + padding.bottom,
            ),
            child: Center(
              child: ConstrainedBox(
                key: contentKey,
                constraints: BoxConstraints(maxWidth: contentMaxWidth),
                child: content,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _landscape(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: AdaptiveMetrics.sidePaneWidth(window.width) + padding.left,
          child: Padding(
            padding: EdgeInsets.only(top: padding.top, left: padding.left),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                LiveWideHeader(title: title, margin: margin, onBack: onBack),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        margin,
                        AppSpaceTokens.s24,
                        margin,
                        AppSpaceTokens.s32 + padding.bottom,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: math.max(
                            0,
                            box.maxHeight -
                                AppSpaceTokens.s24 -
                                AppSpaceTokens.s32 -
                                padding.bottom,
                          ),
                        ),
                        child: Center(
                          child: KeyedSubtree(key: contentKey, child: content),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: _media(context)),
      ],
    );
  }
}

enum _Slot { header, media, content }

/// The header at the top, the content at the foot at its own height, and
/// the media in all the height between them (at least [minMedia]).
class _MediaAboveContent extends MultiChildLayoutDelegate {
  _MediaAboveContent({required this.minMedia});

  final double minMedia;

  @override
  void performLayout(Size size) {
    final header = layoutChild(
      _Slot.header,
      BoxConstraints.tightFor(width: size.width),
    );
    final room = math.max<double>(0, size.height - header.height - minMedia);
    final content = layoutChild(
      _Slot.content,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: room,
      ),
    );
    final media = math.max<double>(
      0,
      size.height - header.height - content.height,
    );
    layoutChild(_Slot.media, BoxConstraints.tight(Size(size.width, media)));
    positionChild(_Slot.header, Offset.zero);
    positionChild(_Slot.media, Offset(0, header.height));
    positionChild(_Slot.content, Offset(0, header.height + media));
  }

  @override
  bool shouldRelayout(_MediaAboveContent oldDelegate) =>
      oldDelegate.minMedia != minMedia;
}

/// The copy of a page that is one picture, a heading, a line and one
/// action (a designer-only gate, a stream that has not started): centred,
/// the action at its designed size under the copy.
class LiveGateCopy extends StatelessWidget {
  const LiveGateCopy({
    required this.heading,
    this.body,
    this.actionLabel,
    this.onAction,
    this.onMedia = false,
    super.key,
  });

  final String heading;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Drawn on the live pages' immersive ground.
  final bool onMedia;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final label = actionLabel;
    final ink = onMedia ? colors.textOnMedia : colors.textPrimary;
    final soft = onMedia ? colors.textOnMediaSoft : colors.textSecondary;
    // Under a picture in portrait the copy is centred; in the pane beside
    // it in landscape it starts at the back control's edge.
    final centred =
        onMedia || !AdaptiveMetrics.isLandscape(MediaQuery.sizeOf(context));
    final align = centred ? TextAlign.center : TextAlign.start;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          heading,
          textAlign: align,
          style: type.title.copyWith(color: ink),
        ),
        if (body case final text?) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s8),
          Text(
            text,
            textAlign: align,
            style: type.body.copyWith(color: soft),
          ),
        ],
        if (label != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s24),
          LiveButtonBox(
            alignment: centred
                ? Alignment.center
                : AlignmentDirectional.centerStart,
            child: Button(label: label, expand: true, onPressed: onAction),
          ),
        ],
      ],
    );
  }
}

/// A page's buttons on the iPad, each at its designed size: side by side
/// and centred where two fit at [minWidth] or more (the primary last),
/// one under another, centred, where they do not.
class LiveActionPair extends StatelessWidget {
  const LiveActionPair({required this.buttons, super.key});

  final List<Widget> buttons;

  /// The narrowest a button of a pair gets before they stack.
  static const double minWidth = 200;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = AppSpaceTokens.s12;
      final count = buttons.length;
      final across = count > 1 && box.maxWidth >= count * minWidth + gap;
      if (!across) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: <Widget>[
            for (final b in buttons.reversed)
              LiveButtonBox(alignment: Alignment.center, child: b),
          ],
        );
      }
      final each = math.min(
        LiveLayout.maxButtonWidth,
        (box.maxWidth - gap * (count - 1)) / count,
      );
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: gap,
        children: <Widget>[
          for (final b in buttons) SizedBox(width: each, child: b),
        ],
      );
    },
  );
}

/// A page that is one picture, a heading, a line and one action across
/// the whole iPad window (C84): the designer-only gates and a stream that
/// has not started, laid out as [LiveMediaPage] lays a picture.
class LiveGatePage extends StatelessWidget {
  const LiveGatePage({
    required this.title,
    required this.media,
    required this.heading,
    this.body,
    this.actionLabel,
    this.onAction,
    this.onBack,
    super.key,
  });

  /// The page title in the header.
  final String title;
  final Widget media;
  final String heading;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => LiveMediaPage(
    title: title,
    media: media,
    onBack: onBack,
    content: LiveGateCopy(
      heading: heading,
      body: body,
      actionLabel: actionLabel,
      onAction: onAction,
    ),
  );
}

/// Go Live's setup across the iPad window (C84): the camera preview as the
/// 9:16 card the viewers will see, as tall as the page allows, beside the
/// form, in both orientations. The fields run one under another at the
/// form's full width, as on the phone, and the [action] stands at its
/// designed size at the foot of the form, level with the card's foot, as
/// the phone pins it at the foot of the page.
class LiveCardFormPage extends StatelessWidget {
  const LiveCardFormPage({
    required this.title,
    required this.card,
    required this.form,
    required this.action,
    this.onBack,
    super.key,
  });

  final String title;

  /// The preview, filling the card.
  final Widget card;

  /// The banner, the fields and the note, top to bottom.
  final Widget form;
  final Widget action;
  final VoidCallback? onBack;

  /// The card's box, for layout tests.
  @visibleForTesting
  static const Key cardKey = ValueKey<String>('live-card-form-card');

  /// The form's box, for layout tests.
  @visibleForTesting
  static const Key formKey = ValueKey<String>('live-card-form-form');

  /// The card's corner radius.
  static const double radius = 20;

  /// The most of the content width the card takes.
  static const double cardShare = 0.5;

  /// The card's size in a body of [width] by [height].
  static Size cardSize(double width, double height) {
    final h = math.min(height, width * cardShare * 16 / 9);
    return Size((h * 9 / 16).roundToDouble(), h.roundToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    return Scaffold(
      backgroundColor: liveGround(context),
      body: Padding(
        padding: EdgeInsets.only(top: padding.top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LiveWideHeader(title: title, margin: margin, onBack: onBack),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  margin,
                  AppSpaceTokens.s16,
                  margin,
                  AppSpaceTokens.s24 + padding.bottom,
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final size = cardSize(box.maxWidth, box.maxHeight);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox.fromSize(
                          key: cardKey,
                          size: size,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: ColoredBox(
                              color: context.appColors.bgRaised,
                              child: card,
                            ),
                          ),
                        ),
                        const SizedBox(width: AdaptiveMetrics.columnGap),
                        Expanded(
                          child: SizedBox(
                            height: size.height,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => FocusManager
                                        .instance
                                        .primaryFocus
                                        ?.unfocus(),
                                    child: SingleChildScrollView(
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior
                                              .onDrag,
                                      child: KeyedSubtree(
                                        key: formKey,
                                        child: form,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpaceTokens.s16),
                                LiveButtonBox(child: action),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A form with no picture across the whole iPad window (C84), New Event:
/// the header across the page and the fields at the page margins, one
/// under another in portrait as on the phone, and two side by side in
/// landscape ([landscapeRows]), each keeping the phone's spacing; the
/// action under them at its designed size.
class LiveWideForm extends StatelessWidget {
  const LiveWideForm({
    required this.title,
    required this.fields,
    required this.landscapeRows,
    required this.action,
    this.notice,
    this.onBack,
    super.key,
  });

  final String title;

  /// The phone's fields with their spacing, top to bottom.
  final List<Widget> fields;

  /// The same fields as rows of two for a landscape window.
  final List<(Widget, Widget?)> landscapeRows;
  final Widget action;

  /// A banner over the form (what to fix).
  final Widget? notice;
  final VoidCallback? onBack;

  /// The form's box, for layout tests.
  @visibleForTesting
  static const Key formKey = ValueKey<String>('live-wide-form');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final note = notice;
    final landscape = AdaptiveMetrics.isLandscape(window);
    return Scaffold(
      backgroundColor: liveGround(context),
      body: Padding(
        padding: EdgeInsets.only(top: padding.top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LiveWideHeader(title: title, margin: margin, onBack: onBack),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s16,
                    margin,
                    AppSpaceTokens.s32 + padding.bottom,
                  ),
                  child: Column(
                    key: formKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (note != null) ...<Widget>[
                        note,
                        const SizedBox(height: AppSpaceTokens.s12),
                      ],
                      if (landscape)
                        for (final (i, (first, second))
                            in landscapeRows.indexed) ...<Widget>[
                          if (i > 0) const SizedBox(height: AppSpaceTokens.s12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AdaptiveMetrics.columnGap,
                            children: <Widget>[
                              Expanded(child: first),
                              Expanded(
                                child: second ?? const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ]
                      else
                        ...fields,
                      const SizedBox(height: AppSpaceTokens.s24),
                      LiveButtonBox(child: action),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A live (the viewer or the broadcast) across the iPad window (C84). The
/// clip keeps its 9:16 shape; the people, the chat and the controls use the
/// width.
///
/// Landscape: the clip as a 9:16 card at the left, as tall as the window
/// allows, with its status [banner] and the [reactions] rail over it, and
/// beside it a pane holding the [top] row, the whole chat ([paneFeed]),
/// [above] (the pinned look) and the [foot] (the composer, or the controls).
///
/// Portrait: the clip fills the window as on the phone, with the [top] row
/// across the page margins, the [above] and [feed] in a block at the
/// readable measure at the bottom left beside the [reactions] rail, and
/// the [foot] across the page margins under them, as the phone spans it.
///
/// A finished live passes [endedPane]: the landscape pane holds the [top]
/// row and that state, centred, in place of the chat and the foot.
class LiveStage extends StatelessWidget {
  const LiveStage({
    required this.media,
    required this.top,
    required this.feed,
    required this.foot,
    this.paneFeed,
    this.banner,
    this.above,
    this.reactions,
    this.floating = const <({int id, Widget child})>[],
    this.endedPane,
    super.key,
  });

  /// The clip or the camera, filling its box.
  final Widget media;
  final Widget top;

  /// The last few lines of chat over the clip (portrait).
  final Widget feed;

  /// The whole chat, scrolling in the pane (landscape); [feed] when null.
  final Widget? paneFeed;
  final Widget foot;
  final Widget? banner;
  final Widget? above;
  final Widget? reactions;

  /// Reactions rising over the rail, keyed by their id.
  final List<({int id, Widget child})> floating;

  /// What the landscape pane says once the live has finished.
  final Widget? endedPane;

  /// The card's corner radius.
  static const double radius = 20;

  /// The gap between the card and the pane, and above and below both.
  static const double gap = AppSpaceTokens.s24;

  /// How far the reaction rail stands above the card's or the page's foot.
  static const double railFoot = 16;

  /// The 9:16 card for a landscape window of [height].
  static Size cardSize(double height) {
    final h = height - 2 * gap;
    return Size((h * 9 / 16).roundToDouble(), h);
  }

  /// The card's box, for layout tests.
  @visibleForTesting
  static const Key cardKey = ValueKey<String>('live-stage-card');

  /// The pane's box, for layout tests.
  @visibleForTesting
  static const Key paneKey = ValueKey<String>('live-stage-pane');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    return Scaffold(
      backgroundColor: context.appColors.bgImmersive,
      resizeToAvoidBottomInset: false,
      body: AdaptiveMetrics.isLandscape(window)
          ? _landscape(context, window)
          : _portrait(context, window),
    );
  }

  Widget _rail({required double bottom, required double right}) {
    final rail = reactions;
    return Stack(
      children: <Widget>[
        if (rail != null) Positioned(right: right, bottom: bottom, child: rail),
        for (final f in floating)
          Positioned(
            key: ValueKey<int>(f.id),
            right: right,
            bottom: bottom + (f.id % 3) * 52.0,
            child: IgnorePointer(child: f.child),
          ),
      ],
    );
  }

  Widget _landscape(BuildContext context, Size window) {
    final colors = context.appColors;
    final padding = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final margin = AdaptiveMetrics.pageMargin(window.width) + padding.left;
    final end = AdaptiveMetrics.pageMargin(window.width) + padding.right;
    final card = cardSize(window.height);
    final note = banner;
    final pin = above;
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, gap, end, gap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            key: cardKey,
            width: card.width,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: ColoredBox(
                color: colors.overlayScrim,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    media,
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 200,
                      child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
                    ),
                    if (note != null)
                      Positioned(
                        left: AppSpaceTokens.s16,
                        right: AppSpaceTokens.s16,
                        bottom: AppSpaceTokens.s16,
                        child: note,
                      ),
                    Positioned.fill(
                      child: _rail(
                        bottom: note == null ? railFoot : 72,
                        right: AppSpaceTokens.s16,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: gap),
          Expanded(
            child: DecoratedBox(
              key: paneKey,
              decoration: BoxDecoration(
                color: colors.overlayScrim,
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s12,
                  AppSpaceTokens.s16,
                  math.max(AppSpaceTokens.s16, keyboard - gap),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    top,
                    if (endedPane case final state?)
                      Expanded(child: Center(child: state))
                    else ...<Widget>[
                      const SizedBox(height: AppSpaceTokens.s12),
                      Expanded(child: paneFeed ?? feed),
                      if (pin != null) ...<Widget>[
                        const SizedBox(height: AppSpaceTokens.s12),
                        pin,
                      ],
                      const SizedBox(height: AppSpaceTokens.s12),
                      foot,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _portrait(BuildContext context, Size window) {
    final padding = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final bottom = math.max(
      padding.bottom + AppSpaceTokens.s16,
      keyboard + AppSpaceTokens.s16,
    );
    final block = math.min(
      LiveLayout.controlsWidth,
      window.width - 2 * margin - 72,
    );
    final note = banner;
    final pin = above;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        media,
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 160,
          child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 420,
          child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
        ),
        Positioned(
          left: margin,
          right: margin,
          top: padding.top + AppSpaceTokens.s16,
          child: top,
        ),
        Positioned(
          left: margin,
          right: margin,
          bottom: bottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  width: block,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (note != null) ...<Widget>[
                        note,
                        const SizedBox(height: AppSpaceTokens.s12),
                      ],
                      ?pin,
                      feed,
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpaceTokens.s12),
              foot,
            ],
          ),
        ),
        Positioned.fill(
          child: _rail(bottom: bottom + 60, right: margin),
        ),
      ],
    );
  }
}
