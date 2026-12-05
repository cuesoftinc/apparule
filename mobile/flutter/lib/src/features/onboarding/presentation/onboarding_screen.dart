import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/onboarding/data/onboarding_flag.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_page.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// First-run onboarding (C36): five swipeable pages that explain the fashion
/// social app, drawn from the Figma Onboarding rows (iOS and Android differ:
/// control shapes, brand row, media and copy offsets). The brand row and the
/// footer (page dots and the button) stay put while the picture and copy
/// swipe. Skip (pages 1 to 4) and Get Started (page 5) both leave for
/// sign-in and set the persisted flag, so the screen shows once per install;
/// for a signed-in user, who reaches it by replay, they return home.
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

    return Scaffold(
      backgroundColor: colors.bgGround,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _BrandRow(
              platform: platform,
              skip: page.isLast
                  ? null
                  : AppHeaderAction(
                      label: l10n.onboardingSkip,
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
                    _PageBody(page: _pages[index], platform: platform),
              ),
            ),
            _Footer(
              platform: platform,
              dots: AppPageDots(page: _index + 1, count: _pages.length),
              button: Button(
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
}

/// Wordmark at the left, Skip at the right; 44 px tall (iOS pads 4 above
/// and below, Android 8 above only). The wordmark shrinks before Skip can
/// overflow at large text scales.
class _BrandRow extends StatelessWidget {
  const _BrandRow({required this.platform, required this.skip});

  final AppPlatform platform;
  final Widget? skip;

  @override
  Widget build(BuildContext context) {
    final ios = platform.isIos;
    return SizedBox(
      height: 44,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          ios ? AppSpaceTokens.s4 : AppSpaceTokens.s8,
          AppSpaceTokens.s20,
          ios ? AppSpaceTokens.s4 : 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: BrandWordmark(height: 32),
              ),
            ),
            if (skip != null) ...<Widget>[
              const SizedBox(width: AppSpaceTokens.s8),
              skip!,
            ],
          ],
        ),
      ),
    );
  }
}

/// One page's picture block and copy block.
class _PageBody extends StatefulWidget {
  const _PageBody({required this.page, required this.platform});

  final OnboardingPage page;
  final AppPlatform platform;

  /// Design height of the picture block, its 16 px top padding included.
  static const double _iosMedia = 428;
  static const double _androidMedia = 466;

  /// The smallest picture block; below it the page scrolls so the copy is
  /// never cut off or covered by the footer.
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
    final platform = widget.platform;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final copy = page.copy(l10n);
    final ios = platform.isIos;
    final copyTop = ios ? AppSpaceTokens.s20 : AppSpaceTokens.s32;
    final design = ios ? _PageBody._iosMedia : _PageBody._androidMedia;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);

    final eyebrowStyle = typography.label.copyWith(color: colors.accentPressed);
    final titleStyle = typography.title.copyWith(color: colors.textPrimary);
    final bodyStyle = typography.body.copyWith(color: colors.textSecondary);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        // The copy is estimated at the real width and text scale on the
        // first frame, then read back from its laid-out box.
        final textWidth = constraints.maxWidth - 2 * AppSpaceTokens.s20;
        double lineHeight(String text, TextStyle style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: direction,
            textScaler: scaler,
          )..layout(maxWidth: textWidth);
          final height = painter.height;
          painter.dispose();
          return height;
        }

        final copyHeight =
            _copyActual ??
            lineHeight(copy.eyebrow, eyebrowStyle) +
                lineHeight(copy.title, titleStyle) +
                lineHeight(copy.body, bodyStyle) +
                2 * AppSpaceTokens.s8;
        final room =
            constraints.maxHeight - copyTop - copyHeight.ceilToDouble();
        final block = room.clamp(_PageBody._minMedia, design);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s20,
                    0,
                  ),
                  child: page.media(l10n, height: block - AppSpaceTokens.s16),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    copyTop,
                    AppSpaceTokens.s20,
                    0,
                  ),
                  child: Column(
                    key: _copyKey,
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

/// Page dots above the full-width button; the bottom padding is 8 on iOS and
/// 24 on Android.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.platform,
    required this.dots,
    required this.button,
  });

  final AppPlatform platform;
  final Widget dots;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s16,
        AppSpaceTokens.s20,
        platform.isIos ? AppSpaceTokens.s8 : AppSpaceTokens.s24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[dots, button],
      ),
    );
  }
}
