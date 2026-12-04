import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Provider Button` provider axis (61:603).
enum AppAuthProvider {
  apple('assets/images/apple_mark.svg'),
  google('assets/images/google_g.svg');

  const AppAuthProvider(this.markAsset);

  /// The brand mark.
  final String markAsset;
}

/// ProviderAuthButton — the Figma `Provider Button` set (61:603): Apple and
/// Google sign-in on iOS (52 px, 12 px corners) and Android (40 px, pill).
/// Apple is a black fill with a white mark and title; Google is a white fill
/// with a hairline outline, the multi-colour G and dark title; both follow
/// the Light and Dark variables. [loading] keeps the mark and swaps the
/// title for a spinner (a capability the app already had).
class ProviderAuthButton extends StatelessWidget {
  const ProviderAuthButton({
    required this.label,
    required this.provider,
    required this.onPressed,
    this.loading = false,
    this.platform,
    this.focusNode,
    super.key,
  });

  final String label;
  final AppAuthProvider provider;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final bool loading;
  final AppPlatform? platform;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final apple = provider == AppAuthProvider.apple;

    final fill = apple ? colors.appleFill : colors.googleFill;
    final textColor = apple ? colors.appleText : colors.googleText;
    final layer = apple ? colors.appleStateLayer : colors.googleStateLayer;
    final radius = BorderRadius.circular(ios ? radii.md : radii.full);
    // Apple's overlay is the full state layer; Google's hover is lighter.
    final hoverAlpha = apple ? 0.16 : 0.08;
    final pressedAlpha = apple ? 0.24 : 0.12;

    // Provider brand labels are Inter (Apple) and Roboto (Google) in Figma;
    // neither is bundled, so the button style carries the weight.
    final labelStyle = typography.button.copyWith(
      color: textColor,
      fontWeight: apple ? FontWeight.w600 : FontWeight.w500,
    );

    return AppPressable(
      onPressed: loading ? null : onPressed,
      focusNode: focusNode,
      semanticLabel: label,
      excludeSemantics: true,
      builder: (context, state) {
        final overlays = appControlOverlays(
          context,
          state,
          radius: radius,
          layerInset: apple ? 0 : 1,
          ringInset: apple ? 0 : 1,
          hoverColor: layer.withValues(alpha: hoverAlpha),
          pressedColor: layer.withValues(alpha: pressedAlpha),
        );
        // A loading button is not Disabled-dimmed: it is busy, not off.
        final content = Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              height: ios ? 52 : 40,
              padding: EdgeInsets.symmetric(
                horizontal: ios ? AppSpaceTokens.s20 : AppSpaceTokens.s24,
              ),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: radius,
                border: apple
                    ? null
                    : Border.all(
                        color: state.enabled || loading
                            ? colors.googleStroke
                            : colors.googleText.withValues(alpha: 0.12),
                      ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SvgPicture.asset(
                    provider.markAsset,
                    width: 20,
                    height: 20,
                    colorFilter: apple
                        ? ColorFilter.mode(textColor, BlendMode.srcIn)
                        : null,
                  ),
                  const SizedBox(width: AppSpaceTokens.s8),
                  if (loading)
                    SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor,
                      ),
                    )
                  else
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                ],
              ),
            ),
            ...overlays,
          ],
        );
        return loading ? content : appDim(state, content);
      },
    );
  }
}

/// "Continue with Apple" — the Apple provider on iOS and web.
class AppleAuthButton extends StatelessWidget {
  const AppleAuthButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => ProviderAuthButton(
    label: label,
    provider: AppAuthProvider.apple,
    loading: loading,
    onPressed: onPressed,
  );
}
