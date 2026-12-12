import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// AppSectionLabel — the Body Strong label above a group of rows (the
/// "What Gets Deleted" label, 68:894).
class AppSectionLabel extends StatelessWidget {
  const AppSectionLabel(
    this.text, {
    this.color,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String text;
  final Color? color;

  /// The Figma `Section Head` Action On axis (527:3551): an accent link at
  /// the right, such as See All.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final label = Semantics(
      header: true,
      child: Text(
        text,
        style: typography.bodyStrong.copyWith(
          color: color ?? colors.textPrimary,
        ),
      ),
    );
    if (actionLabel == null) return label;
    return Row(
      children: <Widget>[
        Expanded(child: label),
        AppPressable(
          onPressed: onAction,
          semanticLabel: actionLabel,
          excludeSemantics: true,
          builder: (context, state) => appDim(
            state,
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: 1,
                child: Text(
                  actionLabel!,
                  style: typography.label.copyWith(color: colors.accentPressed),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// AppListGroup — the surface card that holds rows: Surface fill, hairline
/// border, large radius (the Figma Delete List, 68:895), rows divided by a
/// hairline.
class AppListGroup extends StatelessWidget {
  const AppListGroup({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final radius = BorderRadius.circular(radii.lg);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var i = 0; i < children.length; i++) ...<Widget>[
              if (i > 0)
                Divider(height: 1, thickness: 1, color: colors.lineHairline),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// AppListRow — a row of an [AppListGroup]: a Body Strong [title], an
/// optional Caption [detail] and a trailing slot. With [onPressed] the whole
/// row is the tap target (pointer cursor, hover and pressed layers, focus
/// ring) and the trailing slot defaults to a chevron. [AppListRow.toggle] is
/// a switch row: the trailing slot is an [AppSwitch].
class AppListRow extends StatelessWidget {
  const AppListRow({
    required this.title,
    this.detail,
    this.trailing,
    this.bottom,
    this.onPressed,
    this.focusNode,
    super.key,
  }) : _toggle = false,
       onChanged = null,
       value = false;

  /// A switch row; [onChanged] `null` renders it disabled.
  const AppListRow.toggle({
    required this.title,
    required this.value,
    required this.onChanged,
    this.detail,
    this.focusNode,
    super.key,
  }) : _toggle = true,
       trailing = null,
       bottom = null,
       onPressed = null;

  final String title;
  final String? detail;
  final Widget? trailing;

  /// A control under the text, for choices too wide for the trailing slot
  /// (a segmented control).
  final Widget? bottom;
  final VoidCallback? onPressed;
  final ValueChanged<bool>? onChanged;
  final bool value;
  final FocusNode? focusNode;
  final bool _toggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    Widget content(Widget? end) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppLayoutTokens.pageMargin,
        vertical: AppSpaceTokens.s14,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s2,
                children: <Widget>[
                  Text(
                    title,
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  if (bottom != null) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s6),
                    bottom!,
                  ],
                ],
              ),
            ),
            if (end != null) ...<Widget>[
              const SizedBox(width: AppSpaceTokens.s12),
              end,
            ],
          ],
        ),
      ),
    );

    if (_toggle) {
      return content(
        AppSwitch(
          value: value,
          onChanged: onChanged,
          semanticLabel: title,
          focusNode: focusNode,
        ),
      );
    }
    if (onPressed == null) return content(trailing);

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      builder: (context, state) => appDim(
        state,
        Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            content(
              trailing ??
                  Icon(
                    AppIcons.chevronRight,
                    size: AppIconTokens.sm,
                    color: colors.textSecondary,
                  ),
            ),
            ...appControlOverlays(context, state, radius: BorderRadius.zero),
          ],
        ),
      ),
    );
  }
}

/// AppListSkeleton — the loading drawing of a labelled [AppListGroup]: a
/// label bar over a card of [rows] two-line rows, the loaded layout's
/// proportions.
class AppListSkeleton extends StatelessWidget {
  const AppListSkeleton({this.rows = 3, super.key});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
        AppSpaceTokens.s20,
        AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s10,
        children: <Widget>[
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(width: 120, child: Skeleton()),
          ),
          AppListGroup(
            children: <Widget>[
              for (var i = 0; i < rows; i++)
                const Padding(
                  padding: EdgeInsets.all(AppSpaceTokens.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      SizedBox(width: 160, child: Skeleton()),
                      SizedBox(width: 240, child: Skeleton()),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
