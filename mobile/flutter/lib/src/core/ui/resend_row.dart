import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppResendRow — the Figma `Resend Row` set (63:616): a [prompt] such as
/// "Didn’t get a code?" followed by either the muted [countdownLabel]
/// ("Resend in 0:42") while counting, or the accent [resendLabel] button
/// ("Resend Code") once ready. iOS rows are 52 px with a 12 px radius;
/// Android rows are 44 px with a pill radius.
class AppResendRow extends StatelessWidget {
  const AppResendRow({
    required this.prompt,
    required this.resendLabel,
    required this.onResend,
    this.countdownLabel,
    this.platform,
    super.key,
  });

  final String prompt;
  final String resendLabel;

  /// The Counting state: the muted countdown text. Null means Ready.
  final String? countdownLabel;

  /// Called when the Ready button is tapped.
  final VoidCallback? onResend;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final height = ios ? 52.0 : 44.0;
    final radius = BorderRadius.circular(ios ? radii.md : radii.full);
    final counting = countdownLabel != null;

    // The row keeps its designed height and grows only when large text
    // wraps the countdown.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: AppSpaceTokens.s4,
        children: <Widget>[
          Flexible(
            child: Text(
              prompt,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
          ),
          if (counting)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s8,
                ),
                child: Text(
                  countdownLabel!,
                  textAlign: TextAlign.center,
                  style: typography.bodyStrong.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            )
          else
            AppPressable(
              onPressed: onResend,
              builder: (context, state) => appDim(
                state,
                SizedBox(
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpaceTokens.s8,
                        ),
                        child: Center(
                          child: Text(
                            resendLabel,
                            maxLines: 1,
                            style:
                                (ios
                                        ? typography.button
                                        : typography.bodyStrong)
                                    .copyWith(color: colors.accentPressed),
                          ),
                        ),
                      ),
                      ...appControlOverlays(context, state, radius: radius),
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
