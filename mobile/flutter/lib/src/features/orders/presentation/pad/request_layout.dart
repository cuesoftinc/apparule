import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:material_ui/material_ui.dart';

/// Request an Outfit on an iPad (C84), never the phone steps in a column.
///
/// Landscape: the requested look fills the left of the window from edge to
/// edge ([AdaptiveMetrics.sidePaneWidth] beside it for the step); the
/// picture shows the look from top to bottom (head to hem) and only its
/// sides crop.
///
/// Portrait: the header across the top, the look as a band under it shown
/// whole at its own shape and centred on the Raised ground (it folds away
/// while the keyboard is up), and the step under it, centred at a readable
/// width.
///
/// The header and the step ([body], which scrolls itself) stand in the
/// pane. Until the look loads ([image] null) its box shimmers.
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

  /// The share of a portrait window's height the look's band takes.
  static const double portraitBandShare = 0.4;

  /// The step's box, for layout tests.
  @visibleForTesting
  static const Key stepKey = ValueKey<String>('request-step');

  /// The picture's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('request-media');

  /// The phone parts' own side inset (AppHeader, the step bodies).
  static const double partInset = AppSpaceTokens.s16;

  Widget _media(BuildContext context, {required BoxFit fit}) {
    final picture = image;
    return SizedBox.expand(
      key: mediaKey,
      child: ColoredBox(
        color: context.appColors.bgRaised,
        // The look's box shimmers until the look loads.
        child: picture == null
            ? const AppBone(height: double.infinity)
            : Image(image: picture, fit: fit, semanticLabel: title),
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
    final side = EdgeInsets.symmetric(horizontal: margin - partInset);
    if (!AdaptiveMetrics.sideBySide(window)) {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
      return Scaffold(
        backgroundColor: context.appColors.bgGround,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(padding: side, child: _header(context)),
              if (!keyboard)
                SizedBox(
                  height: (window.height * portraitBandShare).roundToDouble(),
                  child: _media(context, fit: BoxFit.contain),
                ),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.topCenter,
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
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.appColors.bgGround,
      body: Row(
        children: <Widget>[
          Expanded(child: _media(context, fit: BoxFit.cover)),
          SizedBox(
            width: AdaptiveMetrics.sidePaneWidth(window.width),
            child: SafeArea(
              left: false,
              bottom: false,
              child: Padding(
                padding: side,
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
      ),
    );
  }
}

/// The confirmation after a request is sent, on an iPad: the requested
/// look across the picture side of the window as on the steps, and beside
/// it the check, what happens next, and View Order beside Back to Feed
/// (C84).
class RequestSentPad extends StatelessWidget {
  const RequestSentPad({
    required this.title,
    required this.designer,
    required this.lookUrl,
    required this.onViewOrder,
    required this.onBackToFeed,
    super.key,
  });

  final String title;
  final String designer;
  final String lookUrl;
  final VoidCallback onViewOrder;
  final VoidCallback onBackToFeed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return RequestPadLayout(
      title: title,
      image: seedMediaImage(lookUrl),
      body: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: RequestPadLayout.partInset,
            vertical: AppSpaceTokens.s32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DecoratedBox(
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
              const SizedBox(height: AppSpaceTokens.s32),
              // The two ways on side by side across the pane, each well
              // under a phone's full-width button.
              Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  Expanded(
                    child: Button(
                      label: l10n.requestViewOrder,
                      expand: true,
                      onPressed: onViewOrder,
                    ),
                  ),
                  Expanded(
                    child: Button(
                      label: l10n.requestBackToFeed,
                      kind: ButtonKind.secondary,
                      expand: true,
                      onPressed: onBackToFeed,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
