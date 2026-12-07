import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:material_ui/material_ui.dart';

/// Request an Outfit on an iPad (C84): the requested look fills one side of
/// the window and the steps stand beside it, never the phone steps in a
/// column.
///
/// Landscape: the look's picture fills the left of the window from edge to
/// edge; the header and the step ([body], which scrolls itself) stand in the
/// pane beside it ([AdaptiveMetrics.sidePaneWidth]).
///
/// Portrait: the header across the top, the picture as a band across the
/// full width ([portraitMediaShare] of the height; it folds away while the
/// keyboard is up), then the step at a readable width.
///
/// Until the look loads ([image] null) its box shimmers.
class RequestPadLayout extends StatelessWidget {
  const RequestPadLayout({
    required this.title,
    required this.body,
    this.image,
    this.onBack,
    super.key,
  });

  final String title;
  final Widget body;
  final ImageProvider<Object>? image;
  final VoidCallback? onBack;

  /// The share of the window height the picture takes in portrait.
  static const double portraitMediaShare = 0.34;

  /// The step's box, for layout tests.
  @visibleForTesting
  static const Key stepKey = ValueKey<String>('request-step');

  /// The picture's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('request-media');

  /// The phone parts' own side inset (AppHeader, the step bodies).
  static const double partInset = AppSpaceTokens.s16;

  Widget _media(BuildContext context) {
    final picture = image;
    return SizedBox.expand(
      key: mediaKey,
      child: ColoredBox(
        color: context.appColors.bgRaised,
        // The look's box shimmers until the look loads.
        child: picture == null
            ? const AppBone(height: double.infinity)
            : Image(
                image: picture,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.4),
                semanticLabel: title,
              ),
      ),
    );
  }

  Widget _header(BuildContext context) => AppHeader(
    title: title,
    onBack: onBack,
    backLabel: onBack == null ? null : context.l10n.screenBackLabel,
  );

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final Widget page;
    if (AdaptiveMetrics.isLandscape(window)) {
      final pane = AdaptiveMetrics.sidePaneWidth(window.width);
      page = Row(
        children: <Widget>[
          Expanded(child: _media(context)),
          SizedBox(
            width: pane,
            child: SafeArea(
              left: false,
              bottom: false,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin - partInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _header(context),
                    Expanded(
                      child: KeyedSubtree(key: stepKey, child: body),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    } else {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
      final motion = context.appMotion;
      page = SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.symmetric(horizontal: margin - partInset),
              child: _header(context),
            ),
            AnimatedContainer(
              duration: context.reduceMotion ? Duration.zero : motion.base,
              curve: motion.standardEasing,
              height: keyboard
                  ? 0
                  : (window.height * portraitMediaShare).roundToDouble(),
              child: _media(context),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AdaptiveMetrics.readableWidth + 2 * partInset,
                  ),
                  child: KeyedSubtree(key: stepKey, child: body),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(backgroundColor: context.appColors.bgGround, body: page);
  }
}

/// The confirmation after a request is sent, on an iPad: the requested
/// look across the picture side of the window, with the check, what happens
/// next and View Order beside or under it (C84).
class RequestSentPad extends StatelessWidget {
  const RequestSentPad({
    required this.designer,
    required this.lookUrl,
    required this.onViewOrder,
    super.key,
  });

  final String designer;
  final String lookUrl;
  final VoidCallback onViewOrder;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return AdaptiveMediaPage(
      ground: colors.bgGround,
      portraitMediaShare: 0.5,
      mediaBuilder: (context, _) => Image(
        image: seedMediaImage(lookUrl),
        fit: BoxFit.cover,
        alignment: const Alignment(0, -0.4),
      ),
      copyBuilder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accentTint,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s12),
              child: Icon(
                AppIcons.check,
                size: 24,
                color: colors.accentDefault,
              ),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s16),
          Text(
            l10n.padRequestSentTitle,
            style: type.title.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          Text(
            l10n.padRequestSentBody(designer),
            style: type.body.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
      actions: Button(
        label: l10n.requestViewOrder,
        expand: true,
        onPressed: onViewOrder,
      ),
    );
  }
}
