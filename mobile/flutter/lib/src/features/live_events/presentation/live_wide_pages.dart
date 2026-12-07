import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/form_page.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The bundled pictures the iPad live pages stand beside: a runway walk
/// for New Event and the designers at work for the designer-only gates.
abstract final class LivePictures {
  static const String runway = 'assets/onboarding/runway.jpg';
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

/// The back control and the page title in the top row of an iPad media
/// page: above the picture in portrait, at the top of the pane beside it in
/// landscape.
class LiveTopBar extends StatelessWidget {
  const LiveTopBar({required this.title, this.onBack, super.key});

  final String title;

  /// Null leaves the screen.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final label = context.l10n.liveBack;
    return Row(
      children: <Widget>[
        AppTapArea(
          onPressed: onBack ?? () => leaveScreen(context),
          radius: BorderRadius.circular(context.appRadii.full),
          semanticLabel: label,
          builder: (context, state) => SizedBox.square(
            dimension: 44,
            child: Icon(
              AppIcons.chevronLeft,
              size: 24,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: AppSpaceTokens.s8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.appType.bodyStrong.copyWith(
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

/// A page that is one picture, a heading, a line and one action across the
/// whole iPad window (C84): the designer-only gates and a stream that has
/// not started. The picture runs across the top in portrait and down the
/// left in landscape; the copy and the action stand beside or under it.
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

  /// The page title in the top row.
  final String title;
  final Widget media;
  final String heading;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final label = actionLabel;
    return AdaptiveMediaPage(
      ground: liveGround(context),
      portraitMediaShare: 0.56,
      topRow: LiveTopBar(title: title, onBack: onBack),
      mediaBuilder: (context, _) => media,
      copyBuilder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Text(heading, style: type.title.copyWith(color: colors.textPrimary)),
          if (body case final text?)
            Text(text, style: type.body.copyWith(color: colors.textSecondary)),
        ],
      ),
      actions: label == null
          ? const SizedBox.shrink()
          : Button(label: label, expand: true, onPressed: onAction),
    );
  }
}

/// A form that fills the iPad window (C84), for New Event and Go Live:
/// [media] (a picture, or the camera preview) fills the left of a
/// landscape window with the form in the pane beside it, as the shared
/// whole-screen form lays out; in portrait it is a band across the full
/// width under the header (folded away while the keyboard is up) and the
/// [fields] fill the width two by two, with the [action] at the end of the
/// last row at its designed width.
class LiveFormPage extends StatelessWidget {
  const LiveFormPage({
    required this.title,
    required this.media,
    required this.fields,
    required this.action,
    this.notice,
    this.onBack,
    this.portraitMediaShare = 0.42,
    super.key,
  });

  final String title;
  final Widget media;
  final List<Widget> fields;
  final Widget action;

  /// A banner over the form (what to fix, why the camera is closed).
  final Widget? notice;
  final VoidCallback? onBack;
  final double portraitMediaShare;

  /// The form's box, for layout tests.
  @visibleForTesting
  static const Key formKey = ValueKey<String>('live-form-page-form');

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final header = AppHeader(
      title: title,
      backLabel: context.l10n.liveBack,
      onBack: onBack ?? () => leaveScreen(context),
    );
    final note = notice;
    if (AdaptiveMetrics.isLandscape(window)) {
      return AdaptiveFormPage(
        ground: liveGround(context),
        media: media,
        header: header,
        lead: note == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(
                  left: AppSpaceTokens.s16,
                  bottom: AppSpaceTokens.s16,
                ),
                child: note,
              ),
        body: KeyedSubtree(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: fields,
          ),
        ),
        actions: action,
      );
    }
    return _portrait(context, window, header);
  }

  Widget _portrait(BuildContext context, Size window, Widget header) {
    final colors = context.appColors;
    final motion = context.appMotion;
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final content = window.width - 2 * margin;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final note = notice;
    return Scaffold(
      backgroundColor: liveGround(context),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: margin - LiveLayout.partInset,
              ),
              child: header,
            ),
            AnimatedContainer(
              duration: context.reduceMotion ? Duration.zero : motion.base,
              curve: motion.standardEasing,
              height: keyboard
                  ? 0
                  : (window.height * portraitMediaShare).roundToDouble(),
              child: SizedBox.expand(
                child: ColoredBox(
                  color: colors.bgRaised,
                  child: ClipRect(child: media),
                ),
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s32,
                    margin,
                    AppSpaceTokens.s32 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Column(
                    key: formKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (note != null) ...<Widget>[
                        note,
                        const SizedBox(height: AppSpaceTokens.s16),
                      ],
                      LiveGrid(
                        columns: 2,
                        gap: AdaptiveMetrics.columnGap,
                        runGap: AppSpaceTokens.s12,
                        children: fields,
                      ),
                      const SizedBox(height: AppSpaceTokens.s24),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: SizedBox(
                          width: AdaptiveMetrics.actionsColumnWidth(content),
                          child: action,
                        ),
                      ),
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
/// across the page margins, and the [above], [feed] and [foot] in a block
/// at the readable measure at the bottom left beside the [reactions] rail.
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
                    const SizedBox(height: AppSpaceTokens.s12),
                    Expanded(child: paneFeed ?? feed),
                    if (pin != null) ...<Widget>[
                      const SizedBox(height: AppSpaceTokens.s12),
                      pin,
                    ],
                    const SizedBox(height: AppSpaceTokens.s12),
                    foot,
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
          bottom: bottom,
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
