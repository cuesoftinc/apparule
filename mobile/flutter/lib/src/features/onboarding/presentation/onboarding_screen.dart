import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/onboarding/data/onboarding_flag.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_page.dart';
import 'package:apparule/src/features/onboarding/presentation/runway_video.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// First-run onboarding (C36): five swipeable pages that explain the fashion
/// social app, drawn from the Figma Onboarding rows (iOS and Android differ
/// only in the Skip and Next controls: iOS 12 px corners and Button type,
/// Android pills and Body Strong). The mark row, the page dots and the Next
/// button stay put while the full-width picture and its copy swipe. Skip
/// (pages 1 to 4) and Get Started (page 5) both leave for sign-in and set
/// the persisted flag, so the screen shows once per install; for a signed-in
/// user, who reaches it by replay, they return home. On a medium or expanded
/// window the pages fill the screen (C84, [AdaptiveMediaPage]): the picture
/// across the top with the copy and the controls under it in portrait, the
/// picture down the left with the copy and the controls beside it in
/// landscape.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({this.platform, super.key});

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const List<OnboardingPage> _pages = OnboardingPage.values;

  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await ref.read(onboardingSeenProvider.notifier).markSeen();
    if (!mounted) return;
    final signedIn = ref.read(authSessionProvider).value != null;
    if (signedIn) {
      const HomeRoute().go(context);
    } else {
      const SignInRoute().go(context);
    }
  }

  void _next() {
    if (_pages[_index].isLast) {
      unawaited(_finish());
      return;
    }
    final target = _index + 1;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(target);
      return;
    }
    final motion = Theme.of(context).extension<AppMotion>()!;
    unawaited(
      _controller.animateToPage(
        target,
        duration: motion.slow,
        curve: motion.standardEasing,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final platform = AppPlatform.resolve(context, widget.platform);
    final page = _pages[_index];
    // The Figma Actions block ends 34 px above the screen edge, which is
    // the iPhone home-indicator inset; a phone with less inset gets the 34.
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    if (!context.windowClass.isCompact) {
      return AdaptiveMediaPage(
        controller: _controller,
        itemCount: _pages.length,
        onPageChanged: (value) => setState(() => _index = value),
        actionsPlacement: MediaPageActions.atEnd,
        topRow: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const BrandMark(size: 32),
            if (!page.isLast)
              SizedBox(
                height: AppLayoutTokens.touchTarget,
                child: Button(
                  label: l10n.onboardingSkip,
                  kind: ButtonKind.ghost,
                  platform: platform,
                  onPressed: () => unawaited(_finish()),
                ),
              ),
          ],
        ),
        mediaBuilder: (context, index) =>
            _PageMedia(page: _pages[index], active: index == _index),
        copyBuilder: (context, index) => _PageCopy(page: _pages[index]),
        progress: AppPageDots(page: _index + 1, count: _pages.length),
        actions: Button(
          label: page.isLast ? l10n.onboardingGetStarted : l10n.onboardingNext,
          onPressed: _next,
          expand: true,
          platform: platform,
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.bgGround,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _TopRow(
              ios: platform.isIos,
              skip: page.isLast
                  ? null
                  : Button(
                      label: l10n.onboardingSkip,
                      kind: ButtonKind.ghost,
                      platform: platform,
                      onPressed: () => unawaited(_finish()),
                    ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (value) => setState(() => _index = value),
                itemBuilder: (context, index) =>
                    _PageBody(page: _pages[index], active: index == _index),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
              child: AppPageDots(page: _index + 1, count: _pages.length),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppLayoutTokens.pageMargin,
                AppSpaceTokens.s12,
                AppLayoutTokens.pageMargin,
                bottom < _actionsBottom ? _actionsBottom : bottom,
              ),
              child: Button(
                label: page.isLast
                    ? l10n.onboardingGetStarted
                    : l10n.onboardingNext,
                onPressed: _next,
                expand: true,
                platform: platform,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const double _actionsBottom = 34;
}

/// The ring-a mark at the left, Skip at the right, in a 48 px row.
class _TopRow extends StatelessWidget {
  const _TopRow({required this.skip, required this.ios});

  final Widget? skip;
  final bool ios;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: AppLayoutTokens.touchTarget,
      child: Padding(
        // Skip's label ends on the page margin the mark starts on: the
        // ghost button keeps 20 (iOS) or 12 inside its own edge.
        padding: EdgeInsetsDirectional.only(
          start: AppLayoutTokens.pageMargin,
          end: ios ? 0 : AppSpaceTokens.s8,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const BrandMark(size: 32),
            if (skip != null)
              SizedBox(height: AppLayoutTokens.touchTarget, child: skip),
          ],
        ),
      ),
    );
  }
}

/// One page: the full-width picture with its Media Pill, then the copy.
class _PageBody extends StatefulWidget {
  const _PageBody({required this.page, required this.active});

  final OnboardingPage page;

  /// This page is the one on screen; the Runway Walk clip plays only then.
  final bool active;

  /// The Figma Copy block is 224 px tall; it grows only when large text
  /// needs more room.
  static const double _minCopy = 232;

  /// Padding inside the Copy block: 24 above, 12 below.
  static const double _copyPadding = 36;

  /// The smallest picture; below it the page scrolls so the copy is never
  /// cut off or covered by the controls.
  static const double _minMedia = 160;

  @override
  State<_PageBody> createState() => _PageBodyState();
}

class _PageBodyState extends State<_PageBody> {
  final GlobalKey _copyKey = GlobalKey();

  /// The copy column's laid-out height; it replaces the estimate one frame
  /// after the first build, so a line the estimate missed never hides copy.
  double? _copyActual;

  void _measure() {
    final height = _copyKey.currentContext?.size?.height;
    if (height != null && height != _copyActual) {
      setState(() => _copyActual = height);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final copy = page.copy(l10n);
    final pill = page.pill(l10n);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);

    final eyebrowStyle = typography.label.copyWith(color: colors.textSecondary);
    final titleStyle = typography.title.copyWith(color: colors.textPrimary);
    final bodyStyle = typography.body.copyWith(color: colors.textSecondary);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        // The copy is estimated at the real width and text scale on the
        // first frame, then read back from its laid-out box.
        final textWidth = constraints.maxWidth - 2 * AppLayoutTokens.pageMargin;
        double textHeight(String text, TextStyle style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: direction,
            textScaler: scaler,
          )..layout(maxWidth: textWidth);
          final height = painter.height;
          painter.dispose();
          return height;
        }

        final content =
            _copyActual ??
            textHeight(copy.eyebrow, eyebrowStyle) +
                textHeight(copy.title, titleStyle) +
                textHeight(copy.body, bodyStyle) +
                2 * AppSpaceTokens.s8;
        final natural = content.ceilToDouble() + _PageBody._copyPadding;
        final copyHeight = natural < _PageBody._minCopy
            ? _PageBody._minCopy
            : natural;
        final room = constraints.maxHeight - copyHeight;
        final mediaHeight = room < _PageBody._minMedia
            ? _PageBody._minMedia
            : room;

        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: mediaHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ColoredBox(color: colors.bgRaised),
                      if (page == OnboardingPage.runway)
                        RunwayVideo(
                          poster: AssetImage(page.imageAsset),
                          alignment: page.imageAlignment,
                          active: widget.active,
                        )
                      else
                        Image(
                          image: AssetImage(page.imageAsset),
                          fit: BoxFit.cover,
                          alignment: page.imageAlignment,
                          excludeFromSemantics: true,
                        ),
                      if (pill != null)
                        PositionedDirectional(
                          start: AppLayoutTokens.pageMargin,
                          bottom: AppLayoutTokens.pageMargin,
                          child: pill,
                        ),
                    ],
                  ),
                ),
                Container(
                  constraints: const BoxConstraints(
                    minHeight: _PageBody._minCopy,
                  ),
                  padding: const EdgeInsets.fromLTRB(
                    AppLayoutTokens.pageMargin,
                    AppSpaceTokens.s24,
                    AppLayoutTokens.pageMargin,
                    AppSpaceTokens.s12,
                  ),
                  child: Column(
                    key: _copyKey,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      Text(copy.eyebrow, style: eyebrowStyle),
                      Semantics(
                        header: true,
                        child: Text(copy.title, style: titleStyle),
                      ),
                      Text(copy.body, style: bodyStyle),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A page's picture on a medium or expanded window: the photo or the Runway
/// Walk clip filling the media box, with the page's Media Pill.
class _PageMedia extends StatelessWidget {
  const _PageMedia({required this.page, required this.active});

  final OnboardingPage page;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final pill = page.pill(context.l10n);
    final backdrop = page.wideBackdrop;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: backdrop ?? colors.bgRaised),
        if (page == OnboardingPage.runway)
          RunwayVideo(
            poster: AssetImage(page.imageAsset),
            alignment: page.imageAlignment,
            active: active,
          )
        else
          _FeatheredImage(page: page, backdrop: backdrop),
        if (pill != null)
          PositionedDirectional(
            start: AppSpaceTokens.s24,
            bottom: AppSpaceTokens.s24,
            child: pill,
          ),
      ],
    );
  }
}

