import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The side inset every iPad order page keeps inside its column or pane.
const double kPadInset = AppLayoutTokens.pageMargin;

/// The widest an iPad order or request button gets: a phone's full-width
/// button, never stretched across a pane (C84).
const double kPadButtonMax = 400;

/// An iPad order page: the Ground, the inline header (back, centred title)
/// and a body that fills the rest. Footers sit under the body.
class PadPage extends StatelessWidget {
  const PadPage({
    required this.title,
    required this.body,
    this.onBack,
    this.footer,
    super.key,
  });

  final String title;
  final Widget body;
  final VoidCallback? onBack;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.bgGround,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppHeader(
              title: title,
              onBack: onBack,
              backLabel: onBack == null ? null : context.l10n.screenBackLabel,
            ),
            Expanded(child: body),
            ?footer,
          ],
        ),
      ),
    );
  }
}

/// The scrolling content of a [PadPage]: [kPadInset] sides and room under
/// the last child.
class PadScroll extends StatelessWidget {
  const PadScroll({
    required this.children,
    this.top = AppSpaceTokens.s8,
    this.controller,
    super.key,
  });

  final List<Widget> children;
  final double top;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: controller,
      padding: EdgeInsets.fromLTRB(
        kPadInset,
        top,
        kPadInset,
        AppSpaceTokens.s32,
      ),
      children: children,
    );
  }
}

/// A white rounded card on the Ground, with no edge line.
class PadCard extends StatelessWidget {
  const PadCard({
    required this.child,
    this.padding = const EdgeInsets.all(AppLayoutTokens.cardPadding),
    this.onPressed,
    this.semanticLabel,
    this.selected = false,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onPressed;
  final String? semanticLabel;

  /// The card open beside its list, on the accent tint as in the other
  /// list-beside-detail panes.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.lg);
    Widget card() => DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? colors.accentTint : colors.bgSurface,
        borderRadius: radius,
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onPressed == null) return card();
    return AppPressable(
      onPressed: onPressed,
      semanticLabel: semanticLabel,
      selected: selected ? true : null,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          card(),
          ...appControlOverlays(context, state, radius: radius),
        ],
      ),
    );
  }
}

/// The icon, bold title and caption line that open an order page, with a
/// hairline under them.
class PadNotice extends StatelessWidget {
  const PadNotice({
    required this.icon,
    required this.title,
    this.body,
    this.tone,
    this.rule = true,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? body;

  /// The icon colour; the accent by default.
  final Color? tone;
  final bool rule;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: rule
            ? Border(bottom: BorderSide(color: colors.lineHairline))
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
          vertical: AppLayoutTokens.itemGap,
        ),
        child: Row(
          spacing: AppLayoutTokens.itemGap,
          children: <Widget>[
            Icon(
              icon,
              size: AppIconTokens.md,
              color: tone ?? colors.accentDefault,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  if (body != null)
                    Text(
                      body!,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pick field drawn like the underlined input: the label, the chosen
/// value or the hint, a chevron and a hairline. Tapping opens the picker.
class PadSelectField extends StatelessWidget {
  const PadSelectField({
    required this.label,
    required this.onPressed,
    this.value,
    this.hintText,
    this.errorText,
    this.icon = AppIcons.chevronDown,
    super.key,
  });

  final String label;
  final String? value;
  final String? hintText;

  /// What the server found wrong with the choice, shown under the field.
  final String? errorText;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: type.label.copyWith(color: colors.textPrimary)),
        const SizedBox(height: AppSpaceTokens.s6),
        AppPressable(
          onPressed: onPressed,
          semanticLabel: '$label ${value ?? hintText ?? ''}',
          excludeSemantics: true,
          builder: (context, state) => Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Container(
                constraints: const BoxConstraints(minHeight: 52),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: colors.lineHairline),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        value ?? hintText ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.body.copyWith(
                          color: value == null
                              ? colors.textSecondary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      icon,
                      size: AppIconTokens.sm,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
              ...appControlOverlays(
                context,
                state,
                radius: BorderRadius.circular(context.appRadii.sm),
              ),
            ],
          ),
        ),
        if (errorText != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s6),
          Text(errorText!, style: type.caption.copyWith(color: colors.error)),
        ],
      ],
    );
  }
}

/// Actions pinned under a pane: [kPadInset] sides and the home-indicator
/// room below.
class PadFooter extends StatelessWidget {
  const PadFooter({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        kPadInset,
        AppSpaceTokens.s8,
        kPadInset,
        AppSpaceTokens.s32,
      ),
      child: child,
    );
  }
}
