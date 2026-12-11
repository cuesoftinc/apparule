import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:material_ui/material_ui.dart';

/// Request an Outfit on an iPad (C84): the requested look fills one side of
/// the window from edge to edge and the step stands in the pane beside it,
/// in both orientations, never the phone steps in a column. The picture
/// always shows the look from top to bottom (head to hem); only its sides
/// crop.
///
/// Landscape: the pane is [AdaptiveMetrics.sidePaneWidth]. Portrait: the
/// pane is [portraitPaneWidth], so the picture keeps the larger part of a
/// tall window and the step a phone's width or more.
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

  /// The step pane beside the picture in a portrait window: half the
  /// width, 400 to 480.
  static double portraitPaneWidth(double windowWidth) =>
      (windowWidth * 0.5).clamp(400.0, 480.0).roundToDouble();

  /// The step pane's width in a window of [window] size.
  static double paneWidth(Size window) => AdaptiveMetrics.isLandscape(window)
      ? AdaptiveMetrics.sidePaneWidth(window.width)
      : portraitPaneWidth(window.width);

  /// The step's box, for layout tests.
  @visibleForTesting
  static const Key stepKey = ValueKey<String>('request-step');

  /// The picture's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('request-media');

  /// The phone parts' own side inset (AppHeader, the step bodies).
  static const double partInset = AppLayoutTokens.pageMargin;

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

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final margin = AdaptiveMetrics.pageMargin(window.width);
    return Scaffold(
      backgroundColor: context.appColors.bgGround,
      body: Row(
        children: <Widget>[
          // A portrait window's picture box is narrow and tall: the look shows
          // whole there; landscape keeps edge to edge.
          Expanded(
            child: _media(
              context,
              fit: window.height > window.width ? BoxFit.contain : BoxFit.cover,
            ),
          ),
          SizedBox(
            width: paneWidth(window),
            child: SafeArea(
              left: false,
              bottom: false,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin - partInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    AppHeader(
                      title: title,
                      onBack: onBack,
                      backLabel: onBack == null
                          ? null
                          : context.l10n.screenBackLabel,
                    ),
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
              const SizedBox(height: AppLayoutTokens.blockGap),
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
