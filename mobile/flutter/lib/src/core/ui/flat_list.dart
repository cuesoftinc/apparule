import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppSectionHead — the Figma `Section Head` (527:3538): a 48 px row with the
/// Body Strong [title], 16 px sides, centred in its height.
class AppSectionHead extends StatelessWidget {
  const AppSectionHead(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s8,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.appType.bodyStrong.copyWith(
                color: context.appColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// AppFlatRow — the Figma `List Row` (527:3552): a flat 56 px row with a 24 px
/// [icon], a Body [title] over an optional Caption [detail], an optional
/// secondary [value], and a 20 px chevron, 16 px sides and 14 px between the
/// parts. No card, no fill. [AppFlatRow.toggle] ends in a switch,
/// [AppFlatRow.choice] in a check when [selected]; [destructive] draws the
/// danger ink.
class AppFlatRow extends StatelessWidget {
  const AppFlatRow({
    required this.title,
    this.icon,
    this.detail,
    this.value,
    this.onPressed,
    this.chevron = true,
    this.destructive = false,
    this.focusNode,
    super.key,
  }) : _kind = _FlatRowKind.navigate,
       selected = false,
       toggled = false,
       onToggle = null;

  /// A switch row; [onChanged] `null` renders it disabled.
  const AppFlatRow.toggle({
    required this.title,
    required bool value,
    required ValueChanged<bool>? onChanged,
    this.icon,
    this.detail,
    this.focusNode,
    super.key,
  }) : _kind = _FlatRowKind.toggle,
       toggled = value,
       onToggle = onChanged,
       value = null,
       onPressed = null,
       chevron = false,
       destructive = false,
       selected = false;

  /// A single-choice row: a check shows on the selected one.
  const AppFlatRow.choice({
    required this.title,
    required this.selected,
    required VoidCallback? onSelect,
    this.icon,
    this.detail,
    this.focusNode,
    super.key,
  }) : _kind = _FlatRowKind.choice,
       onPressed = onSelect,
       value = null,
       chevron = false,
       destructive = false,
       toggled = false,
       onToggle = null;

  final String title;
  final IconData? icon;
  final String? detail;

  /// A secondary text before the chevron ("System").
  final String? value;
  final VoidCallback? onPressed;
  final bool chevron;
  final bool destructive;
  final bool selected;
  final bool toggled;
  final ValueChanged<bool>? onToggle;
  final FocusNode? focusNode;
  final _FlatRowKind _kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ink = destructive ? colors.stateDanger : colors.textPrimary;

    Widget content(Widget? end) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s8,
        ),
        child: Row(
          spacing: 14,
          children: <Widget>[
            if (icon != null) Icon(icon, size: 24, color: ink),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s2,
                children: <Widget>[
                  Text(title, style: type.body.copyWith(color: ink)),
                  if (detail != null)
                    Text(
                      detail!,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                ],
              ),
            ),
            if (value != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.body.copyWith(color: colors.textSecondary),
                ),
              ),
            ?end,
          ],
        ),
      ),
    );

    switch (_kind) {
      case _FlatRowKind.toggle:
        return content(
          AppSwitch(
            value: toggled,
            onChanged: onToggle,
            semanticLabel: title,
            focusNode: focusNode,
          ),
        );
      case _FlatRowKind.choice:
        return AppTapArea(
          onPressed: onPressed,
          radius: BorderRadius.circular(context.appRadii.xs),
          selected: selected,
          semanticLabel: title,
          focusNode: focusNode,
          builder: (context, state) => content(
            SizedBox(
              width: 20,
              height: 20,
              child: selected
                  ? Icon(AppIcons.check, size: 20, color: colors.accentDefault)
                  : null,
            ),
          ),
        );
      case _FlatRowKind.navigate:
        if (onPressed == null) {
          return content(
            chevron ? _Chevron(color: colors.textSecondary) : null,
          );
        }
        return AppTapArea(
          onPressed: onPressed,
          radius: BorderRadius.circular(context.appRadii.xs),
          focusNode: focusNode,
          excludeSemantics: false,
          builder: (context, state) =>
              content(chevron ? _Chevron(color: colors.textSecondary) : null),
        );
    }
  }
}

enum _FlatRowKind { navigate, toggle, choice }

class _Chevron extends StatelessWidget {
  const _Chevron({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      Icon(AppIcons.chevronRight, size: 20, color: color);
}

/// AppFlatSkeleton — the Figma Loading list (605:23530): [rows] 68 px
/// Skeleton Rows in the loaded list's place.
class AppFlatSkeleton extends StatelessWidget {
  const AppFlatSkeleton({this.rows = 8, super.key});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        children: <Widget>[
          for (var i = 0; i < rows; i++)
            const SizedBox(
              height: 68,
              child: Center(
                child: SkeletonRow(kind: SkeletonRowKind.notification),
              ),
            ),
        ],
      ),
    );
  }
}