/// A page's copy on a medium or expanded window: the eyebrow, the title at
/// display size and the body.
class _PageCopy extends StatelessWidget {
  const _PageCopy({required this.page});

  final OnboardingPage page;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final copy = page.copy(context.l10n);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Text(
          copy.eyebrow,
          style: type.label.copyWith(color: colors.textSecondary),
        ),
        Semantics(
          header: true,
          child: Text(
            copy.title,
            style: type.display.copyWith(color: colors.textPrimary),
          ),
        ),
        Text(copy.body, style: type.body.copyWith(color: colors.textSecondary)),
      ],
    );
  }
}

/// A page's picture in a wide media box: a scene fills the box; a studio
/// picture shows whole on its plain backdrop, its side edges feathered into
/// the backdrop so they leave no bands where the box is wider than the
/// picture.
class _FeatheredImage extends StatelessWidget {
  const _FeatheredImage({required this.page, required this.backdrop});

  final OnboardingPage page;
  final Color? backdrop;

  /// Width over height of the studio pictures.
  static const double _aspect = 820 / 1340;

  /// The share of the picture's width each side fades over.
  static const double _feather = 0.14;

  @override
  Widget build(BuildContext context) {
    final image = Image(
      image: AssetImage(page.imageAsset),
      // A studio picture on a plain backdrop shows whole; a scene fills the
      // box.
      fit: backdrop == null ? BoxFit.cover : BoxFit.contain,
      alignment: backdrop == null
          ? page.imageAlignment
          : Alignment.bottomCenter,
      excludeFromSemantics: true,
    );
    if (backdrop == null) return image;
    return LayoutBuilder(
      builder: (context, box) {
        final shown = box.maxHeight * _aspect;
        if (!shown.isFinite || shown >= box.maxWidth) return image;
        final edge = (box.maxWidth - shown) / 2 / box.maxWidth;
        final fade = shown * _feather / box.maxWidth;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            stops: <double>[edge, edge + fade, 1 - edge - fade, 1 - edge],
            colors: const <Color>[
              Color(0x00FFFFFF),
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x00FFFFFF),
            ],
          ).createShader(rect),
          child: image,
        );
      },
    );
  }
}
