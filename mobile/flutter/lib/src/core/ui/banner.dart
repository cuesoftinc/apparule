import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Banner` set's `tone` axis (95:1220).
enum BannerTone { info, warn, error, success }

/// AppBanner — the Figma `Banner` set (95:1220; file name canonical, class
/// renamed off the framework's debug `Banner`); web sibling `Banner.tsx`.
/// Axes: `tone` info/warn/error/success · `dismiss`
/// persistent/dismissable, plus the action-link slot (Retry, support,
/// explainer). Consumed by C5-step1 (freshness) and C13-orders (KYC
/// lapse). Warn/success action text binds the AA `-text` variants; the
/// leading icon keeps the base hue (fills/borders/icons canon).
class AppBanner extends StatefulWidget {
  const AppBanner({
    required this.message,
    this.tone = BannerTone.info,
    this.dismissable = false,
    this.onDismiss,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  /// Banner body copy.
  final String message;

  final BannerTone tone;

  /// The `dismiss` axis — `true` renders the trailing ✕; the banner
  /// removes itself and notifies [onDismiss].
  final bool dismissable;

  final VoidCallback? onDismiss;

  /// Action-link slot label (`null` = no action).
  final String? actionLabel;

  final VoidCallback? onAction;

  @override
  State<AppBanner> createState() => _AppBannerState();
}

class _AppBannerState extends State<AppBanner> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    // Figma master: info=circled-i, warn/error=triangle, success=check.
    final icon = switch (widget.tone) {
      BannerTone.info => AppIcons.info,
      BannerTone.warn || BannerTone.error => AppIcons.alert,
      BannerTone.success => AppIcons.circleCheck,
    };
    final hue = switch (widget.tone) {
      BannerTone.info => colors.link,
      BannerTone.warn => colors.warn,
      BannerTone.error => colors.error,
      BannerTone.success => colors.success,
    };
    // Action links bind the tone token, readable on the /10 tint — warn/
    // success bind their AA `-text` variants (design.md §2); link/error
    // base values already clear 4.5:1 there.
    final actionColor = switch (widget.tone) {
      BannerTone.info => colors.link,
      BannerTone.warn => colors.warnText,
      BannerTone.error => colors.error,
      BannerTone.success => colors.successText,
    };

    return Semantics(
      liveRegion: widget.tone == BannerTone.error,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s12,
        ),
        decoration: BoxDecoration(
          color: hue.withValues(alpha: 0.10),
          border: Border.all(color: hue.withValues(alpha: 0.40)),
          borderRadius: BorderRadius.circular(radii.card),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsetsDirectional.only(
                top: AppSpaceTokens.s2,
                end: AppSpaceTokens.s12,
              ),
              child: Icon(icon, size: AppIconTokens.sm, color: hue),
            ),
            Expanded(
              child: Text(
                widget.message,
                style: typography.body14.copyWith(color: colors.text),
              ),
            ),
            if (widget.actionLabel != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpaceTokens.s12,
                ),
                child: GestureDetector(
                  onTap: widget.onAction,
                  child: Text(
                    widget.actionLabel!,
                    style: typography.body14.copyWith(
                      fontWeight: FontWeight.w600,
                      color: actionColor,
                    ),
                  ),
                ),
              ),
            if (widget.dismissable)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpaceTokens.s12,
                ),
                child: Semantics(
                  // Own node — assistive tech activates it separately
                  // from the banner copy (named-control canon).
                  container: true,
                  label: context.l10n.copy009,
                  button: true,
                  child: InkResponse(
                    onTap: () {
                      setState(() => _dismissed = true);
                      widget.onDismiss?.call();
                    },
                    radius: 16,
                    child: Icon(
                      AppIcons.close,
                      size: AppIconTokens.small,
                      color: colors.text2,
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

/// The Figma `Banner Row` (700:4373): a full-width strip with a tone icon,
/// one message and an optional action, used by Under Review and Messaging
/// Restricted. It is the same [BannerTone] set as [AppBanner] without the
/// rounded card.
class AppBannerRow extends StatelessWidget {
  const AppBannerRow({
    required this.message,
    this.title,
    this.icon,
    this.iconColor,
    this.tone = BannerTone.info,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String message;

  /// A title makes the Figma `Banner Row` (700:4346): a 24 px glyph, the
  /// title in Body Strong over the message in Caption, a hairline under it.
  final String? title;

  /// The glyph of the titled row; the tone's glyph when null.
  final IconData? icon;

  /// The titled row's glyph colour; the tone's ink when null.
  final Color? iconColor;
  final BannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final (Color tint, Color ink, IconData glyph) = switch (tone) {
      BannerTone.info => (
        colors.accentTint,
        colors.accentPressed,
        AppIcons.info,
      ),
      BannerTone.warn => (
        colors.stateTightTint,
        colors.stateTight,
        AppIcons.alert,
      ),
      BannerTone.error => (colors.bgRaised, colors.stateDanger, AppIcons.alert),
      BannerTone.success => (
        colors.stateFitsTint,
        colors.stateFits,
        AppIcons.circleCheck,
      ),
    };
    if (title != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: rowHairline(colors),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
              vertical: AppLayoutTokens.itemGap,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  icon ?? glyph,
                  size: AppIconTokens.md,
                  color: iconColor ?? ink,
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title!,
                        style: typography.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      if (message.isNotEmpty) ...<Widget>[
                        const SizedBox(height: AppSpaceTokens.s2),
                        Text(
                          message,
                          style: typography.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                      // The action sits under the text, so the title and
                      // message keep the whole row.
                      if (actionLabel != null)
                        AppPressable(
                          onPressed: onAction,
                          semanticLabel: actionLabel,
                          excludeSemantics: true,
                          builder: (context, state) => appDim(
                            state,
                            ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: 44,
                                minWidth: 44,
                              ),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                widthFactor: 1,
                                child: Text(
                                  actionLabel!,
                                  style: typography.label.copyWith(color: ink),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s8,
      ),
      color: tint,
      child: Row(
        children: <Widget>[
          Icon(glyph, size: AppIconTokens.compact, color: ink),
          const SizedBox(width: AppSpaceTokens.s8),
          Expanded(
            child: Text(
              message,
              style: typography.caption.copyWith(color: colors.textPrimary),
            ),
          ),
          if (actionLabel != null)
            AppPressable(
              onPressed: onAction,
              semanticLabel: actionLabel,
              excludeSemantics: true,
              builder: (context, state) => appDim(
                state,
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 44,
                    minWidth: 44,
                  ),
                  child: Center(
                    child: Text(
                      actionLabel!,
                      style: typography.label.copyWith(color: ink),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
