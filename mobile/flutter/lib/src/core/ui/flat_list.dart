import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppSectionHead — the Figma `Section Head` (527:3538): a 48 px row with the
/// Body Strong [title], 20 px sides, centred in its height. With
/// [actionLabel] and [onAction] it ends in the action variant (527:3544):
/// the Label text then a 16 px chevron, such as See All. A [spaced] head is
/// one that follows another section: 32 above it and 8 below.
class AppSectionHead extends StatelessWidget {
  const AppSectionHead(
    this.title, {
    this.actionLabel,
    this.onAction,
    this.spaced = false,
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A later section of a page: the section gap above, 8 below.
  final bool spaced;

  /// The row's side padding; a roomy page passes its page margin.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final action = actionLabel != null && onAction != null;
    return Semantics(
      header: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: inset,
            end: action ? 0 : inset,
            top: spaced
                ? AppLayoutTokens.sectionGap
                : action
                ? 0
                : AppSpaceTokens.s8,
            bottom: action && !spaced ? 0 : AppSpaceTokens.s8,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
              ),
              if (action)
                AppTapArea(
                  onPressed: onAction,
                  radius: BorderRadius.circular(context.appRadii.md),
                  semanticLabel: actionLabel,
                  dim: false,
                  builder: (context, state) => ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 44,
                      minWidth: 44,
                    ),
                    child: Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: AppSpaceTokens.s8,
                        end: inset,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            actionLabel!,
                            maxLines: 1,
                            style: type.label.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(width: AppSpaceTokens.s2),
                          Icon(
                            AppIcons.chevronRight,
                            size: AppIconTokens.small,
                            color: colors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How loud an [AppValueLine] is: [none] a muted figure, [value] a primary
/// figure on a muted label (a measurement), [total] label and figure both
/// strong (a sum).
enum AppValueLineEmphasis { none, value, total }

/// AppValueLine — a label at the start and its figure at the end on one
/// line, unframed: the lines of a total and of a frozen measurement list.
class AppValueLine extends StatelessWidget {
  const AppValueLine({
    required this.label,
    required this.value,
    this.emphasis = AppValueLineEmphasis.none,
    super.key,
  });

  final String label;
  final String value;
  final AppValueLineEmphasis emphasis;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final total = emphasis == AppValueLineEmphasis.total;
    final strongValue = emphasis != AppValueLineEmphasis.none;
    final muted = colors.textSecondary;
    final labelStyle = (total ? type.bodyStrong : type.body).copyWith(
      color: total ? colors.textPrimary : muted,
    );
    final valueStyle = (strongValue ? type.bodyStrong : type.body).copyWith(
      color: strongValue ? colors.textPrimary : muted,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return Row(
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Expanded(child: Text(label, style: labelStyle)),
        Text(value, style: valueStyle),
      ],
    );
  }
}

/// AppFlatRow — the Figma `List Row` (527:3552): a flat 60 px row with a 24 px
/// [icon], a Body [title] over an optional Caption [detail], an optional
/// secondary [value], and a 20 px chevron, 20 px sides and 16 px between the
/// parts. No card, no fill. [AppFlatRow.toggle] ends in a switch,
/// [AppFlatRow.choice] in a check when [selected]; [destructive] draws the
/// danger ink.
class AppFlatRow extends StatelessWidget {
  const AppFlatRow({
    required this.title,
    this.icon,
    this.detail,
    this.detailHidden = false,
    this.value,
    this.onPressed,
    this.chevron = true,
    this.destructive = false,
    this.plainIcon = false,
    this.focusNode,
    this.open = false,
    this.divider = false,
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  }) : _kind = _FlatRowKind.navigate,
       emphasis = false,
       selected = false,
       toggled = false,
       onToggle = null,
       trailing = null,
       extra = null;

  /// A label and its [value] on one line under a top hairline: the summary and
  /// money lines. [emphasis] sets the label and value in the stronger label
  /// style (a total).
  const AppFlatRow.valueLine({
    required this.title,
    required String this.value,
    this.emphasis = false,
    this.inset = AppSpaceTokens.s16,
    super.key,
  }) : _kind = _FlatRowKind.valueLine,
       detailHidden = false,
       icon = null,
       detail = null,
       onPressed = null,
       chevron = false,
       destructive = false,
       plainIcon = false,
       focusNode = null,
       open = false,
       divider = false,
       selected = false,
       toggled = false,
       onToggle = null,
       trailing = null,
       extra = null;

  /// A row that ends in its own control (a segmented switch) in place of the
  /// chevron.
  const AppFlatRow.trailing({
    required this.title,
    required Widget this.trailing,
    this.icon,
    this.detail,
    this.extra,
    this.divider = false,
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  }) : _kind = _FlatRowKind.trailing,
       detailHidden = false,
       emphasis = false,
       value = null,
       onPressed = null,
       chevron = false,
       destructive = false,
       plainIcon = false,
       focusNode = null,
       open = false,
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
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  }) : _kind = _FlatRowKind.toggle,
       detailHidden = false,
       divider = false,
       emphasis = false,
       toggled = value,
       onToggle = onChanged,
       trailing = null,
       extra = null,
       value = null,
       onPressed = null,
       chevron = false,
       destructive = false,
       plainIcon = false,
       open = false,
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
       detailHidden = false,
       divider = false,
       emphasis = false,
       inset = AppLayoutTokens.pageMargin,
       onPressed = onSelect,
       value = null,
       chevron = false,
       destructive = false,
       plainIcon = false,
       open = false,
       toggled = false,
       onToggle = null,
       trailing = null,
       extra = null;

  final String title;
  final IconData? icon;
  final String? detail;

  /// Reserves [detail]'s line without drawing it (its words are not known
  /// yet), so the row does not grow when they arrive.
  final bool detailHidden;

  /// A secondary text before the chevron ("System").
  final String? value;
  final VoidCallback? onPressed;
  final bool chevron;
  final bool destructive;

  /// Keep the icon in the primary ink when [destructive] (Figma Account and
  /// Data: only the words are red).
  final bool plainIcon;
  final bool selected;

  /// A hairline under the row.
  final bool divider;
  final bool emphasis;

  /// The row whose page is open in the detail pane (iPad panes).
  final bool open;
  final bool toggled;
  final ValueChanged<bool>? onToggle;
  final FocusNode? focusNode;
  final Widget? trailing;

  /// A third line under [detail] (a warning on a session).
  final Widget? extra;

  /// The row's side padding; a roomy page passes its page margin.
  final double inset;
  final _FlatRowKind _kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ink = destructive ? colors.stateDanger : colors.textPrimary;

    Widget content(Widget? end) => DecoratedBox(
      decoration: BoxDecoration(
        color: open ? colors.accentTint : null,
        border: divider ? rowHairline(colors) : null,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppLayoutTokens.rowHeight),
        child: Padding(
          // A row ending in a 44 px control keeps the 60 px row (8 px sides).
          padding: EdgeInsets.symmetric(
            horizontal: inset,
            vertical: AppSpaceTokens.s8,
          ),
          child: Row(
            spacing: AppSpaceTokens.s16,
            children: <Widget>[
              if (icon != null)
                Icon(
                  icon,
                  size: AppIconTokens.md,
                  color: plainIcon ? colors.textPrimary : ink,
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpaceTokens.s2,
                  children: <Widget>[
                    Text(title, style: type.body.copyWith(color: ink)),
                    if (detail != null)
                      ExcludeSemantics(
                        excluding: detailHidden,
                        child: Text(
                          detail!,
                          style: type.caption.copyWith(
                            color: detailHidden
                                ? const Color(0x00000000)
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ?extra,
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
      ),
    );

    switch (_kind) {
      case _FlatRowKind.valueLine:
        final style = emphasis ? type.label : type.body;
        return DecoratedBox(
          decoration: BoxDecoration(border: rowHairline(colors, top: true)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(
                spacing: AppSpaceTokens.s16,
                children: <Widget>[
                  Text(
                    title,
                    style: style.copyWith(
                      color: emphasis
                          ? colors.textPrimary
                          : colors.textSecondary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value!,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: style.copyWith(
                        color: colors.textPrimary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      case _FlatRowKind.trailing:
        return content(trailing);
      case _FlatRowKind.toggle:
        // The whole row flips the switch, as the switch itself does.
        return AppTapArea(
          onPressed: onToggle == null ? null : () => onToggle!(!toggled),
          radius: BorderRadius.circular(context.appRadii.xs),
          excludeSemantics: false,
          isButton: false,
          builder: (context, state) => content(
            AppSwitch(
              value: toggled,
              onChanged: onToggle,
              semanticLabel: title,
              focusNode: focusNode,
            ),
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
                  ? Icon(
                      AppIcons.check,
                      size: AppIconTokens.sm,
                      color: colors.accentDefault,
                    )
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

enum _FlatRowKind { navigate, toggle, choice, trailing, valueLine }

class _Chevron extends StatelessWidget {
  const _Chevron({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Transform.translate(
    // The glyph's ink ends 4 px inside its box; the box ends where a switch
    // ends, so the two trailing edges line up.
    offset: const Offset(4, 0),
    child: Icon(AppIcons.chevronRight, size: AppIconTokens.sm, color: color),
  );
}

/// What a loading flat row ends in, as the loaded [AppFlatRow] does.
enum AppFlatSkeletonEnd { none, chevron, toggle, check, segmented }

/// One part of a loaded flat page, drawn as its loading layout: build the
/// list of a page's parts in the order the page lays them out and hand it to
/// [AppFlatListSkeleton].
class AppFlatSkeletonItem {
  const AppFlatSkeletonItem._(this._build);

  /// An [AppSectionHead]; [spaced] is one that follows another section.
  factory AppFlatSkeletonItem.head({bool spaced = false}) =>
      AppFlatSkeletonItem._(
        (context) => AppSectionHeadSkeleton(width: 96, spaced: spaced),
      );

  /// An [AppFlatRow]: [icon] its leading glyph, [detail] the second line,
  /// [end] what it ends in.
  factory AppFlatSkeletonItem.row({
    bool icon = true,
    bool detail = false,
    int detailLines = 1,
    bool value = false,
    AppFlatSkeletonEnd end = AppFlatSkeletonEnd.chevron,
  }) => AppFlatSkeletonItem._(
    (context) => AppFlatRowSkeleton(
      icon: icon,
      detailLines: detail ? detailLines : 0,
      value: value,
      end: end,
    ),
  );

  /// A text field with its label, [top] and [bottom] clear of its neighbours
  /// between the 16 sides of a form page.
  factory AppFlatSkeletonItem.field({
    bool helper = false,
    double top = AppSpaceTokens.s8,
    double bottom = AppSpaceTokens.s8,
  }) => AppFlatSkeletonItem._(
    (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        top,
        AppSpaceTokens.s16,
        bottom,
      ),
      child: SkeletonField(helper: helper),
    ),
  );

  /// A run of text under a row: [lines] lines of caption, or of body text.
  factory AppFlatSkeletonItem.note({
    int lines = 2,
    bool body = false,
    double top = AppSpaceTokens.s4,
    double bottom = AppLayoutTokens.itemGap,
  }) => AppFlatSkeletonItem._(
    (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        top,
        AppLayoutTokens.pageMargin,
        bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < lines; i++)
            SkeletonText(
              style: body ? context.appType.body : context.appType.caption,
              width: i == lines - 1 && lines > 1 ? 160 : null,
            ),
        ],
      ),
    ),
  );

  /// A drawn block of [height] (a banner, a field) between the page's
  /// sides, [top] and [bottom] clear of its neighbours.
  factory AppFlatSkeletonItem.block({
    required double height,
    double side = AppSpaceTokens.s16,
    double top = AppSpaceTokens.s8,
    double bottom = AppSpaceTokens.s8,
    double? radius,
  }) => AppFlatSkeletonItem._(
    (context) => Padding(
      padding: EdgeInsets.fromLTRB(side, top, side, bottom),
      child: Skeleton.block(
        width: double.infinity,
        height: height,
        radius: radius ?? context.appRadii.md,
      ),
    ),
  );

  /// Empty space between parts.
  factory AppFlatSkeletonItem.gap(double height) =>
      AppFlatSkeletonItem._((context) => SizedBox(height: height));

  final Widget Function(BuildContext context) _build;

  /// The part drawn.
  Widget build(BuildContext context) => _build(context);
}

/// AppFlatListSkeleton — a flat page before its data: [items] drawn as the
/// loaded page's heads, rows and notes, in the loaded list's scroll padding.
class AppFlatListSkeleton extends StatelessWidget {
  const AppFlatListSkeleton({required this.items, super.key});

  final List<AppFlatSkeletonItem> items;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: appScrollPadding(context, EdgeInsets.zero),
        children: <Widget>[for (final item in items) item.build(context)],
      ),
    );
  }
}

/// AppFlatSkeleton — [rows] [AppFlatRowSkeleton]s in the loaded list's
/// place, for a list whose own parts are not known yet; a page that knows its
/// layout draws [AppFlatListSkeleton].
class AppFlatSkeleton extends StatelessWidget {
  const AppFlatSkeleton({
    this.rows = 8,
    this.icon = true,
    this.detail = true,
    this.value = false,
    this.end = AppFlatSkeletonEnd.chevron,
    super.key,
  });

  final int rows;
  final bool icon;
  final bool detail;
  final bool value;
  final AppFlatSkeletonEnd end;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        children: <Widget>[
          for (var i = 0; i < rows; i++)
            AppFlatRowSkeleton(
              icon: icon,
              detail: detail,
              value: value,
              end: end,
            ),
        ],
      ),
    );
  }
}

/// AppFlatRowSkeleton — one [AppFlatRow]'s loading layout: the same 60 px
/// row on the same inset with a 24 px icon slot when [icon] is set, the title
/// line over [detailLines] caption lines, a [value] bar, and what the row
/// ends in: [trailing] when given (a button), else [end].
class AppFlatRowSkeleton extends StatelessWidget {
  const AppFlatRowSkeleton({
    this.icon = true,
    this.detail = true,
    this.detailLines = 1,
    this.value = false,
    this.end = AppFlatSkeletonEnd.chevron,
    this.trailing,
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  });

  final bool icon;
  final bool detail;
  final int detailLines;
  final bool value;
  final AppFlatSkeletonEnd end;
  final Widget? trailing;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppLayoutTokens.rowHeight),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: inset,
            vertical: AppSpaceTokens.s8,
          ),
          child: Row(
            spacing: AppSpaceTokens.s16,
            children: <Widget>[
              if (icon)
                const Skeleton.block(
                  width: AppIconTokens.md,
                  height: AppIconTokens.md,
                  radius: 6,
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpaceTokens.s2,
                  children: <Widget>[
                    SkeletonText(style: type.body, width: 160),
                    if (detail)
                      for (var i = 0; i < detailLines; i++)
                        SkeletonText(style: type.caption, width: 220),
                  ],
                ),
              ),
              if (value) const Skeleton.block(width: 72, height: 12),
              trailing ?? _end(end),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _end(AppFlatSkeletonEnd end) => switch (end) {
    AppFlatSkeletonEnd.none => const SizedBox.shrink(),
    AppFlatSkeletonEnd.chevron => const SizedBox.square(
      dimension: AppIconTokens.sm,
      child: Center(
        child: Skeleton.block(
          width: AppIconTokens.micro,
          height: AppIconTokens.micro,
          radius: 3,
        ),
      ),
    ),
    AppFlatSkeletonEnd.check => const SizedBox.square(
      dimension: AppIconTokens.sm,
    ),
    AppFlatSkeletonEnd.toggle => const SizedBox(
      height: AppLayoutTokens.touchTarget,
      child: Center(child: Skeleton.block(width: 48, height: 28, round: true)),
    ),
    AppFlatSkeletonEnd.segmented => const SizedBox(
      height: AppLayoutTokens.touchTarget,
      child: Center(
        child: Skeleton.block(
          width: 138,
          height: AppLayoutTokens.touchTarget,
          round: true,
        ),
      ),
    ),
  };
}

/// AppSectionHeadSkeleton — [AppSectionHead]'s loading layout: the same 48 px
/// row on the same inset with its title line as a [width] wide block and,
/// with [action], the See All bar at the end.
class AppSectionHeadSkeleton extends StatelessWidget {
  const AppSectionHeadSkeleton({
    this.width = 120,
    this.spaced = false,
    this.action = false,
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  });

  final double width;
  final bool spaced;
  final bool action;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: inset,
          end: inset,
          top: spaced ? AppLayoutTokens.sectionGap : AppSpaceTokens.s8,
          bottom: AppSpaceTokens.s8,
        ),
        child: Row(
          children: <Widget>[
            SkeletonText(style: type.bodyStrong, width: width),
            if (action) ...<Widget>[
              const Spacer(),
              SkeletonText(style: type.caption, width: 48),
            ],
          ],
        ),
      ),
    );
  }
}
